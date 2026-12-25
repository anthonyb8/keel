"""`keel config`: how keel works in a repository, from the user's repo config.

The config is `~/.keel/you/repos/*.toml`, one file per group of repositories.
The first file in name order whose `match` globs the repository's origin URL
is laid over keel's defaults, value by value. Every file is parsed and checked
for unknown keys and wrong types on every lookup, so a typo such as
`[branchs]` fails loudly instead of silently dropping protection, and a file
that does not parse fails every lookup, since its `match` cannot be read.
docs/config.md describes the fields.

    python3 -I config.py <repos dir> [key] [--json] [--sources] [dir]
    python3 -I config.py <repos dir> check [file]
"""

import fnmatch
import json
import os
import re
import subprocess
import sys
import tomllib
from typing import Callable, TypeAlias

# A parsed TOML value, as far as the schema allows one.
Value: TypeAlias = str | list[str] | dict[str, "Value"]
Config: TypeAlias = dict[str, Value]

DEFAULT = "default"
PLACEHOLDERS = {"base", "pr", "spec"}
# {name}, but not the ${name} of a shell variable.
PLACEHOLDER = re.compile(r"(?<!\$)\{([A-Za-z_][A-Za-z0-9_]*)\}")
NPM_SCRIPT = re.compile(r"\bnpm\s+(?:run(?:-script)?\s+(?:-\S+\s+)*([^\s;&|()]+)|(test|start)\b)")
BARE_KEY = re.compile(r"^[A-Za-z0-9_-]+$")


def is_string(v: object) -> bool:
    return isinstance(v, str)


def is_strings(v: object) -> bool:
    return isinstance(v, list) and all(isinstance(x, str) for x in v)


def is_merge(v: object) -> bool:
    return isinstance(v, dict) and all(m in ("squash", "commit") for m in v.values())


def is_skills(v: object) -> bool:
    return isinstance(v, dict) and all(is_strings(x) for x in v.values())


# What each kind of field holds, and how a wrong one is described.
KINDS: dict[str, tuple[Callable[[object], bool], str]] = {
    "string": (is_string, "a string"),
    "strings": (is_strings, "a list of strings"),
    "command": (is_string, "a command, one string"),
    "path": (is_string, "a path in the repository, one string"),
    "merge": (is_merge, 'a table of branch = "squash" or "commit"'),
    "skills": (is_skills, "a table of phase = a list of skill names"),
}

TOP = {"match": "strings", "rules": "string"}
SECTIONS: dict[str, dict[str, str]] = {
    "branches": {"base": "string", "protected": "strings", "merge": "merge"},
    "linear": {"team": "string", "key": "string"},
    "checks": {"fast": "command", "gate": "command", "select": "command"},
    "provision": {"run": "command"},
    "stack": {
        "run": "command",
        "url": "command",
        "ports": "command",
        "release": "command",
        "reset": "command",
        "reset_when": "string",
        "sign_in": "string",
    },
    "e2e": {"run": "command", "dir": "path", "name": "string", "login": "path"},
    "after": {"push": "command", "pr": "command"},
    "review": {"bot": "string", "limit": "command"},
    "merge": {"queue": "command", "queue_kind": "string", "admit": "strings"},
    # Every [repo] key but these two names a path in the repository.
    "repo": {"roles": "strings", "skills": "skills"},
}


class ConfigError(Exception):
    """A config file keel cannot use, or a key that does not exist."""


def kind_of(section: str, field: str) -> str | None:
    if section == "repo":
        return SECTIONS["repo"].get(field, "path")
    return SECTIONS.get(section, {}).get(field)


def problems(data: Config) -> list[str]:
    """Unknown keys and wrong types, each as `key: what is wrong`."""
    found = []
    if "match" not in data:
        found.append("match: missing; a file needs a list of origin URL globs, [] for none")
    for key, value in data.items():
        if key in TOP:
            test, want = KINDS[TOP[key]]
            if not test(value):
                found.append(f"{key}: should be {want}")
        elif key in SECTIONS:
            if not isinstance(value, dict):
                found.append(f"{key}: should be a table, [{key}]")
                continue
            for field, v in value.items():
                kind = kind_of(key, field)
                if kind is None:
                    found.append(f"{key}.{field}: unknown key")
                    continue
                test, want = KINDS[kind]
                if not test(v):
                    found.append(f"{key}.{field}: should be {want}")
        else:
            found.append(f"{key}: unknown key")
    return found


def load(path: str) -> Config:
    """The file as TOML, unchecked."""
    try:
        with open(path, "rb") as f:
            data = tomllib.load(f)
    except OSError as e:
        raise ConfigError(f"{path}: cannot read it: {e.strerror}")
    except tomllib.TOMLDecodeError as e:
        raise ConfigError(f"{path}: not valid TOML: {e}")
    return data


def parse(path: str) -> Config:
    """The file as TOML, failing on an unknown key or a wrong type."""
    data = load(path)
    found = problems(data)
    if found:
        raise ConfigError("\n".join(f"{path}: {p}" for p in found))
    return data


def git(directory: str, *args: str) -> str | None:
    try:
        r = subprocess.run(["git", "-C", directory, *args], capture_output=True, text=True)
    except OSError:
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def matched(repos: str, remote: str | None) -> tuple[str, Config] | None:
    """The first file in name order whose `match` globs the remote."""
    files = sorted(f for f in os.listdir(repos) if f.endswith(".toml")) if os.path.isdir(repos) else []
    configs = [(p, parse(p)) for p in (os.path.join(repos, f) for f in files) if os.path.isfile(p)]
    if not remote:
        return None
    for found in configs:
        if any(fnmatch.fnmatchcase(remote, pattern) for pattern in found[1]["match"]):
            return found
    return None


def package_scripts(tree: str) -> dict[str, str] | None:
    try:
        with open(os.path.join(tree, "package.json")) as f:
            scripts = json.load(f).get("scripts", {})
    except (OSError, ValueError, AttributeError):
        return None
    return scripts if isinstance(scripts, dict) else {}


def resolve(repos: str, directory: str) -> tuple[Config, dict[str, str]]:
    """The config for the repository at directory, and where each value came from."""
    remote = git(directory, "remote", "get-url", "origin")
    tree = git(directory, "rev-parse", "--show-toplevel") or directory
    head = git(directory, "symbolic-ref", "--quiet", "--short", "refs/remotes/origin/HEAD")
    default_branch = head.removeprefix("origin/") if head else None

    config: Config = {}
    sources: dict[str, str] = {}

    def put(section: str | None, field: str, value: Value, source: str) -> None:
        if section is None:
            config[field] = value
            sources[field] = source
        else:
            config.setdefault(section, {})[field] = value
            sources[f"{section}.{field}"] = source

    if default_branch:
        put("branches", "base", default_branch, DEFAULT)
    scripts = package_scripts(tree)
    if scripts and "test" in scripts:
        put("checks", "fast", "npm test", DEFAULT)
    if os.path.isfile(os.path.join(tree, "package-lock.json")):
        put("provision", "run", "npm ci", DEFAULT)

    found = matched(repos, remote)
    file_base = None
    if found:
        path, data = found
        file_base = data.get("branches", {}).get("base")
        for key, value in data.items():
            if key in TOP:
                put(None, key, value, path)
            else:
                for field, v in value.items():
                    put(key, field, v, path)

    # A group's base may be missing from one of its repositories, which then
    # keeps its own default branch rather than failing to lease.
    base = config.get("branches", {}).get("base")
    if file_base is not None and git(directory, "rev-parse", "--verify", "--quiet", f"refs/remotes/origin/{file_base}") is None:
        config["branches"].pop("base")
        sources.pop("branches.base")
        base = default_branch
        if default_branch:
            put("branches", "base", default_branch, f"{DEFAULT}, since origin has no {file_base}")

    # The base and the default branch are always protected. A clone with no
    # origin/HEAD cannot say which branch is the default, so main and master
    # both count rather than neither.
    always = [base] if base else []
    always += [default_branch] if default_branch else ["main", "master"]
    listed = config.get("branches", {}).get("protected", [])
    put("branches", "protected", sorted(set(always) | set(listed)), sources.get("branches.protected", DEFAULT))
    return config, sources


def lookup(config: Config, key: str) -> Value | None:
    """The value at a dotted key, None when it is unset, or ConfigError when no such key can exist."""
    parts = key.split(".")
    known = (
        (len(parts) == 1 and (parts[0] in TOP or parts[0] in SECTIONS))
        or (len(parts) == 2 and kind_of(parts[0], parts[1]) is not None)
        or (len(parts) == 3 and kind_of(parts[0], parts[1]) in ("merge", "skills"))
    )
    if not known or any(not p for p in parts):
        raise ConfigError(f"no such config key: {key}; docs/config.md lists them")
    value: Value | None = config
    for p in parts:
        value = value.get(p) if isinstance(value, dict) else None
    return value


def toml_key(parts: list[str]) -> str:
    return ".".join(p if BARE_KEY.match(p) else json.dumps(p) for p in parts)


def flatten(value: Value, prefix: list[str]) -> list[tuple[list[str], Value]]:
    if isinstance(value, dict):
        return [row for k, v in value.items() for row in flatten(v, prefix + [k])]
    return [(prefix, value)]


def source_of(sources: dict[str, str], parts: list[str]) -> str:
    return sources.get(".".join(parts[:2])) or sources.get(parts[0], DEFAULT)


def show(repos: str, args: list[str]) -> None:
    as_json = "--json" in args
    with_sources = "--sources" in args
    rest = [a for a in args if a not in ("--json", "--sources")]
    for a in rest:
        if a.startswith("-"):
            raise ConfigError(f"unknown option {a}; usage: keel config [key] [--json] [--sources] [dir]")
    if len(rest) > 2:
        raise ConfigError("usage: keel config [key] [--json] [--sources] [dir]")
    key, directory = None, "."
    if len(rest) == 2:
        key, directory = rest
    elif len(rest) == 1:
        # A word that could be a key is one; anything else names a directory.
        try:
            lookup({}, rest[0])
            key = rest[0]
        except ConfigError:
            if not os.path.isdir(rest[0]):
                raise
            directory = rest[0]
    if not os.path.isdir(directory):
        raise ConfigError(f"no such directory: {directory}")

    config, sources = resolve(repos, directory)
    prefix = key.split(".") if key else []
    value = lookup(config, key) if key else config
    rows = [] if value is None else flatten(value, prefix)

    if as_json:
        if with_sources:
            out = {"value": value, "sources": {".".join(p[:2]) if p[0] in SECTIONS else p[0]: source_of(sources, p) for p, _ in rows}}
            print(json.dumps(out, indent=2))
        else:
            print(json.dumps(value, indent=2))
        return
    if not with_sources and not isinstance(value, dict):
        if isinstance(value, list):
            for item in value:
                print(item)
        elif value is not None:
            print(value)
        return
    for parts, v in rows:
        line = f"{toml_key(parts)} = {json.dumps(v)}"
        print(f"{line}  # {source_of(sources, parts)}" if with_sources else line)


def tree_problems(path: str, data: Config, tree: str) -> list[str]:
    """What the tree lacks that the config names: paths, skills, package.json scripts and placeholders."""
    found = []
    rules = data.get("rules")
    if isinstance(rules, str) and not os.path.isfile(os.path.join(os.path.dirname(path), rules)):
        found.append(f"rules: {rules} is not beside the config file")
    scripts = package_scripts(tree)
    for section, fields in data.items():
        if section not in SECTIONS:
            continue
        for field, value in fields.items():
            key = f"{section}.{field}"
            kind = kind_of(section, field)
            if kind == "path" and not os.path.exists(os.path.join(tree, value)):
                found.append(f"{key}: {value} does not exist in {tree}")
            elif kind == "skills":
                for phase, names in value.items():
                    for name in names:
                        if not os.path.isdir(os.path.join(tree, ".claude", "skills", name)):
                            found.append(f"{key}.{phase}: no skill {name} in {tree}/.claude/skills")
            elif kind == "command":
                for name in PLACEHOLDER.findall(value):
                    if name not in PLACEHOLDERS:
                        found.append(f"{key}: unknown placeholder {{{name}}}; a command can use {{base}}, {{pr}} and {{spec}}")
                for run, bare in NPM_SCRIPT.findall(value):
                    script = run or bare
                    if scripts is None:
                        found.append(f"{key}: runs npm script {script}, but {tree} has no package.json")
                    elif script not in scripts:
                        found.append(f"{key}: runs npm script {script}, which package.json does not have")
    return found


def check(repos: str, args: list[str]) -> int:
    if len(args) > 1:
        raise ConfigError("usage: keel config check [file]")
    tree = git(".", "rev-parse", "--show-toplevel") or os.getcwd()
    if args:
        path, data = args[0], load(args[0])
    else:
        found = matched(repos, git(".", "remote", "get-url", "origin"))
        if not found:
            print(f"no config in {repos} matches this repository; keel's defaults apply")
            return 0
        path, data = found
    # The tree is checked only against a file whose keys and types hold.
    found_problems = problems(data) or tree_problems(path, data, tree)
    for p in found_problems:
        print(f"{path}: {p}")
    if found_problems:
        return 1
    print(f"{path}: ok")
    return 0


def main() -> None:
    repos, args = sys.argv[1], sys.argv[2:]
    try:
        if args[:1] == ["check"]:
            sys.exit(check(repos, args[1:]))
        show(repos, args)
    except ConfigError as e:
        for line in str(e).splitlines():
            print(f"keel: {line}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
