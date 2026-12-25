"""PreToolUse guard for Bash, behind `keel hook git-guard`.

Refuses a merge, rebase, cherry-pick or revert that would move a protected
branch, the list `keel protected` prints for the repository it runs in, and
any of them when keel cannot print that list, as with a broken repo config. In
a tree with an active contracted run it also holds commits, pushes and PRs to
the contract's grants, and a push or PR to a passing verifier. Everywhere, it
refuses a gh call that posts the repo config's merge queue command, which only
`keel queue` may post.
Permission rules match command text and cannot see which branch is checked
out, so the check has to run here. Anything it cannot place, such as a git
call inside `bash -c` or a `cd` into `$VAR`, is refused rather than guessed:
a refusal costs a rephrase, a wrong guess costs a protected branch.

    python3 -I git-guard.py <keel> < event.json
"""

import hashlib
import json
import os
import re
import shlex
import subprocess
import sys

GUARDED = {"merge", "rebase", "cherry-pick", "revert"}
# Flags that leave the branch where it is, or finish an operation that could
# only have started off a protected branch.
HARMLESS = {"--abort", "--quit", "--continue", "--skip", "--edit-todo", "--show-current-patch"}
# Rebase options whose value is the next word, so it is not read as a branch.
REBASE_VALUED = {"--onto", "-s", "--strategy", "-X", "--strategy-option", "-x", "--exec"}
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
VERB_TEXT = re.compile(r"(?<![\w-])git(?![\w-]).*?(?<![\w-])(merge|rebase|cherry-pick|revert)(?![\w-])")


class Unplaceable(Exception):
    """The command runs a guarded verb somewhere this guard cannot follow."""


def tokens(command):
    lexer = shlex.shlex(command, posix=True, punctuation_chars="();<>|&\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    return list(lexer)


def simple_commands(command, cwd):
    """Yields (dir, argv) for each simple command, following cd and subshells.

    dir is None once a cd goes somewhere only the shell could resolve.
    """
    dirs = [cwd]
    argv = []
    skip_next = False
    for tok in tokens(command) + ["\n"]:
        if tok and all(c in "();<>|&\n" for c in tok):
            if any(c in "<>" for c in tok) and not tok.endswith("("):
                skip_next = True
                continue
            if argv:
                yield dirs[-1], argv
                if argv[0] in ("cd", "pushd"):
                    paths = [a for a in argv[1:] if not a.startswith("-") or a == "-"]
                    dirs[-1] = resolve(dirs[-1], paths[0]) if paths else os.path.expanduser("~")
                argv = []
            for c in tok:
                if c == "(":
                    dirs.append(dirs[-1])
                elif c == ")" and len(dirs) > 1:
                    dirs.pop()
            continue
        if skip_next:
            skip_next = False
            continue
        argv.append(tok)


def resolve(base, path):
    if base is None or "$" in path or "`" in path or path == "-":
        return None
    return os.path.normpath(os.path.join(base, os.path.expanduser(path)))


def git_call(directory, argv):
    """Returns (dir, verb, args) for a git call running a guarded verb, else None."""
    words = argv
    env_dir = False
    while words and ASSIGNMENT.match(words[0]):
        env_dir |= words[0].startswith(("GIT_DIR=", "GIT_WORK_TREE="))
        words = words[1:]
    if not words:
        return None
    if words[0] != "git":
        # A wrapper such as `bash -c` or `xargs` that names a guarded verb.
        if VERB_TEXT.search(" ".join(words)):
            raise Unplaceable(" ".join(words[:2]))
        return None
    i = 1
    while i < len(words) and words[i].startswith("-"):
        opt = words[i]
        if opt == "-C" and i + 1 < len(words):
            directory = resolve(directory, words[i + 1])
            i += 2
        elif opt == "-c" and i + 1 < len(words):
            if words[i + 1].startswith("alias."):
                raise Unplaceable(f"git -c {words[i + 1]}")
            i += 2
        elif opt.startswith(("--git-dir", "--work-tree", "--namespace")):
            env_dir = True
            i += 1
        else:
            i += 1
    if i >= len(words) or words[i] not in GUARDED:
        return None
    verb, args = words[i], words[i + 1 :]
    if env_dir or directory is None:
        raise Unplaceable(f"git {verb}")
    return directory, verb, args


def target_branch(directory, verb, args):
    """The branch the call would move, or None when it moves none."""
    if any(a in HARMLESS for a in args):
        return None
    if verb == "rebase":
        if "--update-refs" in args:
            raise Unplaceable("git rebase --update-refs")
        positional = []
        it = iter(args)
        for a in it:
            if a in REBASE_VALUED:
                next(it, None)
            elif not a.startswith("-"):
                positional.append(a)
        named = positional[0:1] if "--root" in args else positional[1:2]
        if named:
            return named[0].removeprefix("refs/heads/")
    head = subprocess.run(
        ["git", "-C", directory, "symbolic-ref", "--quiet", "--short", "HEAD"],
        capture_output=True,
        text=True,
    )
    return head.stdout.strip() or None


class Unprotectable(Exception):
    """`keel protected` failed, as with a broken repo config: with no list, no branch is safe to move."""


def protected(keel, directory):
    out = subprocess.run([keel, "protected", directory], capture_output=True, text=True)
    if out.returncode != 0:
        raise Unprotectable(out.stderr.strip().removeprefix("keel: ") or f"`keel protected` exited {out.returncode}")
    return set(out.stdout.split())


def deny(reason):
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        },
        sys.stdout,
    )


# Grants. In a tree with an active contracted run, the run's contract says
# what may leave the machine: `commit`, `push`, `draft-pr` or `pr`, `queue`
# and `merge`, each in one narrow form, and a push or PR only once a passing
# verifier is recorded against the tree being sent. `pr` also allows a PR that
# is not a draft, `queue` allows `keel queue`, and `merge` allows `keel merge`,
# which checks the PR is verified at its head; `gh pr merge` is refused in
# every run. A contract that no longer matches the
# hash recorded when the run started grants nothing, so an edit cannot widen it.
# Outside a run nothing here applies.
#
# Inside a run the guard parses strictly and refuses what it cannot place: a
# git call aimed elsewhere by GIT_DIR or --git-dir, a gh alias or extension,
# and a commit, push or PR chained with other commands in one Bash call, since
# the verdicts and the branch are read before any of it runs.
RUN_VERB_TEXT = re.compile(
    r"(?<![\w-])(git(?![\w-]).*?(?<![\w-])(commit|commit-tree|update-ref|push|send-pack|http-push|branch|tag)(?![\w-])"
    r"|gh(?![\w-])"
    r"|keel\s+(merge|queue|review\s+post)(?![\w-]))"
)
ALWAYS_REFUSED_PR = {"merge", "ready", "close", "reopen"}
# gh's own commands. Anything else is an alias or extension that could run
# any of them under another name.
GH_COMMANDS = {
    "pr", "issue", "repo", "run", "workflow", "api", "search", "label", "release", "auth",
    "status", "browse", "gist", "cache", "secret", "variable", "ruleset", "project", "codespace",
    "org", "ssh-key", "gpg-key", "config", "completion", "help", "version", "attestation",
}
GH_VALUED = {"-R", "--repo", "--hostname"}
# Git verbs that only ever send commits elsewhere.
NEVER_IN_RUN = {"send-pack", "http-push"}
# A commit, push or PR whose checks read the tree before the call runs, so it
# must be the only command in its Bash call.
ALONE = {"commit", "commit-tree", "update-ref", "push"}
BRANCH_MOVES = {"-f", "--force", "-m", "-M", "--move", "-c", "-C", "--copy", "-d", "-D", "--delete"}


def state_dir():
    base = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(base, "keel", "runs")


def toplevel(directory):
    out = subprocess.run(["git", "-C", directory, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    return out.stdout.strip() or None


def contract_run(directory):
    """The active contracted run holding the tree at directory, else None."""
    if directory is None:
        return None
    top = toplevel(directory)
    if not top:
        return None
    folder = os.path.join(state_dir(), re.sub(r"[/.]", "-", top))
    try:
        with open(os.path.join(folder, "status.json")) as f:
            status = json.load(f)
    except (OSError, ValueError):
        return None
    if status.get("state") != "active" or not status.get("contract_hash"):
        return None
    grants = set()
    try:
        with open(os.path.join(folder, "contract.md"), "rb") as f:
            contract = f.read()
    except OSError:
        contract = None
    changed = contract is None or hashlib.sha256(contract).hexdigest() != status["contract_hash"]
    if not changed:
        for line in contract.decode(errors="replace").splitlines():
            if not line.strip():
                break
            if line.startswith("grants:"):
                grants = {g.strip() for g in line[len("grants:"):].replace(",", " ").split()}
    return {"tree": top, "folder": folder, "status": status, "grants": grants, "changed": changed}


def ungranted(run, grant):
    """Why the run may not do what needs grant: its contract changed since the
    run started, so nothing is granted, or the contract never granted it."""
    if run["changed"]:
        return "the run's contract changed after it started, so none of its grants hold: put it back as approved, or stop the run"
    return f"the contract does not grant {grant}"


def head_tree(directory):
    out = subprocess.run(["git", "-C", directory, "rev-parse", "HEAD^{tree}"], capture_output=True, text=True)
    return out.stdout.strip()


def current_branch(directory):
    out = subprocess.run(["git", "-C", directory, "symbolic-ref", "--quiet", "--short", "HEAD"], capture_output=True, text=True)
    return out.stdout.strip()


def missing_verdicts(run, directory):
    """Why a push or PR from this tree lacks its verifier's pass, or None."""
    tree = head_tree(directory)
    v = run["status"].get("verifier") or {}
    if v.get("verdict") != "pass":
        return "a passing verifier (/keel:verify)"
    if v.get("tree") != tree:
        return f"a passing verifier on this code: the last one passed tree {v.get('tree', '?')[:12]}, HEAD is now {tree[:12]} (/keel:verify again)"
    return None


def run_refusal(keel, run, command, why):
    """Logs the refusal to the run's decisions.tsv, flagged, and returns it."""
    subprocess.run(
        [keel, "run", "decide", f"refused `{command}`", "--why", why, "--evidence", "git-guard", "--result", "refused", "--attention"],
        cwd=run["tree"],
        capture_output=True,
    )
    return f"git-guard refuses `{command}` in this run: {why}"


def strip_env(argv):
    """(argv without leading VAR=value words, whether one aims git elsewhere)."""
    words, aimed = argv, False
    while words and ASSIGNMENT.match(words[0]):
        aimed |= words[0].startswith(("GIT_DIR=", "GIT_WORK_TREE=", "GIT_COMMON_DIR=", "GIT_INDEX_FILE="))
        words = words[1:]
    return words, aimed


def git_target(directory, words):
    """(directory, words after git's options, aimed) for a git argv. Each -C
    applies in turn, as git applies them; directory is None when it cannot be
    placed, and aimed is True when an option points git at another repository."""
    i, aimed = 1, False
    while i < len(words) and words[i].startswith("-"):
        opt = words[i]
        if opt == "-C" and i + 1 < len(words):
            directory = resolve(directory, words[i + 1])
            i += 2
        elif opt == "-c" and i + 1 < len(words):
            i += 2
        elif opt.startswith(("--git-dir", "--work-tree", "--namespace")):
            aimed = True
            i += 1 if "=" in opt else 2
        else:
            i += 1
    return directory, words[i:], aimed


def gh_pr(words):
    """(subcommand, its args) for `gh pr ...`, skipping flags before it."""
    rest = words[2:]
    i = 0
    while i < len(rest) and rest[i].startswith("-"):
        i += 2 if rest[i] in GH_VALUED else 1
    return (rest[i] if i < len(rest) else ""), rest[i + 1:]


def flag_value(args, *names):
    """The value of the first of names in args, in any of its spellings."""
    for i, a in enumerate(args):
        for n in names:
            if a == n and i + 1 < len(args):
                return a, args[i + 1]
            if n.startswith("--") and a.startswith(n + "="):
                return a, a.split("=", 1)[1]
            if not n.startswith("--") and a.startswith(n) and len(a) > len(n):
                return a, a[len(n):]
    return None


def check_gh(keel, run, directory, words, text):
    if len(words) < 2 or words[1] not in GH_COMMANDS:
        return run_refusal(keel, run, text, "a gh alias or extension could run anything; use gh's own commands")
    if words[1] != "pr":
        return None
    sub, args = gh_pr(words)
    if sub in ALWAYS_REFUSED_PR:
        why = "a run merges only through `keel merge`, under the `merge` grant" if sub == "merge" else "landing a PR is the user's"
        return run_refusal(keel, run, text, f"`gh pr {sub}` is never done inside a run, whatever the grants; {why}")
    if sub == "review" and any(a in ("--approve", "-a") for a in args):
        return run_refusal(keel, run, text, "a run never approves a PR")
    if sub == "edit" and flag_value(args, "--base", "-B"):
        return run_refusal(keel, run, text, "a run never retargets a PR")
    if sub != "create":
        return None
    if "pr" not in run["grants"] and "draft-pr" not in run["grants"]:
        return run_refusal(keel, run, text, ungranted(run, "`draft-pr` or `pr`"))
    if "pr" not in run["grants"] and "--draft" not in args and "-d" not in args:
        return run_refusal(keel, run, text, "a run without the `pr` grant opens only draft PRs: add --draft")
    if flag_value(args, "--head", "-H") or flag_value(args, "--repo", "-R") or any(w in GH_VALUED for w in words[2:3]):
        return run_refusal(keel, run, text, "a run's PR is from its own branch, in its own repository: drop --head and --repo")
    base = flag_value(args, "--base", "-B")
    out = subprocess.run([keel, "base", directory], capture_output=True, text=True)
    if out.returncode != 0:
        why = out.stderr.strip().removeprefix("keel: ") or f"`keel base` exited {out.returncode}"
        return run_refusal(keel, run, text, f"keel cannot tell the base here: {why}")
    # `keel base` is the default branch wherever origin names one, so it
    # prints nothing only in a clone with no origin/HEAD.
    want = out.stdout.strip() or "main"
    if not base or base[1] != want:
        return run_refusal(keel, run, text, f"a run's PR goes into the base: pass --base {want}")
    missing = missing_verdicts(run, directory)
    return run_refusal(keel, run, text, f"it needs {missing}") if missing else None


def check_git(keel, run, directory, verb, args, text, protected_branches):
    grants, branch = run["grants"], run["status"].get("branch", "")
    if verb in NEVER_IN_RUN:
        return run_refusal(keel, run, text, f"a run sends commits only with `git push -u origin HEAD:{branch}`")
    if verb in ("commit", "commit-tree", "update-ref") and "commit" not in grants:
        return run_refusal(keel, run, text, ungranted(run, "`commit`"))
    if verb == "commit":
        if any(a.startswith("--amend") for a in args):
            return run_refusal(keel, run, text, "a run never amends a commit")
        if current_branch(directory) != branch:
            return run_refusal(keel, run, text, f"a run commits only on its branch, {branch}")
        return None
    if verb == "update-ref":
        positional, it = [], iter(args)
        for a in it:
            if a in ("-d", "--stdin", "--no-deref", "-z"):
                return run_refusal(keel, run, text, f"a run moves only its own branch, refs/heads/{branch}, one ref at a time")
            if a == "-m":
                next(it, None)
            elif a == "--":
                positional += list(it)
            elif not a.startswith("-"):
                positional.append(a)
        if not positional or positional[0] != f"refs/heads/{branch}":
            return run_refusal(keel, run, text, f"a run moves only its own branch, refs/heads/{branch}")
        return None
    if verb == "branch" and any(a in BRANCH_MOVES or (a.startswith("-") and not a.startswith("--") and set(a[1:]) & set("fmMcCdD")) for a in args):
        return run_refusal(keel, run, text, "a run never moves, copies, renames or deletes a branch")
    if verb == "tag" and any(a in ("-d", "--delete", "-f", "--force") for a in args):
        return run_refusal(keel, run, text, "a run never moves or deletes a tag")
    if verb == "push":
        if any(a.startswith(("--force", "-f", "--delete", "-d", "--mirror", "--all", "--tags", "--prune", "+", ":")) for a in args):
            return run_refusal(keel, run, text, "a run never force-pushes, deletes or pushes more than its branch")
        if "push" not in grants:
            return run_refusal(keel, run, text, ungranted(run, "`push`"))
        if args not in (["-u", "origin", f"HEAD:{branch}"], ["-u", "origin", f"HEAD:refs/heads/{branch}"]):
            return run_refusal(keel, run, text, f"a run pushes only its own branch, as `git push -u origin HEAD:{branch}`")
        if branch in protected_branches(directory):
            return run_refusal(keel, run, text, f"{branch} is protected")
        missing = missing_verdicts(run, directory)
        return run_refusal(keel, run, text, f"it needs {missing}") if missing else None
    return None


def check_run(keel, cwd, commands, protected_branches):
    """Returns a refusal when any command in the Bash call breaks a run's
    grants, else None. commands is the call's (directory, argv) list."""
    run_here = contract_run(cwd)
    alone_needed = None
    for directory, argv in commands:
        text = " ".join(argv)
        words, env_aimed = strip_env(argv)
        if not words:
            continue
        if words[0] == "git":
            target, rest, opt_aimed = git_target(directory, words)
            run = contract_run(target) or run_here
            if run is None or not rest:
                continue
            if env_aimed or opt_aimed or target is None:
                if RUN_VERB_TEXT.search(text):
                    return run_refusal(keel, run, text, "git-guard cannot place a git call aimed by GIT_DIR, --git-dir or a cd it cannot follow; run it from the tree")
                continue
            if contract_run(target) is None:
                continue
            verb = rest[0]
            if verb in ALONE:
                alone_needed = alone_needed or (run, text, verb)
            refusal = check_git(keel, run, target, verb, rest[1:], text, protected_branches)
            if refusal:
                return refusal
        elif words[0] == "gh":
            run = contract_run(directory) or run_here
            if run is None:
                continue
            if words[1:3] == ["pr", "create"] or (len(words) > 1 and words[1] == "pr" and gh_pr(words)[0] == "create"):
                alone_needed = alone_needed or (run, text, "gh pr create")
            refusal = check_gh(keel, run, directory or run["tree"], words, text)
            if refusal:
                return refusal
        elif os.path.basename(words[0]) == "keel" and words[1:2] == ["merge"]:
            run = contract_run(directory) or run_here
            if run is not None and "merge" not in run["grants"]:
                return run_refusal(keel, run, text, ungranted(run, "`merge`"))
        elif os.path.basename(words[0]) == "keel" and words[1:2] == ["queue"]:
            run = contract_run(directory) or run_here
            if run is not None and "queue" not in run["grants"]:
                return run_refusal(keel, run, text, ungranted(run, "`queue`"))
        elif os.path.basename(words[0]) == "keel" and words[1:3] == ["review", "post"]:
            run = contract_run(directory) or run_here
            if run is not None:
                return run_refusal(keel, run, text, "`keel review post` is never done inside a run, whatever the grants; a review goes up only on the user's own \"post it\"")
        elif run_here and RUN_VERB_TEXT.search(text):
            return run_refusal(keel, run_here, text, "git-guard cannot see inside this wrapper; run the git or gh step as a plain command")
    if alone_needed and len([c for c in commands if strip_env(c[1])[0]]) > 1:
        run, text, verb = alone_needed
        return run_refusal(keel, run, text, f"in a run, `{verb}` is checked against the tree as it is now, so run it as a Bash call of its own, not chained with other commands")
    return None


# The merge queue. A repo config's merge.queue, such as `gh pr comment {pr}
# --body '@mergifyio queue'`, enters a PR into a queue that lands it on the
# base, and `keel queue` posts it only once the PR is verified at its head. So
# everywhere, run or not, a gh call whose body mentions the queue's bot is
# refused, and `keel queue` is the only way in: keel marks its own call with
# keel_origin, which Claude Code's hook input never carries. The bot is the
# first @word of merge.queue, and `mentions` says which words count as it.
# A body the guard cannot read before the call runs is refused too.
MENTION = re.compile(r"@([A-Za-z0-9-]+)")
# Shell text that expands only when the call runs: $(...), `...`, $VAR, ${VAR},
# and a bare $ that shlex split from an unquoted substitution.
EXPANDS = re.compile(r"`|\$([A-Za-z_{(]|$)")
BODY_FLAGS = ("--body", "-b")
BODY_FILE_FLAGS = ("--body-file", "-F")
GH_WORD = re.compile(r"(?<![\w-])gh(?![\w-])")


class Unreadable(Exception):
    """A queue-shaped gh call whose body the guard cannot read before it runs."""


def queue_handle(keel, directory):
    """The lowercased bot handle of merge.queue at directory, or None when it names none."""
    out = subprocess.run([keel, "config", "merge.queue", directory], capture_output=True, text=True)
    if out.returncode != 0:
        why = out.stderr.strip().removeprefix("keel: ") or f"`keel config` exited {out.returncode}"
        raise Unreadable(f"git-guard cannot read the repo config's merge.queue here: {why}")
    m = MENTION.search(out.stdout)
    return m.group(1).lower() if m else None


def mentions(text, handle):
    """Whether text @-mentions handle: the same word in any case, or either a
    prefix of the other when the shorter has at least 6 characters, so @mergify
    and @mergifyio catch each other while @me and @merge do not."""
    for word in (m.lower() for m in MENTION.findall(text)):
        short, long = sorted((word, handle), key=len)
        if word == handle or (len(short) >= 6 and long.startswith(short)):
            return True
    return False


def flag_values(args, names):
    """Every value given to any of names in args, in each spelling flag_value
    reads. A flag with no word after it, or only shell punctuation, yields None,
    since its value is not on the line."""
    values = []
    for i, a in enumerate(args):
        for n in names:
            if a == n:
                nxt = args[i + 1] if i + 1 < len(args) else None
                values.append(None if nxt is None or all(c in "();<>|&\n" for c in nxt) else nxt)
            elif n.startswith("--") and a.startswith(n + "="):
                values.append(a.split("=", 1)[1])
            elif not n.startswith("--") and not a.startswith("--") and a.startswith(n) and len(a) > len(n):
                values.append(a[len(n):])
    return values


def unwrap_gh(words):
    """words with any `command`, `exec` or `env` in front taken off, and gh
    named by a path read as gh, so `env gh` and `/usr/bin/gh` read as `gh`;
    anything else comes back as it was."""
    w = words
    while w:
        if w[0] in ("command", "exec"):
            w = w[1:]
            while w and w[0].startswith("-"):
                w = w[2:] if w[0] == "-a" else w[1:]
        elif w[0] == "env":
            w = w[1:]
            while w and (w[0].startswith("-") or ASSIGNMENT.match(w[0])):
                w = w[2:] if w[0] in ("-u", "--unset", "-C", "--chdir") else w[1:]
        else:
            break
    if w and w[0] != "gh" and os.path.basename(w[0]) == "gh":
        w = ["gh"] + w[1:]
    return w if w and w[0] == "gh" else words


def gh_core(words):
    """A gh argv without gh's own flags before its command, such as `-R o/r`,
    so `gh -R o/r pr comment` reads as `gh pr comment`."""
    i = 1
    while i < len(words) and words[i].startswith("-"):
        i += 2 if words[i] in GH_VALUED else 1
    return words[:1] + words[i:]


def alias_names(directory, words, chained, handle):
    """Whether `gh alias set` or `gh alias import` defines an alias from text
    naming the handle; raises Unreadable when that text is not on the line or
    in a file git-guard can read before the call runs."""
    sub = words[2] if len(words) > 2 else ""
    args = [w for w in words[3:] if not w.startswith("-") or w == "-"]
    if sub == "set":
        if len(args) < 2 or args[1] == "-":
            raise Unreadable("it reads the alias from stdin, which git-guard cannot see; set it on the line")
        return False
    if sub == "import":
        text = read_body_file(directory, args[0] if args else None)
        if chained:
            raise Unreadable("git-guard reads the alias file before the call runs, so run it as a Bash call of its own")
        return mentions(text, handle)
    return False


def posts_comment(words):
    """Whether a gh argv is one of the calls that can post a comment on a PR."""
    if len(words) > 1 and words[1] == "api":
        return True
    return len(words) > 1 and (words[1], gh_pr(words)[0]) in (("pr", "comment"), ("pr", "review"), ("issue", "comment"))


def read_body_file(directory, path):
    if path is None or path == "-":
        raise Unreadable("it reads its body from stdin, which git-guard cannot see; write the body to a file first")
    full = resolve(directory, path)
    if full is None:
        raise Unreadable(f"git-guard cannot tell which file `{path}` names")
    if not os.path.isfile(full):
        raise Unreadable(f"its body file {path} does not exist yet or is not a plain file, so git-guard cannot read it; write it first")
    with open(full, errors="replace") as f:
        return f.read()


def gh_bodies(directory, words):
    """(every body the gh call posts, whether one came from a file); raises Unreadable."""
    if words[1] == "api":
        args = words[2:]
        texts = [v.split("=", 1)[1] if v and "=" in v else v for v in flag_values(args, ("-f", "--raw-field", "-F", "--field"))]
        # gh api reads a -F value that starts with @ from that file, or stdin for @-.
        files = flag_values(args, ("--input",))
        files += [v.split("=", 1)[1][1:] for v in flag_values(args, ("-F", "--field")) if v and "=@" in v]
    else:
        args = gh_pr(words)[1]
        texts, files = flag_values(args, BODY_FLAGS), flag_values(args, BODY_FILE_FLAGS)
    for t in texts:
        if t is None:
            raise Unreadable("its body is not on the line")
        if EXPANDS.search(t):
            raise Unreadable("its body holds shell text that expands only when it runs, such as $(...), a backtick or $VAR")
    return texts + [read_body_file(directory, p) for p in files], bool(files)


def queue_refusal(keel, cwd, commands):
    """(command, why) for a call that posts to the merge queue's bot past `keel queue`, else None."""
    handles = {}

    def handle(directory):
        d = directory or cwd
        if d not in handles:
            handles[d] = queue_handle(keel, d)
        return handles[d]

    others = [w for _, a in commands if (w := strip_env(a)[0]) and w[0] not in ("cd", "pushd")]
    for directory, argv in commands:
        words = unwrap_gh(strip_env(argv)[0])
        if not words:
            continue
        text = " ".join(words)
        try:
            if words[0] != "gh":
                # A wrapper such as `bash -c` or `xargs` running gh with the bot named.
                if GH_WORD.search(text) and (h := handle(directory)) and mentions(text, h):
                    return text, f"git-guard cannot see inside this wrapper, and it names @{h}, the merge queue's bot; queue a PR with `keel queue`"
                continue
            words = gh_core(words)
            # An alias runs later under a name git-guard cannot tie to it, so
            # its definition is read now, from the line or the file it imports.
            if len(words) > 1 and words[1] == "alias":
                if not (h := handle(directory)):
                    continue
                if alias_names(directory, words, len(others) > 1, h) or mentions(text, h):
                    return text, f"an alias naming @{h}, the merge queue's bot, would post to it past git-guard; queue a PR with `keel queue`"
                continue
            if not posts_comment(words) or not (h := handle(directory)):
                continue
            bodies, from_file = gh_bodies(directory, words)
            if from_file and len(others) > 1:
                raise Unreadable("git-guard reads its body file before the call runs, so run it as a Bash call of its own")
        except Unreadable as e:
            return text, f"{e}; a PR enters the merge queue only through `keel queue`"
        if any(mentions(b, h) for b in bodies):
            return text, f"it posts to @{h}, the merge queue's bot; queue a PR with `keel queue`, which checks it is verified at its head"
    return None


def deny_queue(keel, cwd, text, why):
    """Denies a merge queue refusal, logging it for attention in a run."""
    run = contract_run(cwd)
    deny(run_refusal(keel, run, text, why) if run else f"git-guard refuses `{text}`: {why}")


def main():
    keel = sys.argv[1]
    event = json.load(sys.stdin)
    command = event.get("tool_input", {}).get("command", "")
    cwd = event.get("cwd") or os.getcwd()
    queue_rule = event.get("keel_origin") != "queue"
    try:
        calls = [c for d, argv in simple_commands(command, cwd) if (c := git_call(d, argv))]
    except ValueError:
        # Unbalanced quotes, as in a heredoc with an apostrophe: shlex cannot
        # split it, so any line that runs a guarded verb is unplaceable, and
        # in a run so is any line that commits, pushes or opens a PR.
        if any(VERB_TEXT.search(line) for line in command.splitlines()):
            deny("git-guard could not parse this command to tell which branch it moves. Run the git step on its own, with no heredoc in the same command.")
        elif (run := contract_run(cwd)) and any(RUN_VERB_TEXT.search(line) for line in command.splitlines()):
            deny(run_refusal(keel, run, command.splitlines()[0], "git-guard could not parse this command; run the git or gh step on its own"))
        elif queue_rule and any(GH_WORD.search(line) and re.search(r"(?<![\w-])(comment|review|api)(?![\w-])", line) for line in command.splitlines()):
            try:
                why = "git-guard could not parse this command to read what it posts; run the gh step on its own, and queue a PR only with `keel queue`" if queue_handle(keel, cwd) else None
            except Unreadable as e:
                why = str(e)
            if why:
                deny_queue(keel, cwd, command.splitlines()[0], why)
        return
    except Unplaceable as e:
        deny(f"git-guard cannot tell which branch `{e}` would move. Run it as a plain `git` command, from the tree or with `git -C <dir>`, not inside a wrapper, substitution or a cd it cannot follow.")
        return
    try:
        for directory, verb, args in calls:
            try:
                branch = target_branch(directory, verb, args)
            except Unplaceable as e:
                deny(f"git-guard refuses `{e}`: it can move branches other than the one being rebased, protected ones included.")
                return
            if branch and branch in protected(keel, directory):
                deny(f"`git {verb}` would move {branch}, a protected branch. Merge, rebase, cherry-pick and revert only on a feature branch.")
                return
        commands = list(simple_commands(command, cwd))
        if queue_rule and (found := queue_refusal(keel, cwd, commands)):
            deny_queue(keel, cwd, *found)
            return
        refusal = check_run(keel, cwd, commands, lambda d: protected(keel, d))
    except Unprotectable as e:
        deny(f"git-guard cannot tell which branches are protected here, so it refuses this command: {e}")
        return
    if refusal:
        deny(refusal)


if __name__ == "__main__":
    main()
