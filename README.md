# keel

The setup every Claude session runs in: enforced rails, one front door that picks a playbook for the task, and a trust layer that lets an agent be left alone with a task and trusted with what it brings back.

## Install the plugin

```
/plugin marketplace add anthonyb8/keel
/plugin install keel@keel
```

It needs `git`, `gh`, `jq` and Python 3.11 or newer.
Then type `/keel:mode <task>`, or an issue such as `/keel:mode #12`: it picks a playbook and follows it.
Without it a session has only keel's rules, git-guard and the skills you call, such as `/keel:ship`, so other plugins work beside it.
Issues come from Linear when a repo config names a team, else from GitHub or your own description, and worktrees from treehouse's pool when it is installed, else from plain `git worktree`.

`plugin/` is generated from the rest of this repository, with its rules from `rules/plugin.md`: after changing anything it is built from, run `python3 -I rails/lib/build-plugin.py` and commit the result, or `tests/run.sh` fails.

## The full setup

The rest of this page is the whole of keel as its author runs it, whose commands are named `/keel-ship` rather than `/keel:ship`.
It adds what the plugin leaves out: a router in every session, permission lists, stats, evals and `/keel-reflect`.
Beside it the plugin's hooks do nothing, so the two never both act on a session.

keel was built beside [harness](https://github.com/anthonyb8/harness) and replaces it through `install.sh --global`, one reversible step at a time; [docs/switch.md](docs/switch.md).
Until a machine takes step 1, keel never writes a harness path: a keel session runs through `keel claude`, on its own config dir, and a plain `claude` stays exactly as it was.
After it, `~/.claude` is keel's config dir and a plain `claude` runs on keel.

### Install

```sh
curl -fsSL https://raw.githubusercontent.com/anthonyb8/keel/main/bootstrap.sh | bash
keel claude                  # then /login once in this session
```

Every merge to `main` is released as `v<YYYY>.<MM>.<DD>.<n>`, and sessions run whichever version `~/.keel/current` points at:

```sh
keel version                 # the version sessions run
keel update [version]        # download the newest release, or that one, and switch to it
keel rollback                # switch back to the version in use before the last switch
keel use ~/keel              # develop keel: run sessions on a checkout, so its edits are live
keel use <version>           # and back to a release
~/.keel/current/install.sh --check   # report drift without changing anything
```

To make keel the setup every session runs in, in place of harness, `install.sh --global` takes over harness's paths one step at a time, each run alone with `--step <n>` and undone by the commands it prints: 1 Claude Code (`~/.claude`, `devproxy` and the `harness` shim in `~/.local/bin`), 2 treehouse's config, 3 the line of `~/.zshrc` and 4 treetop's config, the last two printed for you to change.
A bare `--global` says what each step would do and runs none, and `--global --check` reports each step's state; [docs/switch.md](docs/switch.md).

A switch runs the target's own `install.sh`, which swaps `~/.keel/current` in one rename, merges its settings and relinks its skills.
`~/.keel/versions` keeps the newest 5 releases, and whichever is in use or was before it.

`~/.keel/you` holds your own rules (`CLAUDE.md`), `VOICE.md`, `OPINIONS.md`, `settings.json`, `repos/`, the repo config, and `skills/`, your own skills, which `install.sh` links beside keel's unless keel has one of the same name.
`keel init`, which `install.sh` runs, makes it from `templates/you/` and keeps any file already there, with a local git history and no remote.
keel's rules in `rules/keel.md` import your `CLAUDE.md`, and keel's settings are merged into yours rather than linked, since Claude Code writes to that file: each install takes out what the last keel added, keeps your entries and Claude Code's, and adds the new ones.

`rails/shell/keel.zsh` defines `th`, `thr`, `tt` and `ttr` on keel; source it only at the switch's step 3, since harness's shell defines the same names.

Requires `claude`, `treehouse`, `jq` and `git`.

Before the switch, `keel claude` runs `claude` with `CLAUDE_CONFIG_DIR=~/.keel/claude`.
Its login, transcripts, memory, plugins and background jobs live there, apart from harness's.
The variable is set by `keel claude` alone, never in the shell or a settings file.
After step 1, `~/.claude` is a link to `~/.keel/claude`, and `keel claude` sets nothing: it is a plain `claude`, kept for muscle memory.

## What it does

- **Router.** Every keel session gets a short router at session start: the first reply to a task restates the goal, names the playbook it matched (or says no playbook fits), and opens the todo list with that playbook's steps word for word, a skipped step staying on the list as `skip: <code>: <note>`, its code one of `not-applicable`, `already-done`, `user-said` or `blocked`.
  `/keel <task>` forces a fresh match. Playbooks live in `method/playbooks/`, indexed in its `README.md`; subagents get no router and follow their brief.
- **Skills.** `/keel-pickup ABC-123` runs the `issue` playbook through the ported chain: `/keel-audit-issue`, `/keel-mockup` for a UI change, `/keel-implement`, `/keel-write-tests` and `/keel-e2e` in the same session, then `/keel-ship` and `/keel-merge` on the user's ask, or `/keel-babysit` to carry the PR to ready unattended, and `/keel-babysit merge` to land it. `/keel-pickup` on an issue filed from `keel template bug` runs the `bug-fix` playbook instead. `/keel-review 123` runs the `review-pr` playbook on someone else's PR: it checks the change against its linked issue, runs, audits and tests it in a tree of its own, and drafts a ranked review in the user's voice that goes up only on their "post it". `/keel-spec` files issues from `keel template feature`, `keel template bug` or `keel template project`. `/keel-schema` draws a slice of a database schema as a private Artifact of draggable tables joined by their foreign keys, with a proposed change marked.
- **Runs.** Every task a playbook routes is a run, recorded outside the tree under `~/.local/state/keel/runs/`. `keel status --json` lists them from files alone, fast enough to poll; [docs/status.md](docs/status.md) is the schema treetop reads.
  While a run is active or paused, sweep, SubagentStop and WorktreeRemove keep its tree; a run whose session died shows as `stale` and is cleared only by hand, with `keel run stop stopped --tree <path>`.
- **Stats.** `keel stats` shows which skills run most, take longest and get rerun, and on which model, from the run files and keel's own transcripts; `--json` is the full record, `keel dash` shows it as a page with Overview, Skills and Scripts views, in a tethered laptop's browser when keel runs on a server, and [docs/stats.md](docs/stats.md) says how each number is counted.
- **Contracts.** A run started with `--contract` (template: `trust/contract.md`) is held by the Stop hook: the session cannot end its turn until the contract's `done:` command passes, it writes `giveup.md`, or its `budget:` is spent. Decisions go to the run's `decisions.tsv`, and what needs the user is counted as Attention; `/keel-catchup` reviews the trail read-only.
- **Grants.** Inside a contracted run, git-guard allows only what the contract's `grants:` cover (`commit`, `push`, `draft-pr`, `pr`, `queue`, `merge`), each in one narrow form, `pr` alone allowing a ready PR and the repo config's after-commands, `queue` alone allowing `keel queue`, `merge` alone allowing `keel merge` on a PR verified at its head, and a push or PR only once a fresh `keel-verifier` (`/keel-verify`) has passed on that exact tree. `gh pr merge` is never run from a run.
- **Reflect.** `/keel-reflect` turns a session's or run's mistakes into proposed edits, each tied to evidence and placed at the strongest level that would have prevented it (rails, check, playbook, skill, rule). A finding seen once is held in the private `~/.local/state/keel/learning/seen.tsv`; it is proposed only when seen again, and applied only on approval, in a keel worktree.
- **Evals.** `keel eval <playbook> --variant <checkout>` runs the playbook's canned task on the installed keel and the variant, scores every result with scripted checks and one blind judge, and writes a result under `learning/evals/results/`. CI fails a PR that changes `method/` or `trust/` without a result for each playbook it reaches.
- **Trees.** In a keel session, `EnterWorktree`, `claude --worktree` and subagents with worktree isolation lease a pool tree from treehouse, on a named branch off the repository's base.
  keel holds its trees as `keel:<branch>` and `keel:agent-<id>`, harness as `claude:...`, so neither system's sweep or stop hook ever returns the other's tree.
  A subagent's empty tree goes back to the pool when it stops; `keel sweep --apply` catches the rest, except trees listed in `~/.config/keel/keep`.
- **Repo config.** `~/.keel/you/repos/*.toml` says how keel works in each group of repositories, matched by origin URL: the base, protected branches, provisioning, checks, stack, Linear team, e2e runner, the repository's own docs and its prose rules. `keel config` prints it over keel's defaults and `keel config check` checks a file against its tree; [docs/config.md](docs/config.md) lists the fields.
  Every copy of a repository reads the same file through its origin, with nothing in the repository and nothing registered. A session there gets the rules file the config names, headed with the config file, and a few facts from it, such as the base and the fast check.
  A broken config fails every command that reads it, rather than read as an unset value, and a session in that repository starts told why it has no rules.
- **Verify brief.** `keel verify-brief` prints what a verifier starts from: the base, the commits and diff stat against it, the contract's done check, then the repo config's `checks.fast` and `checks.select` run against the base, each with its exit and output tail, cached by the code it ran on so a second round reruns nothing unchanged, and `checks.gate` named for the verifier to run once the change is visible; a tree with uncommitted files is never cached, and a check that reads state outside the tree, such as `keel verdict`, does not belong in it.
- **Stacks.** `keel stack up` starts the tree's stack with the repo config's `stack.run` and prints the URL `stack.url` names once it serves, with `stack.sign_in`; it adds `stack.reset` on the tree's first `up`, after a branch switch and after a `stack.reset_when` path changes.
  `keel stack down` stops it, and `keel stack release` runs `stack.release`.
  `keel e2e` runs browser tests against it with `e2e.run`, else from a container on no network but the ports `stack.ports` names.
  keel's stack state lives in the tree's git dir as `keel-stack`, apart from harness's.
- **git-guard.** A `PreToolUse` hook refuses any merge, rebase, cherry-pick or revert that would move a protected branch: the base, the default branch and the repo config's `branches.protected`, as `keel protected` prints them, and any branch when `keel protected` fails.
  What it cannot place, such as a git call inside `bash -c`, it refuses rather than guesses.
- **Linear.** `keel linear` reaches any Linear workspace over its API: `team`, `get`, `search`, `create`, `update`, `comment`, `relate` and `project`, which takes a project's name or its code, such as `P-ANB-12`, and whose `order` lists its issues blockers first.
  `create` and `update` also set an issue's assignee, priority and parent.
  The repository picks the workspace through its repo config's `[linear]`: `team`, the team key, and `key`, the name of the env var holding that workspace's API key.
  The key is sent in a header file, never on a command line, and never printed.
- **Starting an issue.** `keel issue begin [ID]` takes the ID, else the branch name's, and reads the issue's state and open blockers: it exits 0 with `go`, or 2 with `stop` or `ask` and why, counting a blocker from the same project as cleared once a commit on the branch is headed with its ID; `keel linear update <ID> --state <name> --only-from <state,...>` moves an issue only from those states.
  It also prints the `branch` to build the issue on, `<type>/<id>-<slug>`: the type is `fix` for an issue filed from the bug template, `chore` for one labelled Chore, else `feature`, and the rest is Linear's branch name without its user prefix.
- **Shipping.** `/keel-ship` writes the commit message and PR body and runs `keel ship commit|push|pr`, which commits exactly the files named, pushes only once `keel verdict` passes for HEAD unless given `--skip-verify <why>`, and opens the PR into the base with a `Fixes` line for each of the branch's issues its body does not link, putting each git and gh command through git-guard first, then runs the repo config's `after.push` or `after.pr`, reporting their results; anything it cannot settle exits 2 with the reason and the facts.
- **Merges.** `/keel-merge squash` or `/keel-merge commit`, with an optional PR number, runs `keel merge <squash|commit> [n]`: it merges the PR, else the current branch's, with that method once the PR is ready, GitHub and the repo config's `branches.merge` allow the method, and no PR from the same head goes elsewhere.
  A skipped check counts as passed, as GitHub counts a skipped required check.
  Anything else exits 2 with the reason and every fact it gathered, and `/keel-merge` takes it to the user. git-guard refuses it inside a run whose contract does not grant `merge`.
- **Landing unattended.** `/keel-babysit [merge|hold]` carries the current branch's PR with no stop between the ask and the end: it starts a run of the `babysit-pr` playbook in `land` mode under a fixed contract, commits what is left, verifies, opens a ready PR, answers the threads of the repo config's review bot (`review.bot`) with a test-first fix or a dismissal listed in one PR comment, and fixes failing checks until `keel pr wait --until ready` says the PR is ready, its checks passed: those the repo config's `merge.admit` names, else all of them.
  `hold`, the default, ends there, under `method/skills/keel-babysit/contract-hold.md`, granting `commit, push, pr`.
  `merge` goes on to land it, under `method/skills/keel-babysit/contract.md`, granting `commit, push, pr, queue, merge`: through the repo config's merge queue (`merge.queue`) with `keel queue`, watched with `keel pr wait` and fixed when a failure or a conflict with the base takes it out, or with no queue through `keel merge` and the method `branches.merge` names for the base.
  A third dequeue, a check asking for a label, a red PR body check or anything else its contract does not cover stops the run for the user; at the end, `keel run stop done` runs the done check itself and ends the run.
- **Reviews.** `keel review tree <n>` leases a pool tree held as `keel:review-<n>`, detached on PR n's head with no local branch, and prints its path; run again, it moves the same tree to the PR's new head, and a PR from a fork exits 2, to be reviewed from its diff alone.
  `keel review post <n> --event COMMENT|REQUEST_CHANGES --body <file> [--comments <file>] --head <sha>` posts one review with its inline comments, refusing an approval, a closed PR, and a head that moved since the draft, each with exit 2 and why. git-guard refuses it inside a run.

## The four layers

- **Rails** keep a session inside the lines whatever it decides: permission lists, trees and git-guard.
- **Method** picks how a task is done: one front door that routes to a playbook, and the skills those playbooks run.
- **Trust** lets a run be left alone: a contract, a done check, a decision log and an independent verifier.
- **Learning** turns what a session taught into edits to the rules, held to a blind eval.

`rules/keel.md` holds keel's rules, which every session loads beneath all four, with your own from `~/.keel/you` imported at its end.

## Layout

Each directory is created by the row that first puts something in it.

```
rules/       keel.md, keel's own rules
rails/       bin/ (keel, devproxy, harness-shim), settings.json and its hooks, lib/ (git-guard.py, config.py, sockrelay.mjs),
             shell/keel.zsh, treehouse/config.toml
method/      router.md, playbooks/, skills/ and agents/keel-agent.md, linked into ~/.keel
trust/       the contract, its hooks and skills
learning/    skills/keel-reflect, eval.sh, evals/<playbook>/ and their results
templates/   feature, bug and project templates, for keel template, and you/, the starter ~/.keel/you
docs/        status.md, the run schema; switch.md, the switch from harness; how each part works
tests/       run.sh for the logic, against a throwaway HOME
```

## Tests

```sh
tests/run.sh          # the logic, against throwaway repos, pools, repo configs and a stub Linear under a throwaway HOME; no Claude calls
tests/sessions.sh     # real Haiku sessions through the hooks and the router; needs keel's /login, run by hand
tests/linear-live.sh  # read-only checks against the real Linear workspaces; needs both API keys, kept out of CI
```

CI runs shellcheck, `tests/run.sh` and the eval check, `learning/evals/ci-check.sh`, on every pull request, from `.github/workflows/test.yml`.
`ci.yml` runs it on pull requests, where it reports as the check `ci / test`; `release.yml` runs it again on each push to `main`, then releases.

`main` changes only through a pull request whose `ci / test` check passed: no direct push, force-push or deletion, with repository admins able to bypass in an emergency.
The ruleset that enforces this is kept in `.github/rulesets/protect-main.json` and applied by hand, so a change to the file does nothing until it is applied:

```sh
# create it, once
gh api --method POST repos/anthonyb8/keel/rulesets --input .github/rulesets/protect-main.json
# update it after changing the file
id=$(gh api repos/anthonyb8/keel/rulesets --jq '.[] | select(.name == "Protect main") | .id')
gh api --method PUT "repos/anthonyb8/keel/rulesets/$id" --input .github/rulesets/protect-main.json
# compare the live ruleset with the file; no output means they match
diff <(gh api "repos/anthonyb8/keel/rulesets/$id" | jq -S '{name, target, enforcement, conditions, rules: (.rules | sort_by(.type)), bypass_actors}') \
     <(jq -S '.rules |= sort_by(.type)' .github/rulesets/protect-main.json)
```

Renaming the job in `ci.yml` or `test.yml` renames the check, so the ruleset's required check changes with it.

Run the suite from a directory outside any repository, with `TMPDIR` under `/var/tmp`, such as `mkdir -p /var/tmp/keel-run && cd /var/tmp/keel-run && TMPDIR=/var/tmp/keel-run ~/path/to/keel/tests/run.sh`.
Keep words such as "test" or "eval" out of that directory's name: the eval fixtures are built under it, and the suite checks that nothing they hold says what they are for.
Outside a repository, a test whose fixture failed to build has no checkout to run git against, and a full `/tmp` is the usual reason a fixture fails.
