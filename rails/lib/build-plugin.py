"""Builds plugin/, keel as a Claude Code plugin, from keel's own files.

    python3 -I rails/lib/build-plugin.py            write plugin/
    python3 -I rails/lib/build-plugin.py --check    fail when plugin/ is stale

plugin/ is generated and committed, since a marketplace installs what the
repository holds. A plugin's skills and agents are named keel:<name>, so
/keel-ship becomes /keel:ship and the keel-verifier agent becomes
keel:verifier. /keel and /keel-pickup become one skill, /keel:mode, which the
user types: the plugin injects no router. /keel-merge becomes /keel:ship merge.
Its files sit in Claude Code's plugin cache rather than
under ~/.keel, so their paths start at ${CLAUDE_PLUGIN_ROOT}. Claude Code fills
that in for a skill it loads; `keel hook context` tells the session its value
for the files Claude reads itself.

Left out, since they need this checkout or install.sh: /keel-reflect, evals
and stats. Its rules are
rules/plugin.md, not rules/keel.md, which holds one user's git and Linear habits.
"""

import json
import re
import shutil
import sys
import tempfile
from pathlib import Path
from typing import TypeAlias

Json: TypeAlias = str | int | bool | list["Json"] | dict[str, "Json"]

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "plugin"
PLUGIN_ROOT = "${CLAUDE_PLUGIN_ROOT}"

SKILL_DIRS = ("method/skills", "trust/skills")
# Skills the plugin folds into another, and what is typed for each.
FOLDED = {"keel": "mode", "keel-pickup": "mode", "keel-merge": "ship merge"}
MODE = f"{PLUGIN_ROOT}/skills/mode/SKILL.md"
AGENTS = {"keel-agent": "agent", "keel-verifier": "verifier"}
LIBS = ("config.py", "git-guard.py", "sockrelay.mjs")

# What an installed keel's files say of one setup, and what the plugin says in
# its place. Each must be found, once, so a reworded line fails the build.
PATCHES: dict[str, tuple[tuple[str, str], ...]] = {
    "method/router.md": (
        ("# keel router\n\nEvery task in this session goes through a playbook,",
         "# keel mode\n\nThe text after `/keel` is a task, matched afresh even if the session already routed an earlier one; with none, it is the task the conversation is on.\nIt goes through a playbook,"),
        ("When the user gives you a task:", "For that task, and each new one the user gives you after it:"),
    ),
    "method/skills/keel-pickup/SKILL.md": (
        ("# Pick up an issue\n\nRun the", "## An issue or a project\n\nAn issue's ID, such as `ABC-123`, or a GitHub issue's number or URL, such as `#12`, is matched already: run the"),
        (", for the ID given, as the router describes: restate the goal, name the playbook, and open the todo list with its steps word for word.",
         ", for it, by the steps above."),
        ("shows a description filed", "or `gh issue view <n>` shows a description filed"),
        ("with its `## Symptom` heading,", "with its `## Symptom` heading, or the issue is labelled a bug,"),
        ("An argument that is not exactly an issue ID, the whole of it matching `[A-Za-z]+-[0-9]+`, is a Linear project's name or code, such as `P-ANB-12`: run",
         "For a project's name or code, such as `P-ANB-12`, or a GitHub milestone, run"),
    ),
    "method/playbooks/project.md": (
        ("as its own run with `/keel-pickup <ID>`", "as its own run of the issue playbook, or bug-fix for a bug"),
    ),
    "method/skills/keel-review/SKILL.md": (
        ("then `treehouse return <path>`, gives it back, and `keel sweep --apply` returns it once it holds nothing new.",
         "then `git worktree remove <path>`, removes it, or `treehouse return <path>` when treehouse leased it."),
    ),
    "method/skills/keel-ship/SKILL.md": (
        (", with no co-author or agent attribution line", ""),
        ("description: Commit, verify, push and open a pull request for the current branch. Use when the user invokes /keel-ship or asks to commit, push or open a PR,",
         "description: Commit, verify, push and open a pull request for the current branch, or merge one with the method the user names. Use when the user invokes /keel-ship or asks to commit, push, open a PR or merge one,"),
        ('"[commit | push | pr] [skip-verify]"', '"[commit | push | pr] [skip-verify] | merge <squash|commit> [PR number]"'),
        ("| check, commit, verify, push, open the PR |\n",
         f"| check, commit, verify, push, open the PR |\n| `/keel-ship merge` | merge the PR: follow `{PLUGIN_ROOT}/skills/ship/merge.md` alone, none of the steps below |\n"),
        ("Never merge, approve or retarget a PR,", "Opening a PR is no ask to merge it: never merge, approve or retarget it here,"),
    ),
    "method/skills/keel-babysit/SKILL.md": (
        ("as the router describes", f"by the steps of `{MODE}`, read first if this session has not"),
        (", such as endoox/app's `Quick gate` and `Code / docs / Linear linkage`", ""),
        ("In endoox/app the review bot is CodeRabbit and the queue Mergify; they are this skill's examples, not facts it relies on.\n", ""),
        (", such as endoox/app's `Migration safety scan` asking for `migration:destructive-approved`,", ""),
    ),
    "method/playbooks/README.md": (("a treetop handoff request", "a handoff request"),),
    "method/playbooks/pause.md": (("a treetop handoff request", "a handoff request"),),
}

MANIFEST: dict[str, Json] = {
    "name": "keel",
    "description": "Playbooks for the task at hand, a guard on your protected branches, "
    "and a verifier that runs the change before it ships.",
    "author": {"name": "anthonyb8"},
    "homepage": "https://github.com/anthonyb8/keel",
    "repository": "https://github.com/anthonyb8/keel",
    "license": "MIT",
}

# /keel:mode, the plugin's router: keel's own, then what /keel-pickup does with an issue.
MODE_HEAD = """---
name: mode
description: Work a task through one of keel's playbooks - restate the goal, match a playbook, and follow its steps in the open - or pick up an issue or a project to build.
argument-hint: "<task> | ABC-123 | #12 | \\"Project name\\""
disable-model-invocation: true
---

"""

README = """# keel

Generated by `rails/lib/build-plugin.py` from the rest of this repository; edit the sources, never this folder.

```
/plugin marketplace add anthonyb8/keel
/plugin install keel@keel
```

`/keel:mode <task>`, or an issue such as `/keel:mode #12`, picks a playbook and follows it; without it a session has only keel's rules, git-guard and the skills you call.

- `skills/`: `/keel:mode`, and the skills its playbooks use.
- `playbooks/`: the steps for each kind of task.
- `agents/`: `keel:agent`, which carries out a delegated step, and `keel:verifier`, which runs a change before it ships.
- `hooks/`: what holds a session to them, run by the `keel` command in `bin/` and `lib/`.
- `rules/` and `templates/`: what every session is told, and the shapes of issues, contracts and `~/.keel/you`.

Needs `git`, `jq`, `gh` and Python 3.11 or newer.
`keel init`, run by Claude or from the Bash tool, makes `~/.keel/you`, which holds your voice, opinions and repo configs.
Issues come from Linear when a repo config names a team, else from GitHub or your own description.
Worktrees come from treehouse's pool when it is installed, else from plain `git worktree`.

An installed keel, from `install.sh`, takes precedence: while its hooks are in your settings, the plugin's do nothing.
"""


def skill_sources() -> dict[str, Path]:
    return {p.parent.name: p.parent for d in SKILL_DIRS for p in sorted((ROOT / d).glob("*/SKILL.md"))}


SKILLS = skill_sources()


def short(skill: str) -> str:
    """What follows /keel: for a skill, such as `verify`, or `ship merge`."""
    return FOLDED.get(skill, skill.removeprefix("keel-"))


NAMES = "|".join(sorted((re.escape(s.removeprefix("keel-")) for s in SKILLS if s != "keel"), key=len, reverse=True))
SKILL_PATH = re.compile(rf"(?:~/\.keel/claude|method|trust)/skills/keel-({NAMES}|<name>)(?![\w-])")
COMMAND = re.compile(rf"(?<![\w.~}}])/keel-({NAMES})(?![\w-])")


def commands(text: str) -> str:
    return COMMAND.sub(lambda m: f"/keel:{short('keel-' + m[1])}", text)


def prose(text: str) -> str:
    """A Markdown file's text, with its commands, agents and paths as the plugin has them."""
    for old, new in (("a Linear issue", "an issue"), ("a Linear Project", "a project"), ("a Linear project", "a project"),
                     ("A Linear issue", "An issue"), ("linked Linear issue", "linked issue"), ("open Linear issues", "open issues")):
        text = text.replace(old, new)
    text = SKILL_PATH.sub(rf"{PLUGIN_ROOT}/skills/\1", text)
    text = commands(text)
    text = re.sub(r"(?<![\w.~}/])/keel(?![\w:/-])", f"/keel:{short('keel')}", text)
    for old, new in AGENTS.items():
        text = re.sub(rf"(?<![\w/-]){old}(?![\w-])", f"keel:{new}", text)
    for old, new in (
        # A playbook names a skill as /keel:<name>, whose folder is <name>.
        ("~/.keel/claude/skills/", f"{PLUGIN_ROOT}/skills/"),
        ("~/.keel/claude/projects/", "~/.claude/projects/"),
        ("~/.keel/claude/VOICE.md", "~/.keel/you/VOICE.md"),
        ("~/.keel/claude/OPINIONS.md", "~/.keel/you/OPINIONS.md"),
        ("~/.keel/method/playbooks/", f"{PLUGIN_ROOT}/playbooks/"),
        ("~/.keel/trust/contract.md", f"{PLUGIN_ROOT}/templates/contract.md"),
    ):
        text = text.replace(old, new)
    return text


def named(text: str, name: str) -> str:
    """Sets a skill's or agent's frontmatter name."""
    text, n = re.subn(r"(?m)\Aname: .*$|(?<=\A---\n)name: .*$", f"name: {name}", text)
    if n != 1:
        sys.exit(f"build-plugin: no name in the frontmatter for {name}")
    return text


def neutral(path: Path) -> str:
    """A keel file's text, with what it says of one setup taken out."""
    text = path.read_text()
    for old, new in PATCHES.get(str(path.relative_to(ROOT)), ()):
        if text.count(old) != 1:
            sys.exit(f"build-plugin: {path.relative_to(ROOT)} no longer holds, once: {old.strip()}")
        text = text.replace(old, new)
    return text


def body(path: Path) -> str:
    """A skill's text without its frontmatter."""
    return prose(neutral(path)).split("---\n", 2)[2].lstrip()


def hooks() -> dict[str, Json]:
    """keel's hooks from rails/settings.json, run from the plugin, and one more that injects its rules."""
    text = (ROOT / "rails/settings.json").read_text()
    wired: dict[str, Json] = json.loads(text.replace("$HOME/.local/bin/keel", f"{PLUGIN_ROOT}/bin/keel"))["hooks"]
    # Apart from a repository's rules, since one hook's context is cut at 10,000 characters.
    for event in ("SessionStart", "SubagentStart"):
        groups = wired[event]
        assert isinstance(groups, list)
        groups.insert(0, {"hooks": [{"type": "command", "command": f'"{PLUGIN_ROOT}/bin/keel" hook rules'}]})
    return {"hooks": wired}


def write(path: Path, text: str, mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(mode)


def as_json(value: dict[str, Json]) -> str:
    return json.dumps(value, indent=2) + "\n"


def build(out: Path) -> None:
    for skill, source in SKILLS.items():
        if skill in FOLDED:
            continue
        for f in sorted(p for p in source.rglob("*") if p.is_file()):
            text = neutral(f)
            if f.suffix == ".md":
                text = prose(text)
            if f.name == "SKILL.md":
                text = named(text, short(skill))
            write(out / "skills" / short(skill) / f.relative_to(source), text)
    write(out / "skills/mode/SKILL.md",
          MODE_HEAD + prose(neutral(ROOT / "method/router.md")) + "\n" + body(SKILLS["keel-pickup"] / "SKILL.md"))
    write(out / "skills/ship/merge.md", body(SKILLS["keel-merge"] / "SKILL.md"))
    for old, new in AGENTS.items():
        write(out / f"agents/{new}.md", named(prose(neutral(ROOT / f"method/agents/{old}.md")), new))
    for f in (ROOT / "method/playbooks").glob("*.md"):
        write(out / "playbooks" / f.name, prose(neutral(f)))
    for f in [ROOT / "trust/contract.md", *(ROOT / "templates").glob("*.md")]:
        write(out / "templates" / f.name, prose(neutral(f)))
    for f in (ROOT / "templates/you").rglob("*"):
        if f.is_file():
            write(out / f.relative_to(ROOT), commands(f.read_text()))
    write(out / "rules/keel.md", prose((ROOT / "rules/plugin.md").read_text()))
    write(out / "bin/keel", commands((ROOT / "rails/bin/keel").read_text()), 0o755)
    for lib in LIBS:
        write(out / "lib" / lib, commands((ROOT / "rails/lib" / lib).read_text()))
    write(out / "hooks/hooks.json", as_json(hooks()))
    write(out / ".claude-plugin/plugin.json", as_json(MANIFEST))
    write(out / "README.md", README)
    write(out / "LICENSE", (ROOT / "LICENSE").read_text())


def contents(root: Path) -> dict[str, tuple[bytes, bool]]:
    return {str(p.relative_to(root)): (p.read_bytes(), bool(p.stat().st_mode & 0o100))
            for p in root.rglob("*") if p.is_file()}


def main() -> None:
    if sys.argv[1:] not in ([], ["--check"]):
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as tmp:
        fresh = Path(tmp) / "plugin"
        build(fresh)
        want, have = contents(fresh), contents(OUT)
        stale = sorted(k for k in want.keys() | have.keys() if want.get(k) != have.get(k))
        if not stale:
            return
        if sys.argv[1:]:
            sys.exit("plugin/ is stale; run python3 -I rails/lib/build-plugin.py\n" + "\n".join(stale))
        if OUT.exists():
            shutil.rmtree(OUT)
        shutil.copytree(fresh, OUT)
        print(f"built plugin/: {len(stale)} file(s) changed")


main()
