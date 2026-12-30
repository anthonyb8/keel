# keel auto

Automations that watch an issue tracker and act on what is filed, on a machine that stays on.
keel ships one, **Bosun**, switched off.

When an issue is filed, Bosun starts Claude in a copy of the repository where it can only read, and gives you a verdict: bug, performance, feature or question, the likely cause with its file and line, duplicates, a suggested priority and what to do next.
Checking for new issues uses no Claude.

## Turn it on

In the repository whose issues it should watch:

```
keel auto on bosun
```

It takes the Linear team from the [repo config](config.md), or watches the repository's GitHub issues when there is none, and handles only issues filed from then on.
On Linux a systemd user timer checks every minute; anywhere else, leave `keel auto watch` running.
`keel auto list` says when a timer has stopped, and what starts it again.

```
keel auto list                what is watched, and the last issues handled
keel auto run bosun ABC-123   one issue now, such as one filed earlier
keel auto logs                the last events
keel auto logs ABC-123        one issue's report
keel auto off bosun           stop
```

## Fix what it is sure of

```
keel auto on bosun --fix             triage, then fix
keel auto run bosun ABC-123 --fix    one issue now
```

When triage finds a bug or slowness it is at least fairly sure of, with no duplicate and nobody assigned, Bosun goes on to reproduce it, write a failing test, and fix it, following keel's bug-fix playbook.
It opens a draft PR on the branch `bosun/<issue>`, with the test's output before and after, or says why it stopped.
It tries each issue once, and never merges.

Claude can run commands in this stage, so it needs a sandbox: install `bubblewrap` and `socat` first.
It works for a bug a test can show without the internet, a database or a container.

## What it watches

`~/.keel/you/auto.toml` holds a `[[watch]]` for each team or repository.
Edit it at any time: the next check uses it, and a watch you add starts from then.

```toml
[[watch]]
automation = "bosun"
team = "ABC"
key = "LINEAR_API_KEY"        # the name of the variable, never the key
state = "Triage"
repos = ["~/work/app"]
report = "me"
```

| Key | What it is | Default |
|---|---|---|
| `automation` | which automation | |
| `team`, `key` | the Linear team's key, and the variable holding the API key, from the environment or your shell's rc file | |
| `github` | `owner/repo`, in place of `team` and `key` | |
| `state` | the Linear state a new issue is in | `Triage` |
| `repos` | the checkouts to read the code from, as last pushed to the base branch; with several, it finds the one the issue is about | |
| `report` | `me` keeps the verdict for `keel auto list` and `logs`, `comment` posts it on the issue under your name | `me` |
| `skip_creators` | people whose issues it leaves alone, by email in Linear or login on GitHub, such as `["me@acme.com"]` | |
| `skip_assigned` | leave alone an issue that already has an assignee | `false` |
| `notify` | a shell command given each report on stdin, such as one that sends it to your phone | |
| `model` | Claude's model | your account's |
| `minutes` | the longest one run may take | 10 |
| `runs_a_day` | the most runs in a day | 20 |
| `fix` | open a draft PR for a bug it is sure of | `false` |
| `fix_minutes` | the longest one fix may take | 60 |
| `fixes_a_day` | the most fixes in a day | 3 |
| `reads` | folders in your home the fix stage needs, such as `~/.nvm` | |

An issue it skips costs no run, and `keel auto run bosun ABC-123` still handles it.
One it skipped for its assignee is handled if it is unassigned while still in that state.

## What holds it

- The issue's text is written by whoever can file one, so Claude gets no shell, edits or web, no settings or plugins, nothing outside the copy, and never the tracker's key.
- keel checks the verdict before anyone sees it: every part is there, each file and line exists, each duplicate is an open issue. Links, images and mentions become plain text.
- Each issue is handled once, even across a crash or restart, and one at a time. A failed run is retried once, ten minutes later, then shown in `keel auto list`.
- It never changes an issue's state, priority or labels.

The fix stage can edit and run code, so it is held further:

- Its commands run in Claude Code's sandbox, with no internet, home folder, keys or local services, and it refuses to start without one.
- Claude never commits or pushes. keel takes the changed files into a clean copy, where the test must fail without the fix and pass with it, and the repo config's `checks.fast` must pass.
- keel refuses a change to CI, git or agent settings, a link, or one of over 20 files or 500 lines.
- Your CI runs on the branch it pushes, as on any PR, so leave `fix` off where strangers can file issues and CI holds secrets.

## Your own

`~/.keel/you/automations/<name>/triage.md` holds an automation of yours, or replaces keel's of that name, and `fix.md` beside it does the same for the fix stage.
They are the instructions Claude gets, and their answers have the same parts as Bosun's.
