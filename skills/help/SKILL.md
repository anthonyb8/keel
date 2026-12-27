---
name: help
description: Answer a question about keel for this machine and repository, and give one prompt or command to use next - getting set up, starting a task, picking a skill or playbook, a run that went wrong, Bosun, and making keel your own. Run only when the user types /keel:help.
argument-hint: "[question]"
disable-model-invocation: true
---

# keel help

The text after `/keel:help` is a question about keel.
Answer it, give one prompt or command to use next, and stop: the user sends it, not you.

Change nothing: no edit, no run, no other skill, and no command but the ones that read, named below.
A message that asks for work, such as "fix this bug", gets no work and no look at the code. Reply with the `/keel:mode` prompt that would start it, worded from what they said, and one line on what it will do.

This file says where answers are, and the files it names hold them.
Read the one you route to before quoting it, and trust it where it disagrees with this one.

## Find the need

Take it from the question and the conversation, and go to that section.
With no question and nothing in the conversation that shows one, reply with only this and wait, then answer only the section they pick:

> What do you need?
> 1. Get set up
> 2. Start a task
> 3. Pick a skill or playbook
> 4. Fix a run that went wrong
> 5. Bosun, which looks at new issues for you
> 6. Make keel your own

When the answer depends on this machine or repository, look first, and mention only what changes the answer:

- `keel doctor`: what is missing here, each line with what to do about it.
- `keel config`: how keel works in this repository.
- `keel status --json .`: the run in this tree.
- `keel auto list`: what Bosun watches.

`keel help` lists every command.
Claude Code puts `keel` on the path of your own shell commands alone: when you give the user a `keel` command and they may not have it in their terminal, say they can ask you to run it instead.

## Get set up

Run `keel doctor`. A `missing` line is the answer: say what it is for, and give the command that fixes it.
When `~/.keel/you` is missing or the repository is on defaults that do not fit it, the next step is `/keel:setup`.
When nothing is missing, say so, and give a first `/keel:mode` prompt.

## Start a task

`/keel:mode <task>` picks the playbook, so the prompt needs only the goal and how to tell it is done, not a list of skills.
It also takes an issue, such as `ABC-123` or `#12`, or a project's name. `keel doctor` says whether this repository's issues are in Linear or on GitHub.
It stops with the change uncommitted; `/keel:ship` ships it.

## Pick a skill or playbook

`/keel:mode` is the default, and runs the others when its steps need them.
Name another skill when the user wants only that part. Read its `${CLAUDE_PLUGIN_ROOT}/skills/<name>/SKILL.md` before recommending it.

| Skill | When the user wants to |
|---|---|
| `/keel:mode` | do any task, or build an issue or a project |
| `/keel:setup` | set keel up on this machine or for this repository |
| `/keel:spec` | write an issue, or break a build into issues |
| `/keel:audit-issue` | check an issue against the code and find its open decisions before building it |
| `/keel:mockup` | see a design for a UI change before it is built |
| `/keel:schema` | see some database tables and how they relate, as a diagram |
| `/keel:implement` | build an issue that has been audited |
| `/keel:write-tests` | write the tests a change needs |
| `/keel:e2e` | turn an issue's acceptance checks into a browser test |
| `/keel:audit-code` | find code that need not be there |
| `/keel:audit-tests` | find tests that are not worth keeping |
| `/keel:comments` | cut the comments a change does not need |
| `/keel:verify` | have a fresh agent run the change and say whether it works |
| `/keel:ship` | commit, push, open a PR, or merge one |
| `/keel:babysit` | carry their own PR to ready, or with `merge` to merged, unattended |
| `/keel:review` | review someone else's PR |
| `/keel:catchup` | see what a run did and what needs them |
| `/keel:help` | ask how to use keel |

A playbook is the steps `/keel:mode` follows, and has no command of its own: describing the task picks one.
`${CLAUDE_PLUGIN_ROOT}/playbooks/README.md` lists each with the task it is for, in words that pick it. Read it whenever the question is about playbooks, or no skill above fits.

## Fix a run that went wrong

Look at `keel status --json .` first.
`${CLAUDE_PLUGIN_ROOT}/docs/how-it-works.md` says how each part behaves.

| What they see | What to do |
|---|---|
| It took a question or a new task for the next step of the last one | Say "new task", or type `/keel:mode` again with the task. |
| It picked the wrong playbook | Type `/keel:mode` again, saying what kind of task it is, in the index's words. |
| The session died or was closed part way | `/keel:mode pick up where the last session stopped`, in the same tree. |
| An old run still shows, and nobody will finish it | `keel run stop stopped --tree <path>`. |
| A session will not end its turn | Its contract's done check still fails: `/keel:catchup` shows what it last said. |
| A push was refused | keel wants a pass for the commit it is on: `/keel:verify`, then ship again. |
| A git command was refused | git-guard names why. `keel protected` lists the branches it holds. |
| A skill did not start by itself | One whose file has `disable-model-invocation: true` starts only when typed, or as a playbook's step. |
| An unattended run ended, and they want to know how it went | `/keel:catchup`. |

## Bosun

Run both `keel auto list` and `keel doctor`, even when the first seems to answer it, and read `${CLAUDE_PLUGIN_ROOT}/docs/auto.md`.
Say what is wrong here and give the command that fixes it:

- Nothing is watched, or this repository is not in the list: `keel auto on bosun`, run in the repository.
- A line starting with `!` says what failed. A timer that is not running, or no systemd, comes with its fix in the same line.
- An issue marked `failed` has its reason beside it; `keel auto logs <ID>` has the rest, and `keel auto run bosun <ID>` tries it again.
- It is on and running, but an issue was passed over: it handles only issues filed after it was turned on, in Linear only those in the watch's `state`. `keel auto run bosun <ID>` does one now.
- A `missing` line from `keel doctor` about `gh` or the Linear key stops Bosun reading issues, so fix it first.

## Make keel your own

Everything of the user's is in `~/.keel/you`, and a keel update leaves it alone:

- `CLAUDE.md`: rules for every session.
- `VOICE.md`: how their commits, PRs and issues read.
- `OPINIONS.md`: what they hold to in code.
- `repos/*.toml`: how keel works in each repository; `${CLAUDE_PLUGIN_ROOT}/docs/config.md` lists the keys, and `keel config check` checks a file.
- `models.toml`: the model and thinking level each kind of keel agent runs on; `${CLAUDE_PLUGIN_ROOT}/docs/models.md`, and `keel doctor` shows them.
- `auto.toml` and `automations/`: what Bosun watches, and automations of their own; `${CLAUDE_PLUGIN_ROOT}/docs/auto.md`.

`/keel:setup` fills them in with them. For one change, name the file and give the line to add.

## Reply

Lead with the answer, in a few lines, about this machine and repository rather than keel in general.
End with exactly one prompt or command, in a code block of its own, filled in from what they said.
Do not list alternatives, or tour the rest of keel, unless they ask.
