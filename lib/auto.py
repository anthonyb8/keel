"""`keel auto`: automations that watch an issue tracker and act on what is filed.

`~/.keel/you/auto.toml` says what to watch, one `[[watch]]` per team or
repository. Once a minute `tick` lists the issues filed since the automation
was turned on, with no Claude, and gives each new one, once, to Claude in a
copy of the repositories where it can only read. Claude returns a verdict as
JSON. This script checks it, then saves it for the user or posts it as a
comment. The issue's text is untrusted, so Claude gets no shell, web, edits or
settings, nothing outside the copy, and no environment beyond ENV_KEPT.

With `fix` set, a bug triage is sure enough of goes on to a second stage, on a
timer of its own so it never holds up triage. There Claude can edit a copy and
run commands in Claude Code's sandbox, with no network and no home folder. It
never commits or pushes: this script takes the changed files, checks in a
clean copy that the new test fails without the fix and passes with it, and
opens a draft PR.
docs/auto.md describes the commands and settings.

    python3 -I auto.py <keel> <state dir> <user dir> on|off|list|run|logs|tick|watch ...

State, under <state dir>/auto:

    on.json                       each automation that is on, and since when
    <automation>/<watch>/<ID>.json  one issue's record: its attempts, verdict and status
    <automation>/<watch>.runs     when each triage started, and .fixes each fix, for the daily limits
    log                           a line per event
    lock, lock-fixes              held by whichever process is triaging, and fixing
"""

import argparse
import datetime as dt
import fcntl
import json
import os
import pwd
import re
import secrets
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import tomllib
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator, Mapping, Sequence
from contextlib import contextmanager
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import NotRequired, Protocol, TypeAlias, TypedDict, cast

# JSON that this script builds. What it is sent is `object` until checked, or
# cast to the shape its query asks for.
Json: TypeAlias = "None | bool | int | str | Sequence[Json] | Mapping[str, Json]"

LINEAR_URL = os.environ.get("KEEL_LINEAR_URL", "https://api.linear.app/graphql")
# What Claude's process keeps of the environment: enough to run and sign in,
# and never a tracker's key.
ENV_KEPT = ("HOME", "PATH", "USER", "LOGNAME", "LANG", "TMPDIR", "XDG_CONFIG_HOME", "XDG_CACHE_HOME",
            "CLAUDE_CONFIG_DIR", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_API_KEY", "ANTHROPIC_BASE_URL",
            "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY", "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS")
ATTEMPTS = 2
RETRY_AFTER = dt.timedelta(minutes=10)
DELIVERIES = 20
# Each timer's unit, and what it runs.
UNITS = {"keel-auto": "auto tick", "keel-auto-fixes": "auto tick --fixes"}
FIX_FILES = 20
FIX_LINES = 500
# Paths that change what runs on a machine or in CI, rather than the product.
FIX_REFUSED = re.compile(r"(^|/)(\.git[^/]*|\.claude|\.mcp\.json|\.husky|\.env[^/]*|\.circleci|\.gitlab-ci\.yml|Jenkinsfile)(/|$)")
FIX_PARTS = ("outcome", "summary", "cause", "headline", "tests", "command")
FIX_LIMITS = {"summary": 1000, "cause": 2000, "headline": 100, "command": 500}
FIX_SCHEMA: Json = {
    "type": "object",
    "additionalProperties": False,
    "required": FIX_PARTS,
    "properties": {
        "outcome": {"enum": ["fixed", "not_reproduced", "stopped"]},
        "summary": {"type": "string"},
        "cause": {"type": "string"},
        "headline": {"type": "string"},
        "tests": {"type": "array", "items": {"type": "string"}},
        "command": {"type": "string"},
    },
}
KINDS = ("bug", "performance", "feature", "question")
CONFIDENCES = ("high", "medium", "low")
PRIORITIES = ("urgent", "high", "medium", "low", "none")
TEXT_LIMITS = {"summary": 600, "cause": 2000, "next_step": 600}
VERDICT_PARTS = ("kind", "summary", "cause", "confidence", "places", "duplicates", "priority", "next_step")
VERDICT_SCHEMA: Json = {
    "type": "object",
    "additionalProperties": False,
    "required": VERDICT_PARTS,
    "properties": {
        "kind": {"enum": list(KINDS)},
        "summary": {"type": "string"},
        "cause": {"type": "string"},
        "confidence": {"enum": list(CONFIDENCES)},
        "places": {"type": "array", "items": {
            "type": "object", "additionalProperties": False, "required": ["file", "line"],
            "properties": {"file": {"type": "string"}, "line": {"type": "integer"}}}},
        "duplicates": {"type": "array", "items": {"type": "string"}},
        "priority": {"enum": list(PRIORITIES)},
        "next_step": {"type": "string"},
    },
}


class Problem(Exception):
    """Something the user should read, in a sentence."""


class Stopped(Problem):
    """Why a fix ended with no PR, though nothing broke."""


class Place(TypedDict):
    file: str
    line: int


class Verdict(TypedDict):
    kind: str
    summary: str
    cause: str
    confidence: str
    places: list[Place]
    duplicates: list[str]
    priority: str
    next_step: str


class Fix(TypedDict):
    """A record's second stage. `status` is due, running, opened, stopped or failed."""
    status: str
    said: NotRequired[str]
    pr: NotRequired[str]


class Record(TypedDict):
    """What keel knows of one issue. `status` is running, retry, delivering, done or failed."""
    issue: str
    title: str
    url: str
    status: str
    attempts: list[str]
    error: NotRequired[str]
    verdict: NotRequired[Verdict]
    report: NotRequired[str]
    comment: NotRequired[str]
    deliveries: NotRequired[int]
    fix: NotRequired[Fix]


class Named(TypedDict):
    name: str


class LinearIssue(TypedDict):
    identifier: str
    title: str
    url: str


class LinearTeam(TypedDict):
    states: dict[str, list[Named]]


class PageInfo(TypedDict):
    hasNextPage: bool
    endCursor: str | None


class LinearPage(TypedDict):
    nodes: list[LinearIssue]
    pageInfo: PageInfo


class LinearComment(TypedDict):
    body: str
    user: Named | None


class LinearDetail(LinearIssue):
    description: str | None
    team: dict[str, str]
    creator: Named | None
    labels: dict[str, list[Named]]
    comments: dict[str, list[LinearComment]]
    assignee: Named | None


class LinearReply(TypedDict):
    """Linear's `data`, holding whichever of these the query asked for."""
    teams: dict[str, list[LinearTeam]]
    issues: LinearPage
    issue: LinearDetail
    commentCreate: dict[str, dict[str, str]]


class GitHubComment(TypedDict):
    author: dict[str, str]
    body: str


class GitHubIssue(TypedDict):
    number: int
    title: str
    url: str
    body: str
    author: dict[str, str]
    labels: list[Named]
    comments: list[GitHubComment]
    assignees: list[dict[str, str]]


@dataclass(frozen=True)
class Issue:
    id: str
    title: str
    url: str


@dataclass(frozen=True)
class IssueDetail(Issue):
    body: str
    author: str
    labels: list[str]
    comments: list[str]
    owner: str


@dataclass(frozen=True)
class Watch:
    automation: str
    repos: list[str]
    team: str = ""
    key: str = ""
    github: str = ""
    state: str = "Triage"
    report: str = "me"
    notify: str = ""
    model: str = ""
    minutes: int = 10
    runs_a_day: int = 20
    fix: bool = False
    fix_minutes: int = 60
    fixes_a_day: int = 3
    reads: list[str] = field(default_factory=list)
    skip_creators: list[str] = field(default_factory=list)
    skip_assigned: bool = False

    @property
    def name(self) -> str:
        return self.team or self.github

    @property
    def slug(self) -> str:
        return re.sub(r"[^A-Za-z0-9_.-]", "-", f"{self.team}@{self.key}" if self.team else self.github)


WATCH_TYPES: dict[str, type] = {
    "automation": str, "team": str, "key": str, "github": str, "state": str, "repos": list,
    "report": str, "notify": str, "model": str, "minutes": int, "runs_a_day": int,
    "fix": bool, "fix_minutes": int, "fixes_a_day": int, "reads": list,
    "skip_creators": list, "skip_assigned": bool}


def now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc)


def stamp(at: dt.datetime) -> str:
    return at.strftime("%Y-%m-%dT%H:%M:%S.000Z")


def parse_stamp(text: str) -> dt.datetime:
    return dt.datetime.fromisoformat(text.replace("Z", "+00:00"))


def write_atomic(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text)
    tmp.replace(path)


def run(args: list[str], *, timeout: float = 60, env: dict[str, str] | None = None) -> str:
    """A command's stdout, or a Problem holding the end of what it said."""
    try:
        done = subprocess.run(args, capture_output=True, text=True, timeout=timeout, env=env, stdin=subprocess.DEVNULL)
    except FileNotFoundError:
        raise Problem(f"{args[0]} is not installed") from None
    except subprocess.TimeoutExpired:
        raise Problem(f"{args[0]} took longer than {timeout:.0f}s") from None
    if done.returncode:
        raise Problem(f"{args[0]} failed: {(done.stderr or done.stdout).strip()[-300:]}")
    return done.stdout


# --- What to watch ---------------------------------------------------------


def watch_from(table: dict[str, object], where: str) -> Watch:
    for key, value in table.items():
        if key not in WATCH_TYPES:
            raise Problem(f"{where}: unknown key {key}; it can have {', '.join(WATCH_TYPES)}")
        if not isinstance(value, WATCH_TYPES[key]) or (isinstance(value, bool) and WATCH_TYPES[key] is not bool):
            raise Problem(f"{where}: {key} should be a {WATCH_TYPES[key].__name__}")
    for key in ("repos", "reads"):
        paths = table.get(key, [])
        if not isinstance(paths, list) or not all(isinstance(p, str) for p in paths):
            raise Problem(f"{where}: {key} should list paths")
    skipped = table.get("skip_creators", [])
    who, shape = ("GitHub logins", r"[A-Za-z0-9-]+(\[bot\])?") if table.get("github") else ("email addresses", r"[^@\s]+@[^@\s]+")
    if not isinstance(skipped, list) or not all(isinstance(s, str) and re.fullmatch(shape, s) for s in skipped):
        raise Problem(f"{where}: skip_creators should list {who}")
    if not table.get("repos"):
        raise Problem(f"{where}: repos should list at least one path")
    # Each key's type was checked against WATCH_TYPES above.
    watch = replace(Watch(automation="", repos=[]), **table)
    if not re.fullmatch(r"[a-z][a-z0-9-]*", watch.automation):
        raise Problem(f"{where}: automation should be a name such as bosun")
    if bool(watch.team) == bool(watch.github):
        raise Problem(f"{where}: give either team, for Linear, or github, such as owner/repo")
    if watch.team and not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", watch.key):
        raise Problem(f"{where}: key should be the name of the variable holding the Linear key, never the key")
    if watch.github and not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", watch.github):
        raise Problem(f"{where}: github should be owner/repo")
    if watch.report not in ("me", "comment"):
        raise Problem(f'{where}: report should be "me" or "comment"')
    if min(watch.minutes, watch.runs_a_day, watch.fix_minutes, watch.fixes_a_day) < 1:
        raise Problem(f"{where}: minutes, runs_a_day, fix_minutes and fixes_a_day should be 1 or more")
    return watch


# --- Trackers --------------------------------------------------------------


class Tracker(Protocol):
    def check(self) -> None: ...
    def new(self, since: dt.datetime) -> list[Issue]: ...
    def get(self, issue: str) -> IssueDetail: ...
    def others(self) -> list[Issue]: ...
    def comment(self, issue: str, body: str) -> str: ...


def key_from_shell(name: str) -> str:
    """The variable from the environment, else from the user's interactive shell, whose rc file often sets it."""
    if os.environ.get(name):
        return os.environ[name]
    shell = os.environ.get("SHELL") or pwd.getpwuid(os.getuid()).pw_shell
    mark = secrets.token_hex(8)
    try:
        out = subprocess.run([shell, "-ic", f"printf '%s%s%s' {mark} \"${name}\" {mark}"], capture_output=True,
                             text=True, timeout=30, stdin=subprocess.DEVNULL, start_new_session=True).stdout
    except (OSError, subprocess.TimeoutExpired):
        out = ""
    found = re.search(f"{mark}(.*?){mark}", out, re.S)
    if not found or not found.group(1).strip():
        raise Problem(f"${name} is not set, here or in your shell")
    return found.group(1).strip()


class Linear:
    ISSUE = "id identifier title url"

    def __init__(self, watch: Watch) -> None:
        self.watch = watch
        self.key = ""

    def call(self, query: str, variables: dict[str, Json]) -> LinearReply:
        self.key = self.key or key_from_shell(self.watch.key)
        request = urllib.request.Request(
            LINEAR_URL, json.dumps({"query": query, "variables": variables}).encode(),
            {"Authorization": self.key, "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request, timeout=30) as reply:
                text = reply.read().decode()
        except urllib.error.HTTPError as e:
            text = e.read().decode(errors="replace")
        except OSError as e:
            raise Problem(f"Linear did not answer: {e}") from None
        try:
            answer = json.loads(text)
        except ValueError:
            raise Problem("Linear answered with something other than JSON") from None
        if answer.get("errors"):
            raise Problem("Linear refused the request: " + "; ".join(e["message"] for e in answer["errors"]))
        return answer["data"]

    def check(self) -> None:
        data = self.call("query($team: String!) { teams(filter: {key: {eq: $team}}) { nodes { states { nodes { name } } } } }",
                         {"team": self.watch.team})
        teams = data["teams"]["nodes"]
        if not teams:
            raise Problem(f"Linear shows no team {self.watch.team} with the key in ${self.watch.key}")
        states = [s["name"] for s in teams[0]["states"]["nodes"]]
        if self.watch.state not in states:
            raise Problem(f"team {self.watch.team} has no state {self.watch.state}; it has {', '.join(states)}. "
                          "Turn triage on in Linear's team settings, or name another as state")

    def pages(self, where: Json, limit: int, order: str) -> list[Issue]:
        found: list[Issue] = []
        after: str | None = None
        while len(found) < limit:
            page = self.call(
                "query AutoIssues($where: IssueFilter!, $after: String, $order: PaginationOrderBy) {"
                f" issues(first: 50, after: $after, orderBy: $order, filter: $where) {{ nodes {{ {self.ISSUE} }}"
                " pageInfo { hasNextPage endCursor } } }", {"where": where, "after": after, "order": order})["issues"]
            found += [Issue(n["identifier"], n["title"], n["url"]) for n in page["nodes"]]
            if not page["pageInfo"]["hasNextPage"]:
                break
            after = page["pageInfo"]["endCursor"]
        return found[:limit]

    def new(self, since: dt.datetime) -> list[Issue]:
        # Linear gives the newest first; the oldest should be handled first.
        where: dict[str, Json] = {"team": {"key": {"eq": self.watch.team}}, "state": {"name": {"eq": self.watch.state}},
                                  "createdAt": {"gt": stamp(since)}}
        if self.watch.skip_creators:
            # Linear keeps emails in lower case, and passes an issue with no creator, such as one an integration filed.
            where["creator"] = {"email": {"nin": [email.lower() for email in self.watch.skip_creators]}}
        if self.watch.skip_assigned:
            where["assignee"] = {"null": True}
        return self.pages(where, 500, "createdAt")[::-1]

    def others(self) -> list[Issue]:
        return self.pages({"team": {"key": {"eq": self.watch.team}},
                           "state": {"type": {"nin": ["completed", "canceled"]}}}, 250, "updatedAt")

    def get(self, issue: str) -> IssueDetail:
        got = self.call(
            f"query AutoIssue($id: String!) {{ issue(id: $id) {{ {self.ISSUE} description team {{ key }} creator {{ name }} assignee {{ name }}"
            " labels { nodes { name } } comments(first: 50) { nodes { body user { name } } } } }", {"id": issue})["issue"]
        if got["team"]["key"] != self.watch.team:
            raise Problem(f"{issue} is not in team {self.watch.team}")
        return IssueDetail(
            got["identifier"], got["title"], got["url"], got["description"] or "", got["creator"]["name"] if got["creator"] else "",
            [n["name"] for n in got["labels"]["nodes"]],
            [f"{c['user']['name'] if c['user'] else 'someone'}: {c['body']}" for c in got["comments"]["nodes"]],
            got["assignee"]["name"] if got["assignee"] else "")

    def comment(self, issue: str, body: str) -> str:
        uuid = cast("dict[str, str]", self.call("query AutoId($id: String!) { issue(id: $id) { id } }", {"id": issue})["issue"])["id"]
        return self.call(
            "mutation($issueId: String!, $body: String!) { commentCreate(input: {issueId: $issueId, body: $body}) {"
            " comment { url } } }", {"issueId": uuid, "body": body})["commentCreate"]["comment"]["url"]


class GitHub:
    def __init__(self, watch: Watch) -> None:
        self.repo = watch.github
        self.skip = "".join(f" -author:{login}" for login in watch.skip_creators) + (" no:assignee" if watch.skip_assigned else "")

    def gh(self, *args: str) -> str:
        return run(["gh", *args, "--repo", self.repo])

    def check(self) -> None:
        self.gh("issue", "list", "--limit", "1")

    def search(self, search: str, limit: int) -> list[Issue]:
        found: list[GitHubIssue] = json.loads(self.gh("issue", "list", "--state", "open", "--limit", str(limit), "--search", search,
                                   "--json", "number,title,url"))
        return [Issue(f"#{i['number']}", i["title"], i["url"]) for i in found]

    def new(self, since: dt.datetime) -> list[Issue]:
        return self.search(f"created:>{since.strftime('%Y-%m-%dT%H:%M:%SZ')} sort:created-asc{self.skip}", 500)

    def others(self) -> list[Issue]:
        return self.search("sort:updated-desc", 250)

    def get(self, issue: str) -> IssueDetail:
        got: GitHubIssue = json.loads(self.gh("issue", "view", issue.lstrip("#"), "--json", "number,title,url,body,author,labels,comments,assignees"))
        return IssueDetail(f"#{got['number']}", got["title"], got["url"], got["body"], got["author"]["login"],
                           [n["name"] for n in got["labels"]], [f"{c['author']['login']}: {c['body']}" for c in got["comments"]],
                           ", ".join(a["login"] for a in got["assignees"]))

    def comment(self, issue: str, body: str) -> str:
        return self.gh("issue", "comment", issue.lstrip("#"), "--body", body).strip()


def tracker_for(watch: Watch) -> Tracker:
    return Linear(watch) if watch.team else GitHub(watch)


# --- One triage ------------------------------------------------------------


@dataclass
class Copy:
    """The repositories' base branches, laid out as folders with no git in them."""
    root: Path
    commits: dict[str, str] = field(default_factory=dict)


def copy_repos(keel: str, watch: Watch, root: Path) -> Copy:
    made = Copy(root)
    quiet = {**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": "ssh -o BatchMode=yes"}
    for path in watch.repos:
        repo = Path(path).expanduser()
        name = repo.name
        if name in made.commits:
            raise Problem(f"two repositories are both named {name}")
        if not repo.is_dir():
            raise Problem(f"{path} is not a folder")
        base = run([keel, "base", str(repo)]).strip()
        if not base:
            raise Problem(f"cannot tell the base branch of {path}: name it as branches.base in its repo config")
        try:
            run(["git", "-C", str(repo), "fetch", "--quiet", "origin", base], timeout=120, env=quiet)
        except Problem as e:
            # The last fetched code still answers most reports.
            print(f"{name}: using the code last fetched, since {e}", file=sys.stderr)
        ref = f"refs/remotes/origin/{base}"
        (root / name).mkdir()
        archive = root.parent / f"{name}.tar"
        run(["git", "-C", str(repo), "archive", "-o", str(archive), ref], timeout=120)
        run(["tar", "-xf", str(archive), "-C", str(root / name)], timeout=120)
        archive.unlink()
        made.commits[name] = run(["git", "-C", str(repo), "log", "-40", "--date=short", "--format=%h %ad %s", ref])
    return made


def prompt_for(instructions: str, issue: IssueDetail, extra: dict[str, Json]) -> str:
    tag = f"data-{secrets.token_hex(8)}"
    data: Json = {
        "issue": {"id": issue.id, "title": issue.title, "author": issue.author, "labels": issue.labels,
                  "body": issue.body[:40_000], "comments": [c[:4_000] for c in issue.comments]}, **extra}
    return (f"{instructions}\n\n## This issue\n\n{issue.id}'s data is between the `{tag}` tags.\n\n"
            f"<{tag}>\n{json.dumps(data, indent=1, ensure_ascii=False)}\n</{tag}>\n")


def ask_claude(prompt: str, cwd: Path, tools: list[str], schema: Json, minutes: int, model: str) -> object:
    args = ["claude", "-p", "--restricted", *tools, "--permission-mode", "dontAsk",
            "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence", "--output-format", "json",
            "--json-schema", json.dumps(schema)]
    if model:
        args += ["--model", model]
    try:
        child = subprocess.Popen(args, cwd=cwd, env={k: os.environ[k] for k in ENV_KEPT if k in os.environ},
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                 start_new_session=True)
    except FileNotFoundError:
        raise Problem("claude is not installed, or not on the PATH") from None
    try:
        out, err = child.communicate(prompt, timeout=minutes * 60 * float(os.environ.get("KEEL_AUTO_MINUTE", "1")))
    except subprocess.TimeoutExpired:
        raise Problem(f"Claude took longer than {minutes} minutes") from None
    finally:
        # Whatever it started goes with it, on a timeout or an interrupt too.
        try:
            os.killpg(child.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        child.wait()
    try:
        answer = json.loads(out)
    except ValueError:
        raise Problem(f"Claude gave no answer: {(err or out).strip()[-300:]}") from None
    if answer.get("is_error") or not answer.get("structured_output"):
        raise Problem(f"Claude gave no answer: {str(answer.get('result') or answer.get('subtype'))[:300]}")
    return answer["structured_output"]


def printable(text: str) -> str:
    """Text on one line, with no control characters to act on a terminal."""
    return " ".join("".join(c if c.isprintable() else " " for c in text).split())


def plain(text: str) -> str:
    """Claude's words on one line, with no control characters, and nothing a site would link or mention by itself.

    U+2060, a joiner that does not show, splits each address, @name and #number.
    It is added, never swapped for text taken out, which could join the rest into a new one."""
    return re.sub(r"@|:(?=//)|(?<=www)(?=\.)|\.(?=[A-Za-z]{2,}[/?#])|#(?=\d)", "\\g<0>\u2060", printable(text), flags=re.I)


def unclosing(text: str) -> str:
    """Issue IDs split, since one after a word such as "fixes" would close that issue when the PR merges."""
    return re.sub(r"\b([A-Za-z]\w*)-(?=\d)", "\\1-\u2060", text)


def inert(text: str) -> str:
    """Plain text as Markdown that shows as itself: every mark is escaped, but for `code` with no backtick in it.

    Linear links a bare name such as evil.com, so its dots are split too, and an address
    even when a joiner splits it, so its @ becomes the wide one."""
    def shown(part: str) -> str:
        part = re.sub(r"\.(?=\w)", ".\u2060", part.replace("@\u2060", "\uff20"))
        return re.sub(r"[\\`*_\[\]<>#!|~&$]", r"\\\g<0>", part)

    parts = re.split(r"`([^`]+)`", text)
    return "".join(f"`{part}`" if n % 2 else shown(part) or (" " if 0 < n < len(parts) - 1 else "")
                   for n, part in enumerate(parts))


def check_verdict(value: object, others: list[Issue], issue: str, copy: Copy) -> Verdict:
    """The verdict, once every part of it holds up; else a Problem, and nothing is delivered."""
    if not isinstance(value, dict) or set(value) != set(VERDICT_PARTS):
        raise Problem("the verdict does not have the parts it should")
    for key, allowed in (("kind", KINDS), ("confidence", CONFIDENCES), ("priority", PRIORITIES)):
        if value[key] not in allowed:
            raise Problem(f"the verdict's {key} is not one of {', '.join(allowed)}")
    texts: dict[str, str] = {}
    for key, limit in TEXT_LIMITS.items():
        text = value[key]
        if not isinstance(text, str) or not text.strip() or len(text) > limit:
            raise Problem(f"the verdict's {key} should be text of up to {limit} characters")
        texts[key] = plain(text)
    places: list[Place] = []
    if not isinstance(value["places"], list) or len(value["places"]) > 5:
        raise Problem("the verdict's places should list at most five")
    root = copy.root.resolve()
    for place in value["places"]:
        name, line = (place.get("file"), place.get("line")) if isinstance(place, dict) else (None, None)
        if not isinstance(name, str) or not isinstance(line, int):
            raise Problem("one of the verdict's places is not a file and a line")
        file = (root / name).resolve()
        if not file.is_relative_to(root) or not file.is_file():
            raise Problem(f"the verdict names a file that does not exist: {name[:200]}")
        lines = len(file.read_bytes().splitlines())
        if not 1 <= line <= max(lines, 1):
            raise Problem(f"the verdict names line {line} of {name[:200]}, which has {lines}")
        places.append({"file": str(file.relative_to(root)), "line": line})
    known = {o.id for o in others} - {issue}
    if not isinstance(value["duplicates"], list) or any(d not in known for d in value["duplicates"]):
        raise Problem("the verdict names a duplicate that is not one of the team's open issues")
    return {"kind": str(value["kind"]), "confidence": str(value["confidence"]), "priority": str(value["priority"]),
            "summary": texts["summary"], "cause": texts["cause"], "next_step": texts["next_step"],
            "places": places, "duplicates": [str(d) for d in value["duplicates"]]}


def signature(automation: str) -> str:
    return f"_{automation.capitalize()}, a keel automation. It read the code and ran nothing._"


def report_for(automation: str, verdict: Verdict, single_repo: bool, shown_as: Callable[[str], str]) -> str:
    """The verdict to read. `shown_as` is str for a terminal and inert for a site that renders Markdown."""
    def shown(p: Place) -> str:
        return f"`{p['file'].split('/', 1)[1] if single_repo and '/' in p['file'] else p['file']}:{p['line']}`"
    parts = [f"**{verdict['kind'].capitalize()}**, suggested priority: {verdict['priority']}", shown_as(verdict["summary"]),
             f"**Likely cause** ({verdict['confidence']} confidence): {shown_as(verdict['cause'])}"]
    if verdict["places"]:
        parts.append("**Where:** " + ", ".join(shown(p) for p in verdict["places"]))
    if verdict["duplicates"]:
        parts.append("**Looks the same as:** " + ", ".join(verdict["duplicates"]))
    return "\n\n".join([*parts, f"**Next:** {shown_as(verdict['next_step'])}", signature(automation)]) + "\n"


# --- One fix ---------------------------------------------------------------


class Claim(TypedDict):
    """What Claude says it did, its shape checked and its result not yet."""
    outcome: str
    summary: str
    cause: str
    headline: str
    tests: list[str]
    command: str


def check_claim(value: object) -> Claim:
    if not isinstance(value, dict) or set(value) != set(FIX_PARTS):
        raise Problem("the answer does not have the parts it should")
    tests = value["tests"]
    if not isinstance(tests, list) or not all(isinstance(t, str) for t in tests):
        raise Problem("the answer's tests should be a list of paths")
    texts: dict[str, str] = {}
    for key, limit in FIX_LIMITS.items():
        if not isinstance(value[key], str) or len(value[key]) > limit:
            raise Problem(f"the answer's {key} should be text of up to {limit} characters")
        texts[key] = value[key].strip() if key == "command" else unclosing(plain(value[key]))
    if texts["command"] and not texts["command"].isprintable():
        raise Problem("the answer's command should be one line")
    return {"outcome": str(value["outcome"]), "summary": texts["summary"], "cause": texts["cause"],
            "headline": texts["headline"], "tests": [os.path.normpath(t) for t in tests], "command": texts["command"]}


def fix_settings(work: Path, reads: list[str]) -> str:
    """Claude Code's sandbox for the fix stage: commands see the copy and the system, and no network."""
    return json.dumps({"sandbox": {
        "enabled": True, "failIfUnavailable": True, "allowUnsandboxedCommands": False, "autoAllowBashIfSandboxed": True,
        "filesystem": {"denyRead": [str(Path.home()), "/run"], "allowRead": [str(work), *reads]},
        "network": {"allowedDomains": [], "allowLocalBinding": True},
        "credentials": {"envVars": [{"name": n, "mode": "deny"} for n in ENV_KEPT
                                    if n.startswith(("ANTHROPIC", "CLAUDE_CODE"))]}}})


def sandboxed(command: str, cwd: Path, reads: list[str]) -> tuple[int, str]:
    """A command's exit code and the end of its output, run with no network, home folder or key."""
    home = str(Path.home())
    args = ["bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp",
            "--tmpfs", home]
    for path in reads:
        args += ["--ro-bind", path, path]
    args += ["--bind", str(cwd), str(cwd), "--chdir", str(cwd), "--unshare-all", "--die-with-parent", "--new-session",
             "--clearenv", "--setenv", "HOME", home, "--setenv", "PATH", os.environ["PATH"], "--setenv", "LANG", "C.UTF-8",
             "--setenv", "CI", "1", "bash", "-c", command]
    try:
        done = subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace", timeout=600)
    except subprocess.TimeoutExpired:
        raise Stopped(f"`{command}` took longer than 10 minutes") from None
    lines = re.sub(r"\x1b\[[0-9;]*[A-Za-z]", "", done.stdout).strip().splitlines()
    return done.returncode, "\n".join(line[:300] for line in lines[-30:])


class Workshop:
    """One fix's folders. `work` is Claude's. `proof` is the same code, which Claude never touches, and `git` holds
    the history the commit is made in, so nothing Claude leaves in its own .git is ever run."""

    def __init__(self, keel: str, repo: Path, root: Path) -> None:
        self.repo = repo
        self.git_dir, self.work, self.proof = root / "git", root / "work", root / "proof"
        self.base = run([keel, "base", str(repo)]).strip()
        self.url = run(["git", "-C", str(repo), "remote", "get-url", "origin"]).strip()
        run(["git", "-C", str(repo), "fetch", "--quiet", "origin", self.base], timeout=120,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": "ssh -o BatchMode=yes"})
        for folder in (self.git_dir, self.work):
            run(["git", "init", "--quiet", "-b", "bosun-start", str(folder)])
            run(["git", "-C", str(folder), "fetch", "--quiet", str(repo), f"refs/remotes/origin/{self.base}"], timeout=300)
            self.start = run(["git", "-C", str(folder), "rev-parse", "FETCH_HEAD"]).strip()
        run(["git", "-C", str(self.git_dir), "update-ref", "HEAD", self.start])
        run(["git", "-C", str(self.git_dir), "read-tree", self.start])
        run(["git", "-C", str(self.work), "checkout", "--quiet", "-B", "bosun-start", self.start], timeout=300)
        config = json.loads(run([keel, "config", "--json", str(repo)]))
        self.fast: str = config.get("checks", {}).get("fast", "")
        provision: str = config.get("provision", {}).get("run", "")
        if not provision and (self.work / "package-lock.json").exists():
            provision = "npm ci"
        if provision:
            # The base branch's own code, before anything from the issue has touched it.
            run(["bash", "-c", f"cd {shlex.quote(str(self.work))} && {provision}"], timeout=900)
        run(["cp", "-a", "--reflink=auto", str(self.work), str(self.proof)], timeout=600)

    def git(self, *args: str, timeout: float = 120) -> str:
        return run(["git", f"--git-dir={self.git_dir / '.git'}", f"--work-tree={self.work}", *args], timeout=timeout)

    def changed(self) -> list[str]:
        """Every path Claude changed, once none of them is one it may not."""
        self.git("add", "--all")
        raw = self.git("diff", "--cached", "--raw", "--no-renames", "-z", self.start).split("\0")[:-1]
        paths: list[str] = []
        for meta, path in zip(raw[::2], raw[1::2]):
            if FIX_REFUSED.search(path):
                raise Stopped(f"it changed {path}, which an automation may not")
            if meta.split()[1] in ("120000", "160000"):
                raise Stopped(f"it made {path} a link, which an automation may not")
            paths.append(path)
        lines = sum(int(n) for row in self.git("diff", "--cached", "--numstat", "--no-renames", self.start).splitlines()
                    for n in row.split("\t")[:2] if n.isdigit())
        if len(paths) > FIX_FILES or lines > FIX_LINES:
            raise Stopped(f"its change is too big for an automation: {len(paths)} files, {lines} lines")
        return paths

    def put(self, paths: list[str]) -> None:
        """Bring these paths of the proof copy to what Claude left, as committed files, not from its folder."""
        for path in paths:
            target = self.proof / path
            entry = self.git("ls-files", "--stage", "--", f":(literal){path}")
            if not entry:
                target.unlink(missing_ok=True)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            mode, blob = entry.split()[:2]
            data = subprocess.run(["git", f"--git-dir={self.git_dir / '.git'}", "cat-file", "blob", blob],
                                  capture_output=True, check=True, timeout=60).stdout
            target.write_bytes(data)
            target.chmod(0o755 if mode == "100755" else 0o644)

    def prove(self, claim: Claim, reads: list[str]) -> tuple[str, str]:
        """The test's output without the fix, where it must fail, and with it, where it must pass twice."""
        changed, tests, command = self.changed(), claim["tests"], claim["command"].strip()
        if not tests or not command or any(t not in changed for t in tests):
            raise Stopped("it gave no regression test that it added or changed")
        if set(changed) == set(tests):
            raise Stopped("it changed only tests")
        self.put(tests)
        code, before = sandboxed(command, self.proof, reads)
        if code == 0:
            raise Stopped("its regression test passes without the fix, so it proves nothing")
        if code in (126, 127):
            raise Stopped(f"its test command does not run: {before[-300:]}")
        self.put(changed)
        after = ""
        for _ in range(2):
            code, after = sandboxed(command, self.proof, reads)
            if code:
                raise Stopped(f"its regression test fails with the fix, in a clean copy: {after[-300:]}")
        if self.fast:
            code, out = sandboxed(self.fast, self.proof, reads)
            if code:
                raise Stopped(f"the repository's quick check fails with the fix: {out[-300:]}")
        return before, after

    def open_pr(self, branch: str, title: str, message: str, body: str) -> str:
        self.git("commit", "--quiet", "--no-verify", "-m", title, "-m", message)
        self.git("push", "--quiet", self.url, f"HEAD:refs/heads/{branch}", timeout=300)
        made = subprocess.run(["gh", "pr", "create", "--draft", "--base", self.base, "--head", branch, "--title", title,
                               "--body-file", "-"], cwd=self.repo, input=body, capture_output=True, text=True, timeout=120)
        if made.returncode:
            raise Problem(f"the fix is pushed as {branch}, but its PR did not open: {made.stderr.strip()[-300:]}")
        return made.stdout.strip().splitlines()[-1]


def fix_line(fix: Fix) -> str:
    return fix.get("said", f"fix {fix['status']}")


def pr_body(issue: str, automation: str, claim: Claim, before: str, after: str, fast: str) -> str:
    def block(text: str) -> str:
        # Longer than any run of tildes inside, so nothing in it can end the block.
        fence = "~" * max([4, *(len(tildes) + 1 for tildes in re.findall("~+", text))])
        return f"{fence}text\n{unclosing(text)}\n{fence}"
    checked = f"The repository's quick check, `{fast}`, passes too.\n\n" if fast else ""
    return (f"{inert(claim['summary'])}\n\n**Cause:** {inert(claim['cause'])}\n\n## Proof\n\n"
            f"keel ran this in a clean copy of the base branch:\n\n{block(claim['command'])}\n\n"
            f"Without the fix, it fails:\n\n{block(before)}\n\nWith it, it passes, twice:\n\n{block(after)}\n\n{checked}"
            f"Fixes {issue}\n\n_{automation.capitalize()}, a keel automation, wrote this. Nobody has reviewed it yet._\n")


# --- The commands ----------------------------------------------------------


class Auto:
    def __init__(self, keel: str, state: Path, you: Path) -> None:
        self.keel = keel
        self.dir = state / "auto"
        self.you = you
        self.config = you / "auto.toml"
        self.shipped = Path(keel).resolve().parent.parent
        self.by_hand: set[str] = set()

    def say(self, line: str) -> None:
        self.dir.mkdir(parents=True, exist_ok=True)
        with (self.dir / "log").open("a") as log:
            log.write(f"{stamp(now())} {line}\n")
        print(line, flush=True)

    def watches(self, automation: str = "") -> list[Watch]:
        if not self.config.exists():
            return []
        try:
            tables = tomllib.loads(self.config.read_text())
        except tomllib.TOMLDecodeError as e:
            raise Problem(f"{self.config} is not valid TOML: {e}") from None
        if set(tables) - {"watch"} or not isinstance(tables.get("watch", []), list):
            raise Problem(f"{self.config} should hold only [[watch]] tables")
        found = [watch_from(t, f"{self.config}, watch {n}") for n, t in enumerate(tables.get("watch", []), 1)]
        names = [(w.automation, w.slug) for w in found]
        if len(set(names)) < len(names):
            raise Problem(f"{self.config} watches the same team or repository twice for one automation")
        return [w for w in found if automation in ("", w.automation)]

    def instructions(self, automation: str, stage: str) -> str:
        for home in (self.you, self.shipped):
            path = home / "automations" / automation / f"{stage}.md"
            if path.is_file():
                return path.read_text()
        raise Problem(f"there is no automation named {automation}" if stage == "triage" else f"{automation} has no {stage} stage")

    # on.json: {automation: {watch slug: the time it is on since}}
    def on(self) -> dict[str, dict[str, str]]:
        path = self.dir / "on.json"
        return json.loads(path.read_text()) if path.exists() else {}

    def set_on(self, on: dict[str, dict[str, str]]) -> None:
        write_atomic(self.dir / "on.json", json.dumps(on, indent=1) + "\n")

    def record_path(self, watch: Watch, issue: str) -> Path:
        if not re.fullmatch(r"#?[A-Za-z0-9_-]+", issue):
            raise Problem(f"{issue} is not an issue ID")
        return self.dir / watch.automation / watch.slug / f"{issue.lstrip('#')}.json"

    def record(self, watch: Watch, issue: str) -> Record | None:
        path = self.record_path(watch, issue)
        return json.loads(path.read_text()) if path.exists() else None

    def save(self, watch: Watch, record: Record) -> None:
        write_atomic(self.record_path(watch, record["issue"]), json.dumps(record, indent=1, ensure_ascii=False) + "\n")

    def records(self, watch: Watch) -> list[Record]:
        found: list[Record] = [json.loads(p.read_text()) for p in (self.dir / watch.automation / watch.slug).glob("*.json")]
        return sorted(found, key=lambda r: r["attempts"][-1])

    @contextmanager
    def lock(self, wait: bool, name: str = "lock") -> Iterator[bool]:
        self.dir.mkdir(parents=True, exist_ok=True)
        with (self.dir / name).open("w") as held:
            try:
                fcntl.flock(held, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
            except BlockingIOError:
                yield False
                return
            yield True

    def started(self, watch: Watch, stage: str) -> Path:
        return self.dir / watch.automation / f"{watch.slug}.{stage}"

    def count(self, watch: Watch, stage: str) -> None:
        """Note a run in a list of its own, since running an issue again starts its record afresh."""
        path = self.started(watch, stage)
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("a") as starts:
            starts.write(stamp(now()) + "\n")

    def today(self, watch: Watch, stage: str) -> int:
        path = self.started(watch, stage)
        today = dt.datetime.now().astimezone().date()
        return sum(parse_stamp(s).astimezone().date() == today for s in path.read_text().split()) if path.exists() else 0

    def triage(self, watch: Watch, tracker: Tracker, issue: Issue, record: Record) -> None:
        """One attempt: saved before it starts, so a crash counts as one."""
        self.count(watch, "runs")
        record["attempts"].append(stamp(now()))
        record["status"] = "running"
        self.save(watch, record)
        self.say(f"{watch.automation} {issue.id}: started")
        try:
            with tempfile.TemporaryDirectory(prefix="keel-auto-") as tmp:
                root = Path(tmp).resolve() / "code"
                root.mkdir()
                instructions = self.instructions(watch.automation, "triage")
                detail, others, copy = tracker.get(issue.id), tracker.others(), copy_repos(self.keel, watch, root)
                prompt = prompt_for(instructions, detail, {
                    "other_open_issues": [f"{o.id} {o.title[:200]}" for o in others if o.id != issue.id],
                    "recent_commits": copy.commits})
                answer = ask_claude(prompt, root, ["--tools", "Read,Grep,Glob"], VERDICT_SCHEMA, watch.minutes, watch.model)
                verdict = check_verdict(answer, others, issue.id, copy)
        except Problem as e:
            record["status"] = "failed" if len(record["attempts"]) >= ATTEMPTS else "retry"
            record["error"] = str(e)
            self.save(watch, record)
            self.say(f"{watch.automation} {issue.id}: {'failed' if record['status'] == 'failed' else 'will retry'}: {e}")
            return
        record["verdict"] = verdict
        record["report"] = report_for(watch.automation, verdict, len(watch.repos) == 1, str)
        record["status"] = "delivering"
        if watch.fix and verdict["kind"] in ("bug", "performance") and verdict["confidence"] != "low" and verdict["places"] \
                and not verdict["duplicates"]:
            record["fix"] = {"status": "due"}
        record.pop("error", None)
        self.save(watch, record)

    def deliver(self, watch: Watch, tracker: Tracker, record: Record) -> None:
        """Safe to run again after a crash: an issue that already has the comment gets no second one."""
        issue, report = record["issue"], record.get("report", "")
        record["deliveries"] = record.get("deliveries", 0) + 1
        self.save(watch, record)
        try:
            if watch.report == "comment":
                if any(signature(watch.automation) in c for c in tracker.get(issue).comments):
                    self.say(f"{watch.automation} {issue}: already has a comment, so none was added")
                elif "verdict" in record:
                    record["comment"] = tracker.comment(
                        issue, report_for(watch.automation, record["verdict"], len(watch.repos) == 1, inert))
            record["status"] = "done"
            record.pop("error", None)
        except Problem as e:
            record["error"] = f"the verdict could not be posted: {e}"
            record["status"] = "failed" if record["deliveries"] >= DELIVERIES else "delivering"
        self.save(watch, record)
        if record["status"] != "done":
            self.say(f"{watch.automation} {issue}: {record.get('error')}")
            return
        verdict = record.get("verdict")
        if verdict:
            self.say(f"{watch.automation} {issue}: {verdict['kind']}, {verdict['priority']} priority")
        self.notify(watch, record, report)

    def notify(self, watch: Watch, record: Record, message: str) -> None:
        if not watch.notify:
            return
        text = f"{record['issue']} {record['title']}\n{record['url']}\n\n{message}"
        try:
            subprocess.run(["sh", "-c", watch.notify], input=text, text=True, timeout=60, check=True, capture_output=True)
        except (subprocess.SubprocessError, OSError) as e:
            self.say(f"{watch.automation} {record['issue']}: notify failed: {e}")

    def fix(self, watch: Watch, tracker: Tracker, record: Record) -> None:
        """The second stage, tried once: it costs too much to repeat, and a person can always run it again."""
        name = f"{watch.automation} {record['issue']}"
        self.count(watch, "fixes")
        fix: Fix = {"status": "running"}
        record["fix"] = fix
        self.save(watch, record)
        self.say(f"{name}: fixing")
        try:
            fix["pr"] = self.fix_to_pr(watch, tracker, record)
            fix["status"], fix["said"] = "opened", f"opened a draft PR: {fix['pr']}"
        except Stopped as e:
            fix["status"], fix["said"] = "stopped", f"no fix: {e}"
        except Problem as e:
            fix["status"], fix["said"] = "failed", f"the fix failed: {e}"
        fix["said"] = printable(fix_line(fix))
        self.save(watch, record)
        self.say(f"{name}: {fix_line(fix)}")
        self.notify(watch, record, fix_line(fix) + "\n")

    def fix_to_pr(self, watch: Watch, tracker: Tracker, record: Record) -> str:
        def owned() -> IssueDetail:
            found = tracker.get(record["issue"])
            if found.owner:
                raise Stopped(f"{found.owner} has it")
            return found
        verdict = record.get("verdict")
        if not verdict or not verdict["places"]:
            raise Stopped("triage named no place to start from")
        instructions = self.instructions(watch.automation, "fix") + "\n" + (self.shipped / "rules" / "principles.md").read_text()
        folder = verdict["places"][0]["file"].split("/", 1)[0]
        repo = next((p for r in watch.repos if (p := Path(r).expanduser()).name == folder), None)
        if repo is None:
            raise Stopped(f"{folder} is no longer watched")
        issue = owned()
        branch = f"{watch.automation}/{issue.id.lstrip('#').lower()}"
        reads = [str(Path(r).expanduser()) for r in watch.reads]
        with tempfile.TemporaryDirectory(prefix="keel-fix-", dir="/var/tmp", ignore_cleanup_errors=True) as tmp:
            shop = Workshop(self.keel, repo, Path(tmp).resolve())
            if run(["git", "ls-remote", "--heads", shop.url, branch]).strip():
                raise Stopped(f"the branch {branch} already exists")
            commits = run(["git", "-C", str(shop.git_dir), "log", "-40", "--date=short", "--format=%h %ad %s", shop.start])
            triaged: Json = {"kind": verdict["kind"], "cause": verdict["cause"], "next_step": verdict["next_step"],
                             "places": [f"{p['file'].split('/', 1)[1]}:{p['line']}" for p in verdict["places"]
                                        if p["file"].startswith(folder + "/")]}
            claim = check_claim(ask_claude(
                prompt_for(instructions, issue, {"triage": triaged, "recent_commits": commits}), shop.work,
                ["--tools", "Read,Grep,Glob,Edit,Write,Bash", "--allowedTools", "Bash", "Edit", "Write",
                 "--settings", fix_settings(shop.work, reads)], FIX_SCHEMA, watch.fix_minutes, watch.model))
            if claim["outcome"] != "fixed":
                raise Stopped(f"{claim['outcome'].replace('_', ' ')}: {claim['summary']}")
            if not claim["headline"] or not claim["summary"] or not claim["cause"]:
                raise Problem("the answer says it is fixed, but not what or why")
            before, after = shop.prove(claim, reads)
            owned()
            if not self.wanted(watch, record):
                raise Stopped("it was turned off")
            return shop.open_pr(branch, f"{issue.id} {claim['headline']}", claim["summary"],
                                pr_body(issue.id, watch.automation, claim, before, after, shop.fast))

    def wanted(self, watch: Watch, record: Record) -> bool:
        """Whether a fix may still open its PR: its watch is on, or the user ran it by hand."""
        return record["issue"] in self.by_hand or (self.is_on(watch) and any(w.fix and w.slug == watch.slug for w in self.watches()))

    def fixes(self) -> int:
        with self.lock(wait=False, name="lock-fixes") as mine:
            if not mine:
                return 0
            for watch in self.watches():
                if not watch.fix or not self.is_on(watch):
                    continue
                for record in self.records(watch):
                    fix = record.get("fix")
                    if not fix or record["status"] != "done":
                        continue
                    if fix["status"] == "running":
                        fix["status"], fix["said"] = "failed", "the fix failed: it was cut off"
                        self.save(watch, record)
                        self.say(f"{watch.automation} {record['issue']}: {fix_line(fix)}")
                    elif fix["status"] == "due" and self.today(watch, "fixes") < watch.fixes_a_day and self.is_on(watch):
                        self.fix(watch, tracker_for(watch), record)
        return 0

    def due(self, record: Record | None) -> bool:
        if record is None:
            return True
        if record["status"] not in ("retry", "running") or len(record["attempts"]) >= ATTEMPTS:
            return False
        return now() - parse_stamp(record["attempts"][-1]) >= RETRY_AFTER

    def settle(self, watch: Watch, tracker: Tracker) -> None:
        """Finish what an earlier run left: a verdict not delivered, or a last attempt that was cut off."""
        for record in self.records(watch):
            if record["status"] == "delivering":
                self.deliver(watch, tracker, record)
            elif record["status"] == "running" and len(record["attempts"]) >= ATTEMPTS:
                record["status"], record["error"] = "failed", "it was cut off twice"
                self.save(watch, record)
                self.say(f"{watch.automation} {record['issue']}: failed: it was cut off twice")

    def is_on(self, watch: Watch) -> bool:
        return watch.slug in self.on().get(watch.automation, {})

    def tick(self) -> int:
        failed = 0
        with self.lock(wait=False) as mine:
            if not mine:
                return 0
            on = self.on()
            for watch in self.watches():
                if watch.automation in on and watch.slug not in on[watch.automation]:
                    # Added to auto.toml since: it starts from now.
                    on[watch.automation][watch.slug] = stamp(now())
                    self.set_on(on)
            for watch in self.watches():
                if not self.is_on(watch):
                    continue
                trouble = self.dir / watch.automation / f"{watch.slug}.trouble"
                try:
                    self.tick_watch(watch, parse_stamp(on[watch.automation][watch.slug]))
                    trouble.unlink(missing_ok=True)
                except Problem as e:
                    failed = 1
                    if not trouble.exists() or trouble.read_text() != str(e):
                        self.say(f"{watch.automation} {watch.name}: {e}")
                        write_atomic(trouble, str(e))
        return failed

    def tick_watch(self, watch: Watch, since: dt.datetime) -> None:
        tracker = tracker_for(watch)
        self.settle(watch, tracker)
        for issue in tracker.new(since):
            if not self.is_on(watch):
                return
            record = self.record(watch, issue.id)
            if not self.due(record):
                continue
            if self.today(watch, "runs") >= watch.runs_a_day:
                raise Problem(f"reached {watch.runs_a_day} runs today; the rest wait until tomorrow")
            record = record or {"issue": issue.id, "title": printable(issue.title), "url": issue.url, "status": "running", "attempts": []}
            self.triage(watch, tracker, issue, record)
            if record["status"] == "delivering" and self.is_on(watch):
                self.deliver(watch, tracker, record)

    def turn_on(self, automation: str, fix: bool) -> int:
        self.instructions(automation, "triage")
        if fix:
            self.instructions(automation, "fix")
            check_fix_tools()
        here = self.watch_here(automation)
        watches = self.watches(automation)
        if here and all((w.team, w.github) != (here.team, here.github) for w in watches):
            tracker_for(here).check()
            self.add(here)
        if fix:
            self.set_fix(automation, here)
        watches = self.watches(automation)
        if not watches:
            raise Problem(f"nothing to watch: run this inside a repository, or add a [[watch]] to {self.config}")
        for watch in watches:
            tracker_for(watch).check()
        on = self.on()
        on[automation] = {**{w.slug: stamp(now()) for w in watches}, **on.get(automation, {})}
        self.set_on(on)
        self.say(f"{automation}: on, watching {', '.join(w.name for w in watches)} for issues filed from now on")
        for watch in watches:
            print(f"  {watch.name}: {'new ' + watch.state + ' issues' if watch.team else 'new issues'}, read against "
                  f"{', '.join(watch.repos)}; verdicts go to {'you' if watch.report == 'me' else 'a comment on the issue'}"
                  + ("; a bug it is sure of gets a draft PR" if watch.fix else ""))
        print(f"Change any of this in {self.config}.")
        self.install_timer()
        return 0

    def watch_here(self, automation: str) -> Watch | None:
        """A watch for the repository the user is in, from its repo config, and from its main checkout."""
        try:
            common = Path(run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"]).strip())
        except Problem:
            return None
        repo = common.parent if common.name == ".git" else Path(run(["git", "rev-parse", "--show-toplevel"]).strip())
        home = str(Path.home())
        shown = str(repo).replace(home, "~", 1) if str(repo).startswith(home + "/") else str(repo)
        linear = json.loads(run([self.keel, "config", "--json"])).get("linear", {})
        if linear.get("team"):
            return Watch(automation, [shown], team=linear["team"], key=linear.get("key", ""))
        name = run(["gh", "repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner"]).strip()
        return Watch(automation, [shown], github=name)

    def add(self, watch: Watch) -> None:
        source = (f"team = {json.dumps(watch.team)}\nkey = {json.dumps(watch.key)}   # the name of the variable, never the key\n"
                  f"state = {json.dumps(watch.state)}\n") if watch.team else f"github = {json.dumps(watch.github)}\n"
        block = (f"[[watch]]\nautomation = {json.dumps(watch.automation)}\n{source}"
                 f"repos = {json.dumps(watch.repos)}   # add more to let it choose\n"
                 f"report = {json.dumps(watch.report)}   # or \"comment\"\n")
        old = self.config.read_text() if self.config.exists() else "# What keel's automations watch; keel's docs/auto.md describes each key.\n"
        write_atomic(self.config, f"{old.rstrip()}\n\n{block}")

    def set_fix(self, automation: str, here: Watch | None) -> None:
        """Set fix = true on the watch for the repository the user is in, or on the only one there is."""
        watches = self.watches()
        fits = [n for n, w in enumerate(watches) if w.automation == automation
                and (here is None or (w.team, w.github) == (here.team, here.github))]
        if len(fits) != 1:
            raise Problem(f"run this inside the repository to fix, or set fix = true on its watch in {self.config}")
        if watches[fits[0]].fix:
            return
        old = self.config.read_text()
        start = [m.start() for m in re.finditer(r"^[ \t]*\[\[[ \t]*watch[ \t]*\]\][^\n]*\n", old, re.M)] + [len(old)]
        block = old[start[fits[0]]:start[fits[0] + 1]]
        block, said = re.subn(r"^([ \t]*fix[ \t]*=[ \t]*)false", r"\1true", block, flags=re.M)
        if not said:
            head, rest = block.split("\n", 1)
            block = f"{head}\nfix = true   # open a draft PR for a bug it is sure of\n{rest}"
        write_atomic(self.config, old[:start[fits[0]]] + block + old[start[fits[0] + 1]:])
        if not self.watches()[fits[0]].fix:
            write_atomic(self.config, old)
            raise Problem(f"could not set fix = true in {self.config}: add it to the watch yourself")

    def turn_off(self, automation: str) -> int:
        on = self.on()
        if on.pop(automation, None) is None:
            print(f"{automation} is not on")
            return 0
        self.set_on(on)
        self.say(f"{automation}: off")
        if not on:
            self.remove_timer()
        return 0

    def units(self) -> Path:
        return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "systemd" / "user"

    def systemd(self) -> bool:
        if not shutil.which("systemctl"):
            return False
        return subprocess.run(["systemctl", "--user", "show-environment"], capture_output=True).returncode == 0

    def install_timer(self) -> None:
        if not self.systemd():
            print("There is no systemd here, so leave `keel auto watch` running in a terminal.")
            return
        keel = self.keel
        if not (self.shipped / ".git").exists():
            # The plugin's folder is renamed by every update, so the timer goes through the launcher that finds it.
            launcher = self.dir / "keel"
            shutil.copy(self.shipped / "extras" / "keel", launcher)
            launcher.chmod(0o755)
            keel = str(launcher)
        kept = "".join(f'Environment="{k}={os.environ[k]}"\n' for k in ("PATH", "CLAUDE_CONFIG_DIR", "XDG_STATE_HOME") if os.environ.get(k))
        for unit, verb in UNITS.items():
            write_atomic(self.units() / f"{unit}.service",
                         f"# Written by `keel auto on`; `keel auto off` removes it.\n[Unit]\nDescription=keel {verb}\n\n"
                         f'[Service]\nType=oneshot\nExecStart="{keel}" {verb}\n{kept}')
            write_atomic(self.units() / f"{unit}.timer",
                         f"# Written by `keel auto on`; `keel auto off` removes it.\n[Unit]\nDescription=keel {verb}, every minute\n\n"
                         "[Timer]\nOnActiveSec=5s\nOnUnitInactiveSec=60s\nAccuracySec=5s\n\n[Install]\nWantedBy=timers.target\n")
        run(["systemctl", "--user", "daemon-reload"])
        run(["systemctl", "--user", "enable", "--now", *(f"{u}.timer" for u in UNITS)])
        print("It checks every minute, from a systemd timer.")
        try:
            lingers = run(["loginctl", "show-user", pwd.getpwuid(os.getuid()).pw_name, "--property=Linger"]).strip() == "Linger=yes"
        except Problem:
            lingers = True
        if not lingers:
            print("It stops when you log out; `loginctl enable-linger` keeps it going.")

    def remove_timer(self) -> None:
        timers = [f"{u}.timer" for u in UNITS if (self.units() / f"{u}.timer").exists()]
        if not timers:
            return
        if self.systemd():
            run(["systemctl", "--user", "disable", "--now", *timers])
        for unit in UNITS:
            for kind in ("service", "timer"):
                (self.units() / f"{unit}.{kind}").unlink(missing_ok=True)
        if self.systemd():
            run(["systemctl", "--user", "daemon-reload"])

    def why_not_checking(self) -> str:
        on = self.on()
        if not on:
            return ""
        if not self.systemd():
            return "There is no systemd here, so issues are checked only while `keel auto watch` runs in a terminal."
        # One unit at a time: given several, is-active passes when any one is active.
        stopped = [f"{u}.timer" for u in UNITS
                   if subprocess.run(["systemctl", "--user", "is-active", f"{u}.timer"], capture_output=True).returncode]
        if not stopped:
            return ""
        return (f"! {' and '.join(stopped)} {'is' if len(stopped) == 1 else 'are'} not running. "
                f"Run `keel auto on {next(iter(on))}` in a repository it watches to start checking again.")

    def show(self) -> int:
        watches = self.watches()
        if not watches:
            print("Nothing is watched. Run `keel auto on bosun` inside a repository.")
            return 0
        for watch in watches:
            since = self.on().get(watch.automation, {}).get(watch.slug)
            print(f"{watch.automation} {watch.name}: " + (f"on since {since[:16].replace('T', ' ')} UTC, "
                  f"{self.today(watch, 'runs')} of {watch.runs_a_day} runs today" if since else "off"))
            trouble = self.dir / watch.automation / f"{watch.slug}.trouble"
            if since and trouble.exists():
                print(f"  ! {trouble.read_text()}")
            for r in self.records(watch)[-10:][::-1]:
                verdict = r.get("verdict")
                said = f"{verdict['kind']}, {verdict['priority']} priority" if r["status"] == "done" and verdict else \
                    f"{r['status']}: {r['error']}" if "error" in r else r["status"]
                print(f"  {r['issue']}  {said}  {r['title'][:70]}")
                if "fix" in r:
                    print(f"    {fix_line(r['fix'])}")
        if why := self.why_not_checking():
            print(why)
        return 0

    def run_one(self, automation: str, issue: str, fix: bool) -> int:
        """Triage an issue the user names, whether or not its watch is on or it was handled before."""
        self.instructions(automation, "triage")
        watches = self.watches(automation)
        issue = issue if issue.startswith("#") or not issue.isdigit() else f"#{issue}"
        fits = [w for w in watches if (w.github if issue.startswith("#") else issue.upper().startswith(w.team.upper() + "-") and w.team)]
        if not fits:
            here = self.watch_here(automation)
            fits = [here] if here else []
        if len(fits) != 1:
            raise Problem(f"{len(fits)} watches fit {issue}; run this inside its repository")
        if fix:
            check_fix_tools()
        watch, tracker = replace(fits[0], fix=fix), tracker_for(fits[0])
        with self.lock(wait=True):
            detail = tracker.get(issue)
            record: Record = {"issue": detail.id, "title": printable(detail.title), "url": detail.url, "status": "running", "attempts": []}
            self.triage(watch, tracker, detail, record)
            if record["status"] == "delivering":
                self.deliver(watch, tracker, record)
        if record["status"] != "done":
            return 1
        print("\n" + record.get("report", ""))
        if "comment" in record:
            print(record["comment"])
        if not fix:
            return 0
        if "fix" not in record:
            print("No fix: that is only for a bug or slowness it is sure enough of, with no duplicate.")
            return 1
        self.by_hand.add(record["issue"])
        with self.lock(wait=True, name="lock-fixes"):
            self.fix(watch, tracker, record)
        return 0 if record["fix"]["status"] == "opened" else 1

    def logs(self, issue: str) -> int:
        if not issue:
            log = self.dir / "log"
            print("".join(log.read_text().splitlines(keepends=True)[-40:]) if log.exists() else "Nothing yet.\n", end="")
            return 0
        found = [r for w in self.watches() if (r := self.record(w, issue.upper()))]
        if not found:
            raise Problem(f"there is nothing on {issue}")
        for r in found:
            print(f"{r['issue']} {r['title']}\n{r['url']}\n{r['status']}, {len(r['attempts'])} attempt(s), last at {r['attempts'][-1]}")
            print("\n" + r["report"] if "report" in r else r.get("error", ""))
            if "fix" in r:
                print(fix_line(r["fix"]))
        return 0

    def watch(self) -> int:
        print("Checking every minute. Press Ctrl-C to stop.")
        fixer: subprocess.Popen[bytes] | None = None
        try:
            while True:
                self.tick()
                if fixer is None or fixer.poll() is not None:
                    fixer = subprocess.Popen([self.keel, "auto", "tick", "--fixes"])
                time.sleep(60)
        finally:
            if fixer:
                fixer.terminate()


def check_fix_tools() -> None:
    missing = [t for t in ("bwrap", "socat", "gh") if not shutil.which(t)]
    if missing:
        raise Problem(f"a fix runs code in a sandbox, which needs {' and '.join(missing)}: install bubblewrap, socat and gh first")
    code, out = sandboxed("true", Path(tempfile.gettempdir()).resolve(), [])
    if code:
        raise Problem(f"the sandbox does not start here: {out[-300:]}")


def main() -> int:
    keel, state, you, *rest = sys.argv[1:]
    parser = argparse.ArgumentParser(prog="keel auto")
    verbs = parser.add_subparsers(dest="verb", required=True)
    for verb in ("on", "off", "run"):
        verbs.add_parser(verb).add_argument("automation")
    verbs.choices["run"].add_argument("issue")
    for verb in ("on", "run"):
        verbs.choices[verb].add_argument("--fix", action="store_true")
    verbs.add_parser("logs").add_argument("issue", nargs="?", default="")
    for verb in ("list", "tick", "watch"):
        verbs.add_parser(verb)
    verbs.choices["tick"].add_argument("--fixes", action="store_true")
    args = parser.parse_args(rest)
    auto = Auto(keel, Path(state), Path(you))
    try:
        match args.verb:
            case "on":
                return auto.turn_on(args.automation, args.fix)
            case "off":
                return auto.turn_off(args.automation)
            case "run":
                return auto.run_one(args.automation, args.issue, args.fix)
            case "logs":
                return auto.logs(args.issue)
            case "list":
                return auto.show()
            case "tick":
                return auto.fixes() if args.fixes else auto.tick()
            case _:
                return auto.watch()
    except Problem as e:
        print(f"keel auto: {e}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
