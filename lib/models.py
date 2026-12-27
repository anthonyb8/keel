"""The model and thinking level the user chose for each kind of keel agent.

They are in `~/.keel/you/models.toml`, a table per role, each with an optional
`model` and `effort`. An unknown role, key or value is an error naming the
file, so a typo cannot quietly leave an agent on another model.
docs/models.md describes it.

    python3 -I models.py <file> list    each role and what it runs on, one a line
    python3 -I models.py <file> hook    PreToolUse on Agent: event JSON on stdin
"""

import json
import os
import sys
import tomllib
from typing import TypeAlias, TypedDict

Json: TypeAlias = None | bool | int | float | str | list["Json"] | dict[str, "Json"]


class Choice(TypedDict, total=False):
    model: str
    effort: str


ROLES = {
    "verify": "keel:verifier",
    "audit": "keel:auditor",
    "comments": "keel:comments",
    "delegate": "keel:agent",
    "search": "keel:search",
}
# What Claude Code's Agent tool takes.
VALUES = {
    "model": ("fable", "opus", "sonnet", "haiku"),
    "effort": ("low", "medium", "high", "xhigh", "max"),
}


class ModelsError(Exception):
    pass


def problems(data: dict[str, object]) -> list[str]:
    found = []
    for role, choice in data.items():
        if role not in ROLES:
            found.append(f"{role}: unknown role; the roles are {', '.join(ROLES)}")
        elif not isinstance(choice, dict):
            found.append(f"{role}: should be a table, [{role}]")
        else:
            for key, value in choice.items():
                if key not in VALUES:
                    found.append(f"{role}.{key}: unknown key; a role takes model and effort")
                elif value not in VALUES[key]:
                    found.append(f"{role}.{key}: {json.dumps(value, default=str)} is not one of {', '.join(VALUES[key])}")
    return found


def load(path: str) -> dict[str, Choice]:
    if not os.path.lexists(path):
        return {}
    try:
        with open(path, "rb") as f:
            data = tomllib.load(f)
    except OSError as e:
        raise ModelsError(f"{path}: cannot read it: {e.strerror}")
    except ValueError as e:  # not TOML, or not UTF-8
        raise ModelsError(f"{path}: not valid TOML: {e}")
    found = problems(data)
    if found:
        raise ModelsError("\n".join(f"{path}: {p}" for p in found))
    return data


def show(path: str) -> None:
    chosen = load(path)
    for role in ROLES:
        choice = chosen.get(role, {})
        model = choice.get("model", "the session's model")
        effort = f"{choice['effort']} effort" if "effort" in choice else "the session's effort"
        print(f"{role}: {model}, {effort}")


def hook(path: str) -> None:
    event: dict[str, Json] = json.load(sys.stdin)
    asked = event.get("tool_input")
    if not isinstance(asked, dict):
        return
    role = next((r for r, agent in ROLES.items() if agent == asked.get("subagent_type")), None)
    if role is None:
        return
    output: dict[str, Json] = {"hookEventName": "PreToolUse"}
    try:
        choice = load(path).get(role, {})
    except ModelsError as e:
        output |= {
            "permissionDecision": "deny",
            "permissionDecisionReason": f"keel cannot tell which model this agent runs on until this is fixed:\n{e}",
        }
    else:
        if not choice:
            return
        output["updatedInput"] = {**choice, **asked}
    print(json.dumps({"hookSpecificOutput": output}))


def main() -> None:
    path, verb = sys.argv[1:]
    try:
        {"list": show, "hook": hook}[verb](path)
    except ModelsError as e:
        for line in str(e).splitlines():
            print(f"keel: {line}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
