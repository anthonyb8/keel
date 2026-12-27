# keel

A Claude Code plugin that picks a playbook for the task, and makes the agent prove its work.

```
/plugin marketplace add anthonyb8/keel
/plugin install keel@keel
```

It needs `git`, `gh`, `jq` and Python 3.11 or newer.
Then `/keel:setup` checks for them and writes your rules, voice and repo config with you.

## Use it

```
/keel:mode the cart crashes when it is empty
/keel:mode #12
/keel:mode ABC-123
```

`/keel:mode` restates the goal, picks a playbook and follows its steps in the open.
It stops with the change ready, and `/keel:ship` commits, verifies, pushes and opens the PR when you ask.
When you are stuck, `/keel:help` with a question answers for your machine and repository, and gives you one thing to type next.
Without `/keel:mode`, a session has only keel's rules, git-guard and the skills you call, so other plugins work beside it.

What holds the agent to it:

- **git-guard** refuses a merge, rebase or revert that would move a protected branch.
- **A fresh verifier** runs the change before a push, and the session that wrote the change cannot record its own pass.
- **Contracts** keep an unattended run going until its check passes, it gives up in writing, or its time runs out.
- **Run records** say what was done, skipped and decided, so another session can pick the work up.

Issues come from Linear when a repo config names a team, else from GitHub or your own description.
Worktrees come from [treehouse](https://github.com/kunchenguid/treehouse)'s pool when it is installed, else from plain `git worktree`.
`~/.keel/you`, which `/keel:setup` makes, holds your own rules, voice, opinions, [repo configs](docs/config.md) and [the model for each kind of agent](docs/models.md).

## Bosun

`keel auto on bosun`, run in a repository, watches its Linear team or GitHub issues from a machine that stays on.
Each new issue gets a read-only look from Claude, and you get the verdict: what it is, the likely cause, duplicates and what to do next.
With `--fix`, a bug it is sure of also gets a draft PR, with a test that failed before the fix.
[docs/auto.md](docs/auto.md) has its settings and limits.

## Layout

```
skills/      /keel:mode, and the skills its playbooks use
playbooks/   the steps for each kind of task
agents/      keel:agent, which carries out a step, keel:verifier, which runs the change, keel:auditor and keel:comments, which judge its code, tests and comments, and keel:search, which finds things
automations/ what keel auto runs on new issues: Bosun
hooks/       what holds a session to them, run by the keel command
bin/ lib/    the keel command and its scripts
rules/       what every session is told, and the principles its code is held to
templates/   issues, contracts and the starter ~/.keel/you
extras/      optional: keel and th for your shell, treehouse's config, a permission list
docs/        how each part works, starting with how-it-works.md
dev/ tests/  evals of the playbooks, a compare with pstack, and the test suite
upstream/    pstack's files keel borrows from, untouched
```

## From pstack

keel's bug-fix, refactoring and performance playbooks, its principles, its comments agent and Bosun are adapted from [pstack](https://github.com/cursor/plugins/tree/main/pstack) by Lauren Tan, under its [MIT license](upstream/pstack/LICENSE).
The originals are in `upstream/pstack/`, untouched, and `dev/pstack.sh` shows what has changed there since.

## Tests

```sh
tests/run.sh          # the logic, against throwaway repos, pools, repo configs and a stub Linear under a throwaway HOME; no Claude calls
tests/sessions.sh     # real Haiku sessions through the hooks and /keel:mode; needs your Claude login, run by hand
tests/linear-live.sh  # read-only checks against the real Linear workspaces; needs both API keys, kept out of CI
```

CI runs shellcheck and `tests/run.sh` on every pull request, from `.github/workflows/test.yml`, through `ci.yml`, where it reports as the check `ci / test`.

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
