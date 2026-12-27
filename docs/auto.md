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

```
keel auto list                what is watched, and the last issues handled
keel auto run bosun ABC-123   one issue now, such as one filed earlier
keel auto logs                the last events
keel auto logs ABC-123        one issue's report
keel auto off bosun           stop
```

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
| `notify` | a shell command given each report on stdin, such as one that sends it to your phone | |
| `model` | Claude's model | your account's |
| `minutes` | the longest one run may take | 10 |
| `runs_a_day` | the most runs in a day | 20 |

## What holds it

- The issue's text is written by whoever can file one, so Claude gets no shell, edits or web, no settings or plugins, nothing outside the copy, and never the tracker's key.
- keel checks the verdict before anyone sees it: every part is there, each file and line exists, each duplicate is an open issue. Links, images and mentions are taken out.
- Each issue is handled once, even across a crash or restart, and one at a time. A failed run is retried once, ten minutes later, then shown in `keel auto list`.
- It never changes an issue's state, priority or labels.

## Your own

`~/.keel/you/automations/<name>/triage.md` holds an automation of yours, or replaces keel's of that name.
It is the instructions Claude gets, and its verdict has the same parts as Bosun's.
