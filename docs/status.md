# keel status

`keel status --json [path]` prints every run on the machine not yet archived, or the one for `path`, as a JSON array.
It is the one seam treetop reads, so it reads files only, never git or treehouse, and is fast enough to poll.

## Where runs live

Each run is `~/.local/state/keel/runs/<tree-key>/status.json`, outside the tree, so a run never shows as work in it.
`<tree-key>` is the tree's absolute path with every `/` and `.` turned into `-`, as Claude Code names its project folders.
Join a run to a tree by its `tree` field, not by the key.
Writes go to a temporary file in the same folder and are then renamed, so a reader never sees half a file.
An ended run moves to `runs/archive/<tree-key>/<started_at>/` and is no longer listed.
Returning a tree does not end its run, so `keel provision`, which treehouse runs on every new lease, first archives any run the last lease left in the tree, with the note `tree leased again`: an active or paused one as `stopped`, one that already ended on its own keeping its state.
A run it cannot archive is named in one `keel:` line on stderr, and provisioning goes on.

## Schema, version 1

Fields are only ever added, never renamed or removed, and a new field never changes the meaning of an old one.
A change that would break a reader bumps `version`.

| Field | Type | Meaning |
|---|---|---|
| `version` | number | `1` |
| `tree` | string | the tree's absolute path, its git toplevel |
| `branch` | string | the branch the run started on, empty when detached |
| `playbook` | string | the playbook the router matched, such as `bug-fix` |
| `goal` | string | the goal as the router restated it |
| `issues` | array | the issue ids the run works on, such as `ANB-140`, uppercase, each once, in the order they joined: the id in the branch name at `keel run start`, the one `keel issue begin` says `go` or `ask` to, the id a `keel ship` commit headline starts with, and any `keel run issue add` names. `keel status` prints `[]` for a run started before issues, which has no `issues` key |
| `state` | string | `active`, `paused`, `done`, `stopped` or `failed`; a run that stopped or failed on its own, by giving up or by its budget, stays listed until `keel run stop` archives it |
| `reason` | string | set when a run ended on its own: `gave up` or `budget` |
| `playbook_hash` | string or null | the sha256 of `playbooks/<playbook>.md` when the run started, so runs that followed different versions of a playbook can be told apart; null when there is no such file |
| `steps` | array | the playbook's steps, each `{title, state, reason, skip_code, attempts, stage}`, with `state` one of `pending`, `doing`, `done` or `skipped`, and `skip_code` and `reason` set only on a skipped step |
| `steps[].skip_code` | string or null | why a step was skipped: `not-applicable` (it does not apply to this task), `already-done` (its work was done earlier), `user-said` (the user said to skip it) or `blocked` (it cannot run here); `reason` holds the note given with it, null when there was none. A run started before skip codes has no `skip_code` key, and its skips keep their free-text `reason` |
| `steps[].attempts` | array | one `{started_at, ended_at, state}` per time the step was set to `doing`; the open one has `ended_at` null and `state` `doing`, and a closed one says how it ended: `done`, `skipped`, `left` (another step was set to `doing`), `paused` or `ended` (the run stopped, gave up or ran out of budget). Step 1 is set to `doing` when the run starts. Any later step finished or skipped without being set to `doing` has none, and a run started before attempts were recorded has no `attempts` key |
| `steps[].stage` | string or null | the stage the step belongs to, `understanding`, `building`, `checking` or `shipping`, from the `###` heading it sits under in the playbook's `## Steps`; null for a step under no such heading and for every step of a run started with `--steps`. A run started before stages has no `stage` key on its steps |
| `current` | number or null | the 1-based step being worked on, else the first one still open, else null; a run starts on step 1 |
| `stage` | string or null | the stage of the `current` step, added by `keel status` and never stored; null when `current` is null or the step has no stage |
| `started_at`, `updated_at` | string | UTC, `YYYY-MM-DDTHH:MM:SSZ` |
| `stale` | boolean | an active run whose tree had no live process at the last `keel sweep` |
| `attention` | number | the count of rows in the run's `decisions.tsv` flagged for attention |
| `done_check` | object or null | the last done check the Stop hook or `keel run stop done` ran: `{exit, passed, head, at, tail}`, with `tail` the output's last 40 lines |
| `contract_hash` | string or null | the sha256 of the run's `contract.md` when it started; null for a run with no contract |
| `verifier` | object or null | the last `keel:verifier`'s verdict, recorded by the SubagentStop hook: `{verdict, tree, at, findings}`, with `tree` the `HEAD^{tree}` it judged |
| `gate` | null | no longer written, since keel has no gate; kept so readers of version 1 see the field they expect |

An archived run also has `ended_at` and `note`.

## Commands

- `keel run start --playbook <name> --goal <text> [--steps <file>] [--replace]` starts a run in the current tree on step 1, with the playbook's numbered steps, word for word, each with the stage of the heading it sits under, read from the same version of the file its hash is taken from; `--steps <file>`, one step per line, gives them instead, as for a task no playbook fits. It refuses when an active or paused run holds the tree, unless `--replace`, which archives the old one as `stopped`.
- `keel run step <n> doing|done|skip <code> [note] [--next]` moves a step on, and resumes a paused run; `--next` after `done` or a skip also starts step n+1 in the same update, and on the last step it is refused, changing nothing. A skip takes one of four codes, `not-applicable`, `already-done`, `user-said` or `blocked`, and any other is refused with the four listed.
- `keel run issue add <ID>` adds an issue id, such as `ANB-144`, to the run's `issues`, uppercased, from any team and without asking Linear; an id already listed changes nothing and still exits 0.
  It refuses a malformed id, and outside an active or paused run it fails with `no active run`; a paused run takes the id and stays paused.
  Two other places add ids on their own.
  `keel run start` adds the first id of the repository's team, its repo config's `linear.team`, found in the branch name in any case, so `feature/anb-140-export` starts the run with `ANB-140`; a new run starts with that id or none, never carrying ids over from an archived run.
  `keel ship`, after it commits, adds the id of that team its headline starts with, written in capitals, such as `ANB-143` from `ANB-143 Fix the export timeout`; this is best effort, so a failure here never changes what `keel ship` does or its exit code.
- `keel run pause` pauses the run; a resume note on stdin is kept in its folder as `resume.md`.
- `keel run stop done|stopped|failed [--note <text>] [--tree <path>]` ends the run and archives it.
  A contracted run stops as `done` only once its done check has passed at HEAD: with no pass recorded there, keel runs the check itself, records it in `done_check` and `decisions.tsv` as the Stop hook does, and archives the run on a pass, or refuses on a fail, flagged for attention, leaving the run as it was.
  A contract changed since the run started is never run, and the stop is refused.
- `keel provision [dir]` archives the run the tree's last lease left, if any, as above, before it provisions the tree.

## Verdicts outside a run

Every `keel:verifier`'s verdict is recorded for its tree, run or no run, in `~/.local/state/keel/verdicts/<tree-key>.json`: `{verdict, tree, path, at, findings, agent_id}`, with `tree` the `HEAD^{tree}` it judged, `path` the tree's absolute path and `agent_id` the verifier's agent id.
A verifier that hands its report back through a SubagentHandback call has it recorded by the PostToolUse hook on that call; any other verifier has it recorded from its last message by the SubagentStop hook, which fires each time the verifier ends a turn.
A message without a `VERDICT:` line, such as a pause to wait on background work, records a provisional fail the first time that verifier stops on one, and nothing after, so a verifier that never states a verdict still fails once.
A stated verdict always records, and replaces that verifier's earlier record rather than adding a round.
`keel verdict` in a tree prints the last one and passes only when it is a pass on the code at HEAD; `keel verdict --json` prints the record.

That file keeps only the last verdict, so every verdict is also appended to `~/.local/state/keel/verdicts.jsonl`, one JSON object per line: `{at, verdict, category, tree, path, branch, agent_id, provisional, run_started_at, playbook, step}`, with `branch` the branch the tree was on, null when detached, with `agent_id` the verifier's agent id and `provisional` true on the fail recorded for a message without a `VERDICT:` line, with `category` the costliest kind of finding the verifier named on its `CATEGORY:` line (`behaviour`, `done-check`, `suite`, `lint`, `uncommitted` or `other`; `unknown` when it named none, and null on a pass), with `run_started_at`, `playbook` and `step` (the run's `current`) taken from the tree's active run, and null when it has none.
The verifier rounds a change took before it passed are counted from it, one per verifier: its last stated row, else its provisional one, with a row that has no `agent_id`, written before rows had one, a round of its own.
`/keel:ship` reads it before a push, so the session that did the work never reports its own pass.

## Script events

Each keel script a step calls appends one line per call to `~/.local/state/keel/events.jsonl`, so what each script settles, and why it hands work back, can be counted.
Each line is `{at, cmd, args, exit, reason, ms, tree, playbook, step}`: the subcommand and its arguments, the exit code (0 settled, 2 handed to the agent, 1 broke), the exit-2 reason or the error, null on exit 0, how long it took in milliseconds, the tree it ran in, and the playbook and step (the run's `current`) of the tree's active run, null when it has none.
`keel run`, `linear`, `issue`, `verdict`, `verify-brief`, `stack`, `ship`, `merge`, `queue` and `pr` write it, with `cmd` the command and its verb, such as `run step`, `linear get` or `pr wait`; each script added later calls the same helper.
The step is the run's `current` once the call has finished, so `run step 3 done` records the step after it, and `run stop` records none.
Hooks and `keel status`, which run on every tool call or are polled, write nothing of their own; a git-guard refusal shows as the `run decide` it records.
Writing the line never changes the script's own exit code or output.

## What a run holds

While a run is active or paused, `keel sweep`, SubagentStop and WorktreeRemove keep its tree, saying `kept <path>: run <playbook> <state> at step <n>`.
A stale run is listed by `keel sweep` and never cleared by it: `keel run stop stopped --tree <path>` clears it by hand.

## Contracts and the decision log

A run started with `--contract <file>` copies the contract into its folder and records its hash; `templates/contract.md` is the template.
The Stop hook runs the contract's `done:` command when the session tries to end its turn, and blocks the turn until it passes, `giveup.md` exists in the run's folder, or the `budget:` is spent.
A contract changed since the run started blocks the turn, and its command is never run.
A contract whose header says `lands: true` has a done check that reads the PR's state on GitHub, such as `keel pr wait --for 0`, which fails until the merge by design, or `keel pr wait --for 0 --until ready`, which fails until the PR is ready.
`keel verify-brief` names that check without running it, saying its failing is not a finding, so the verifier judges the change against the issue's acceptance; the Stop hook still runs it, and its block tells the session to wait with `keel pr wait` or end the run on a critical stop.
`keel run start --contract` refuses any other value of `lands:`.
`/keel:babysit` starts its run with one of two fixed contracts, `skills/babysit/contract.md` for `merge` and `contract-hold.md` for `hold`, the only contracts started without an approval stop, and ends on a critical stop with `keel run decide ... --attention` and `keel run stop stopped`, never `giveup.md`.

`decisions.tsv` in the run's folder has one row per decision, tab-separated: time, step, decision, why, evidence, result, and `yes` when it is flagged for attention.
A verifier's row has `verifier: pass` or `verifier: fail` as its decision and `HEAD^{tree} <hash> agent <id>` as its evidence; its provisional fail has the result `provisional fail`, and only its first is logged.
Failed done checks, skipped steps, a changed contract, a spent budget and a give-up are flagged on their own; `keel run decide ... --attention` flags the agent's own.

## Grants

In a tree with an active contracted run, git-guard holds commits, pushes and PRs to the contract's `grants:`.
`commit` allows `git commit` on the run's branch (never `--amend`), and `git commit-tree` and `git update-ref refs/heads/<run branch>`.
`push` allows only `git push -u origin HEAD:<run branch>`, never forced, never a protected branch.
`draft-pr` allows only `gh pr create --draft --base <the base>`.
`pr` allows `gh pr create --base <the base>`, with or without `--draft`, and with both granted `pr` wins.
`pr` also runs the repo config's after-commands on every push and PR in the run, as `keel ship` runs them outside one; each still goes to git-guard first.
git-guard does not itself gate `gh pr comment`, the form an after-command such as asking a review bot to look again usually takes, except one that posts to the merge queue's bot, below.
`queue` allows `keel queue`, which posts the repo config's `merge.queue` command on a PR verified at its head; in a run without it git-guard refuses `keel queue`.
`merge` allows `keel merge`, which in a run also exits 2 unless the PR is verified at its head: local HEAD is the PR's head and `keel verdict` passes for it; in a run without it git-guard refuses `keel merge`, and `keel merge` itself exits 2 before merging.
A push or PR also needs a passing `verifier` recorded against the `HEAD^{tree}` being sent, so a commit that leaves the tree unchanged keeps it, and any code change needs it again.
`gh pr merge`, `ready`, `close` and `reopen`, retargeting a PR, and deleting a branch or tag are refused in a run whatever the grants: a run merges only through `keel merge`.
Once `contract.md` no longer matches the `contract_hash` recorded when the run started, none of its grants hold: git-guard refuses every step that needs one, and `keel ship`, `keel queue` and `keel merge` exit 2 before doing anything, each saying the contract changed.
Each refusal is logged to `decisions.tsv`, flagged for attention.

## The merge queue

`keel queue` is the only way a PR enters the merge queue the repo config's `merge.queue` names, in a run or not.
git-guard takes the queue's bot from the first `@word` of `merge.queue`, such as `mergifyio` in `gh pr comment {pr} --body '@mergifyio queue'`, and refuses any `gh pr comment`, `gh pr review`, `gh issue comment` or `gh api` call whose body mentions it.
A mention counts anywhere in the body, in any case, when it is the bot's word or either is a prefix of the other and the shorter has at least 6 characters, so `@Mergify` and `@mergifyio` catch each other while `@me` and `@merge` do not.
The body is read from `--body` or `-b`, the file `--body-file` or `-F` names, and `gh api`'s `-f`, `-F`, `--field`, `--raw-field` and `--input`, a `-F` value starting with `@` read from its file.
What it cannot read before the call runs is refused too: a body from stdin, a body file that does not exist yet or that the same Bash call could rewrite first, and a body holding `$(`, a backtick or `$VAR`.
gh's own flags before its command, such as `gh -R o/r pr comment`, are read past, and so are `command`, `exec` and `env` in front of gh and a path to it, such as `/usr/bin/gh`.
A wrapper such as `bash -c` that runs gh and names the bot is refused, and so is a `gh alias` naming it, since the alias would later post under a name git-guard cannot tie to it.
An alias is read from the line for `gh alias set` and from the file `gh alias import` names; one set or imported from stdin is refused, since git-guard cannot read it.
An alias defined before, or written into gh's config by other means, is out of its sight.
`keel queue`'s own command reaches git-guard marked with a `keel_origin` field Claude Code's hook input never carries, which lets it past this rule alone.
In a run the refusal is logged to `decisions.tsv`, flagged for attention.
git-guard sees only Bash calls that run gh, so it cannot close every way round: a request to GitHub's API that does not go through gh, such as `curl` with `gh auth token`, or a gh call inside a script file, gets through.
Outside a run it matches what it recognises as a call to gh, so a launcher it does not name, such as `nice gh` or `xargs gh` with the body in a file, also gets through; inside a run any wrapper around gh is refused whatever it names.
The rule is a guard against a session queueing by mistake, not a sandbox.
