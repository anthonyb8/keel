---
name: setup
description: Set keel up for someone new, or for a repository keel does not know yet - check what is installed, write their rules, voice and repo config with them, and finish with keel doctor clean. Use when the user types /keel:setup or asks to set up or configure keel.
argument-hint: "[repo]"
disable-model-invocation: true
---

# Set keel up

Get the user from a fresh install to a first `/keel:mode` in a few minutes.
Ask little: everything here has a default that works, and all of it can be changed later in `~/.keel/you`.

## 1. See what is there

Run `keel init`, which keeps any file already in `~/.keel/you`, then `keel doctor`.
For each `missing` line, say what it is for and give the command that fixes it; signing in to `gh` and installing tools are the user's to run.
`optional` lines are named once and left alone unless the user wants them.

## 2. How they work

Ask at most four questions in one go, each with a suggested answer, leaving out any whose file they have already filled in:

- anything they always want done, or never done: `~/.keel/you/CLAUDE.md`;
- how their commits and pull requests should read: `~/.keel/you/VOICE.md`. Offer to take it from their last ten commits, with `git log --author`, rather than have them describe it;
- what they hold to in code, if they have a view: `~/.keel/you/OPINIONS.md`.

Write their answers in their words, one instruction to a line, in place of the starter text for that part, and show each file.
Leave a part they skipped as the starter has it.

## 3. The model for each kind of agent

Every agent keel starts runs on the session's model until `~/.keel/you/models.toml` says otherwise; `${CLAUDE_PLUGIN_ROOT}/docs/models.md` describes it.
With no such file, offer this set, and say what it is for: a different model judges the work, and small jobs cost less.

```toml
[verify]
model = "fable"

[audit]
model = "opus"

[comments]
model = "sonnet"

[delegate]
model = "opus"

[search]
model = "haiku"
```

Write the file only on a yes, with any role they change, and with no `effort` unless they ask for one.
With a file already there, show what `keel doctor` lists for it and leave it alone unless they want a change.

## 4. This repository

`keel config` prints what keel uses here. In a repository on its defaults, look before asking:

- the branch work goes into, from `gh repo view --json defaultBranchRef` and where recent pull requests went;
- the quick check and the tests, from its `CLAUDE.md`, `package.json`, `Makefile` or CI workflow;
- how the app starts and at what URL, when it has one;
- Linear or GitHub issues: ask, with GitHub suggested unless commits or branches carry IDs such as `ABC-123`.

Where the defaults are right, write no config, and say so.
Otherwise copy `~/.keel/you/repos/example.toml` to one named for the repository or its owner, keep only what differs, and set `match` to its origin.
For Linear, put the team key and the **name** of the variable holding the API key; the user sets the variable in their shell themselves, and never pastes the key here.
Run `keel config check`, and fix what it reports.

## 5. Finish

Run `keel doctor` again and show what it prints.
Then say, in three lines: `/keel:mode <task>` starts work, `/keel:ship` ships it, and `~/.keel/you` holds everything written here.
Suggest one real first task: an open issue in this repository that looks small.
Do not start it, and do not commit anything.
