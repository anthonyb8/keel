# Repo config

keel learns how to work in a repository from a config file in `~/.keel/you/repos/`, matched by the repository's origin URL.
Skills and scripts read the facts they need, such as the base branch, the checks or the stack, in one call to `keel config`.
The file holds facts and commands only; anything that takes judgment stays in the prose rules beside it.

keel itself reads it for the base (`keel base`, the branch trees are cut from and pull requests go into), the protected branches (`keel protected`, which git-guard and `keel ship` hold to), the merge method each target takes (`keel merge`), provisioning (`keel provision`), the checks (`keel verify-brief`), the stack (`keel stack` and `keel e2e`), the Linear team and key (`keel linear`), the commands after a push or a new pull request (`keel ship`), the merge queue (`keel queue` and `keel pr wait`), and the rules a session gets.
`/keel-babysit` also reads the review bot and the merge queue from it, so switching either vendor is an edit here.

## Where it lives and how it matches

Each file is `~/.keel/you/repos/<name>.toml`, one per group of repositories, usually one GitHub owner.
Its `match` key lists origin URL globs, such as `*github.com[/:]acme/*`, matched as Python's `fnmatch` matches, so `*` crosses `/`.
Files are read in name order, and the first whose `match` globs the origin URL wins.
A repository that needs something different gets its own file, named to sort before its group's.
A repository with no origin, or one no file matches, gets keel's defaults.

Every file is parsed and checked on every lookup, not only by `keel config check`.
An unknown key, a wrong type or a TOML error makes every lookup fail, naming the file, so a typo such as `[branchs]` can never silently drop a protected branch.
Every command that reads the config fails with it: git-guard refuses what it would check, and `keel ship` and `th` stop, rather than read the error as an unset value.

`keel init` copies `templates/you/repos/` into `~/.keel/you` when it has no `repos/` yet.
The copy holds `example.toml`, which documents every key and matches nothing, since its `match` is empty.

## Why it lives outside the repository

The config lives outside every tree, so a branch cannot loosen its own rules.
Every copy of a repository, whether the main checkout, a pool tree, a gate checkout or a second clone, reads the same file through its origin URL, with nothing in the repository and nothing registered.
`~/.keel/you` is a private git repository, so the config has a history, and syncing a machine is one push.

## Fields

Every key is optional except `match`.
A command is one string, run from the tree's top, and can use the placeholders `{base}`, `{pr}` and `{spec}`, and no other.

| Key | Type | Meaning |
|---|---|---|
| `match` | list of strings | origin URL globs; `[]` matches nothing |
| `rules` | string | the prose rules file, beside the config file, such as `acme.md` |
| `branches.base` | string | the branch trees are cut from and pull requests go into |
| `branches.protected` | list of strings | branches no session may move, beyond the base and the default branch |
| `branches.merge` | table | the merge method each target branch takes, `squash` or `commit` |
| `linear.team` | string | the Linear team issues are filed in |
| `linear.key` | string | the name of the environment variable holding the Linear API key, never the key |
| `checks.fast` | command | the quick check after each change |
| `checks.gate` | command | the full gate, run once the change is visible |
| `checks.select` | command | prints what a diff against `{base}` reaches |
| `provision.run` | command | prepares a freshly leased tree, after `keel provision` has archived any run its last lease left |
| `stack.run` | command | starts the tree's stack in the foreground; `keel stack up`'s arguments are added to it |
| `stack.url` | command | prints the URL the stack serves |
| `stack.ports` | command | prints the stack's ports, one `name port` per line |
| `stack.release` | command | frees what the stack keeps after it stops |
| `stack.reset` | command | added to `stack.run` on a tree's first up, after a branch switch and after a `reset_when` path changes, such as `--reset` |
| `stack.reset_when` | string | one git `:(glob)` pathspec for the paths whose change needs a reset, such as `supabase/migrations/**` |
| `stack.sign_in` | string | how to sign in, printed on its own line after the URL |
| `e2e.run` | command | runs the browser tests, or the one `{spec}`, in place of keel's Playwright container |
| `e2e.dir` | path | where the browser tests live |
| `e2e.name` | string | how a spec file is named |
| `e2e.login` | path | the file that signs a test in |
| `after.push` | command | runs after `keel ship` pushes to a branch with an open pull request, with `{pr}` |
| `after.pr` | command | runs after `keel ship pr` opens a pull request, with `{pr}` |
| `review.bot` | string | the login of the review bot whose threads and reviews `/keel-babysit` answers, such as `coderabbitai`; unset, it skips the review loop |
| `review.limit` | command | asks the review bot for its rate limit, with `{pr}`, such as `gh pr comment {pr} --body '@coderabbitai rate limit'`; unset, `/keel-babysit` never checks one |
| `merge.queue` | command | adds a pull request into the base to the merge queue, with `{pr}`, such as Mergify's `@mergifyio queue` comment; only `keel queue` runs it |
| `merge.queue_kind` | string | which queue `merge.queue` enters, so `keel pr wait` can read what it says: only `mergify`, the default when `merge.queue` is set |
| `merge.admit` | list of strings | the checks the merge queue admits a pull request on, such as `["Quick gate", "Code / docs / Linear linkage"]`; `keel pr wait --until ready` waits on these alone, else on every check |
| `repo.roles` | list of strings | the roles a change can be seen as |
| `repo.skills` | table | skill names in the repository's `.claude/skills/`, as lists keyed by the phase that loads them: `implement` (/keel-implement, /keel-audit-code, /keel-mockup) and `tests` (/keel-write-tests, /keel-audit-tests) |
| `repo.<name>` | path | any other key names a path in the repository, such as `testing` or `schema` |

`templates/you/repos/example.toml` sets every key, with a comment on each.

## Defaults

A repository no file matches, and every key a matched file leaves out, gets keel's defaults:

- `branches.base` is the default branch, from `origin/HEAD`.
  A base the file names that origin lacks also falls back to the default branch, since a group's base may be missing from one of its repositories.
- `branches.protected` always holds the base and the default branch, added to any list the file gives.
  A clone with no `origin/HEAD` cannot say which branch is the default, so `main` and `master` both count.
- `checks.fast` is `npm test` when `package.json` has a `test` script.
- `provision.run` is `npm ci` when the tree has a `package-lock.json`, skipped while the lockfile and Node are unchanged since the last install.
- No stack, no rules and no Linear team: `keel stack up` and `keel linear` fail saying what to add.
- No `e2e.run`: `keel e2e` runs Playwright in keel's container.

## Rules

A session in a repository whose config names `rules` gets that file, from `~/.keel/you/repos`, at its start and in every subagent, headed with the config file that names it.
They hold alongside keel's rules and win where the two disagree.
After them comes a short block of facts from the config, printing only what is set: the base, the protected branches, `checks.fast`, `stack.sign_in`, `e2e.run` and the `[repo]` paths.
With a broken config the session still starts, told why it has no rules.

## keel verify-brief

`keel verify-brief` hands a verifier the repository's own checks, run before its first turn.
It runs the contract's done check, then `checks.fast`, then `checks.select`, each from the tree's top.
`checks.fast` and `checks.select` get `{base}` filled in with `branches.base`, shell-quoted, and every check the brief runs gets two environment variables:

- `KEEL_BASE`, the base, as `branches.base` resolves it;
- `KEEL_MERGE_BASE`, `git merge-base HEAD origin/<base>`, or against the local base branch when origin has none, empty when neither shares history with HEAD; the brief prints which it used, or that there is none.

A check's command, exit and the last 40 lines of its output are printed as they are, and its result is cached by the code it ran on and the base and merge base it was given, so a second brief on the same commit reruns nothing.
A tree with uncommitted files is never cached.
A failing check is reported with its exit, never read as nothing to run.
Each check gets 180 seconds, so all three fit in one 600000 ms Bash call; one that runs past it reports exit 124, is not cached, and is left to the verifier.
`checks.gate` starts a stack, so the brief only names it, with `{base}` filled in, for the verifier to run once the change is visible.
The brief ends with which checks ran, each one's exit, and whether it ran now, was cached or timed out.

Which tests a diff reaches is the repository's call, made by its own commands, and keel adds no selection of its own.
A selector should fail safe to a full run when it cannot tell.

## keel stack and keel e2e

`keel stack up` runs `stack.run` from the tree's top, detached, adding its own arguments, and waits until the URL `stack.url` prints answers.
It prints that URL, then `stack.sign_in` as a line of its own, `sign in: ...`, when the config sets one.

With `stack.reset` set, `up` adds it to `stack.run` when the stack's database needs rebuilding, and says why on stderr:

- the tree has no record of an earlier `up`, as on its first one;
- the branch differs from the one the last `up` ran on;
- a file matching `stack.reset_when` changed since the last `up`: added, edited or deleted, committed or not, untracked included, ignored files left out.

Each `up` that starts the stack notes the branch, HEAD and a hash of the files `stack.reset_when` matches as it starts, and once the stack serves, whichever `up` sees it, that note becomes the record, `keel-stack/up` in the tree's git dir, so a start that never served records nothing and a file changed while the stack boots still counts as changed.
`keel stack release`, which every return of a tree to the pool runs, deletes it, so a tree leased again starts as new, though a pool tree keeps its git dir.
`keel stack down` keeps it.
An `up` that finds the stack already running starts nothing, and says so when a reset is due.
A caller that passes `stack.reset` itself, as `/keel-review` does, never gets it twice.
Without `stack.reset_when` only the first `up` and a branch switch reset, and without `stack.reset` nothing is ever added.

`stack.reset_when` is one git pathspec with `:(glob)` magic, matched against paths from the tree's top: `*` stays inside one directory, `**/` spans any number of them, and a trailing `/**` matches every file at any depth below, so `supabase/migrations/**` matches `supabase/migrations/0001_init.sql` and `supabase/migrations/seed/data.sql` alike.

`keel e2e [-e NAME=VALUE]... [spec]` runs `e2e.run` from the tree's top, with `{spec}` filled in with the spec shell-quoted, or with nothing when none is given, and each `NAME=VALUE` in its environment.
A spec given to an `e2e.run` with no `{spec}` fails rather than run every test.
Without `e2e.run` it runs a command, `npx playwright test` by default, in the Playwright image matching the tree's `@playwright/test`, on no network but the ports `stack.ports` names.
Either way it first checks that `stack.ports` names a port, so a stack is running.

A config keel cannot read fails `keel stack up` and `keel e2e` with its message, never read as no reset or no `e2e.run`; `keel stack release` warns and goes on, so a broken config never stops a tree's return.
A `stack.reset_when` git cannot match, such as a path outside the tree, fails `keel stack up` too.

## keel ship, keel merge, keel queue and keel pr

`keel ship push` and `keel ship pr` run the config's after-commands, so a step such as asking a review bot to look again is never left for the agent to remember.

- `after.push` runs after a push to a branch with an open pull request, once for each one open from it, with `{pr}` filled in with its number.
  `keel ship pr` on a branch whose pull request is already open is a push, so it runs `after.push`.
  A push to a branch with no open pull request runs nothing.
- `after.pr` runs after `keel ship pr` opens a pull request, with `{pr}` filled in with the new one's number, and `after.push` does not.

Both are read before anything is committed or pushed, so a config keel cannot read stops the ship before it pushes.
`{pr}` is shell-quoted, and the command goes to git-guard as it will run, then runs with `bash -c` from the tree's top, for up to 120 seconds.
`keel ship`'s facts carry each one under `after`: the command, the `on` hook, the `pr`, and its `exit` and the last 40 lines of its `output`.
An after-command that fails is reported there and leaves the push and the pull request as they are, and `keel ship` still succeeds.
One git-guard refuses is not run, and is reported with git-guard's reason as `refused`.
Inside a contracted run they run only when the contract grants `pr`; in any other contracted run none runs, and each is reported as `skipped`.
In a run granting `pr`, a draft pull request open from the branch into the base stops `keel ship push` and `keel ship pr` with exit 2 before anything is committed or pushed, since a run cannot mark it ready.
The ask to push or open the pull request covers its after-commands.

`keel ship pr` makes the pull request name every issue of the branch, so Linear's GitHub integration moves each with it: the issues of the run holding the tree, then each id of `linear.team` that starts a commit headline since `origin/<base>`.
An id counts as named only after one of Linear's magic words, such as `Fixes`, `Closes`, `Part of` or `Ref`, in any case, alone or heading a list such as `Fixes ANB-1, ANB-2 and ANB-3`; a bare mention does not.
When it opens a pull request, it adds one line, `Fixes` and the ids the body does not name, after a blank line at the end of a copy of the body, leaves the agent's file as it is, and lists them under `fixes`.
It never edits an open pull request's body: after a push to a branch with one, it lists the ids that body does not name under `unlinked`, and adds nothing when gh cannot read the pull request.
Without `linear.team`, only the run's issues count.

`keel merge <squash|commit>` reads `branches.merge` for the pull request's base, and when it names the other method, exits 2 saying which the base takes, such as `staging takes a merge commit: keel merge commit`.
`squash` is a squash and `commit` a merge commit; a base with no entry takes either.
Inside a contracted run it needs the `merge` grant and an unchanged contract, else exits 2 before asking GitHub anything, and with it exits 2 unless the pull request is verified at its head, as `keel queue` checks it.

`keel queue [n]` adds pull request `n`, else the current branch's, to the merge queue `merge.queue` names, for a repository whose queue is entered by a command, such as Mergify's; GitHub's own merge queue is `keel merge`'s, which reports a queued PR as `queued`.
Without `merge.queue` it exits 2 saying the repository names no merge queue, before asking GitHub anything.
It exits 2 with the reason, posting nothing, unless the pull request is open, not a draft, and into the base, and is verified at its head: local HEAD is the PR's head, `keel verdict` passes for it, and the head has not moved when it is read again just before posting.
Inside a contracted run it also needs the `queue` grant.
`{pr}` is shell-quoted, and the command goes to git-guard marked as `keel queue`'s own, then runs once with `bash -c` from the tree's top, for up to 120 seconds.
Its facts carry the PR, the queue's checks as `gh pr checks` reports them, never waited on, and the `command`, its `exit` and the last 40 lines of its `output`.
Exit 0 is `result: "requested"`: the command was posted, not proof the queue took the PR.
A command that fails exits 1 as `failed`, and one git-guard refuses exits 1 as `refused`, each with its reason, and neither is retried.
git-guard refuses any other gh call that posts to the queue's bot; `docs/status.md` says how.

`keel pr wait [n]` waits on pull request `n`, else the current branch's, looking every `--every` (default 60s) for up to `--for` (default 8m), until what `--until` names: `merged`, the default, or `ready`.
A `--for` longer than the done check's timeout, `KEEL_DONE_TIMEOUT` (default 600s), is refused, and `--for 0` looks once, the form a contract's done check takes.

With `--until merged` it reads the queue `merge.queue_kind` names, `mergify` when it is unset.
A kind keel has no reader for exits 2 at once, saying `keel cannot read a <kind> queue yet`: another vendor's queue needs a reader added to `keel pr wait` before its kind can be named.
It exits 0 only once GitHub says the pull request is merged, and 1 at once when it is closed unmerged or Mergify's payload comment says it left the queue, printing Mergify's `state`, whole `dequeue_reason`, `queued_at` and `left_at`.
A dequeue counts only when its `left_at` is later than the newest comment asking for a queue: one starting `@mergifyio queue` or `@mergifyio requeue`, in any case, or one equal to the `--body` that `merge.queue` posts, so an earlier attempt's dequeue is ignored once the pull request is queued again.
Only comments by `mergify` are read, between its `-*- Mergify Payload -*-` markers, and a payload that does not parse or a state it does not know means keep waiting.
With no pull request it exits 2 with why; when the time runs out it exits 3 with what the queue last said, its `state` and `required_conditions`, or that the pull request is not in a queue.

With `--until ready` it exits 0 once the pull request is open, not a draft, and its checks passed, as `gh pr checks` reports them: with `merge.admit` set, every check it names passed, whatever any other check says; without it, every check passed or was skipped, as `keel merge` counts them, and at least one was reported.
A merged pull request also exits 0, as past ready.
A counted check that failed or was cancelled exits 1 at once, listing it under `failing`, so the agent fixes it rather than waits; a pull request closed unmerged exits 1 too.
With no pull request it exits 2; when the time runs out it exits 3, saying which checks have not passed yet, under `pending` and, for a `merge.admit` check not reported at all, `missing`, or that the pull request is a draft.

`keel pr threads [n]` prints, as JSON, every unresolved review thread on the pull request that is not outdated, with its node `id`, the `author`, `path` and `line` (null on a file-level thread), body and `url` of its first comment, and the `commit` its review was made on, and each reviewer's latest review with a non-empty body, raw, with its `state` and `commit`.
It reads them through `gh api graphql` a page at a time, so no thread is dropped unsaid.

## keel config

`keel config [key] [--json] [--sources] [dir]` prints the config for the repository at `dir`, the current directory by default, as keel will use it.
With no key it prints every value as `key = value`.
A dotted key, such as `e2e.run` or `branches.merge.staging`, prints one value: a string as it is, a list one item per line, and a table as `key = value` lines with full dotted keys.
A key that is unset prints nothing, and a key that cannot exist fails.
`--json` prints the value as JSON, `null` when it is unset.
`--sources` names where each value came from, the config file's path or `default`, after it on its line, or with `--json` as `{"value": ..., "sources": {key: source}}`.

`keel config check [file]` checks a config file, else the one the current repository matches, against the current tree.
It fails, naming the key, on an unknown key, a wrong type, a path-typed key or `rules` naming a file that does not exist, a `repo.skills` name missing from `.claude/skills/`, a command running `npm run <script>`, `npm test` or `npm start` that `package.json` does not have, and an unknown placeholder.
