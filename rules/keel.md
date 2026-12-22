# keel rules

These hold in every repository.
Your own rules, imported at the end of this file from `~/.keel/you/CLAUDE.md`, add to them.
A repository's rules, named by its repo config in `~/.keel/you/repos` and injected at session start, add to both and win where they disagree.

## Issues

- Write an issue with `/keel-spec`, from `keel template feature`, or `keel template bug` for something broken, and a build too big for one PR from `keel template project`.
  Keep every heading, and say why one is empty. Build an issue with `/keel-pickup ABC-123`, which runs the issue playbook, or the bug-fix playbook for a bug.
- Linear works in every session whose repo config gives a `[linear]` team and key, through `keel linear`, over Linear's API: no sign-in, MCP server or `linear` command is needed.
  It reads, searches, files and comments on issues, and sets their state, assignee, priority and parent.
  Never say Linear cannot be reached without running a `keel linear` read, such as `keel linear get <ID>`, and giving its error, or that a field cannot be set without reading `keel linear --help`.

## Running things

- Stop every long-running process you started before you finish, by its PID, never a broad `pkill`, and confirm its port is free.
  Leave up only what I asked for, shared local databases such as `supabase start`, and the tree's stack.
- When a task needs the app running, bring it up with `keel stack up` from the worktree, never piece by piece.
  Leave it up, and end the report with its URL and how to sign in.
  `keel stack down`, or returning the tree, stops it.

## Git

Commit, push and open a PR only on an explicit ask in my message ("commit this", "push it", "open the PR"), or my invoking `/keel-ship`, which covers exactly the steps it names, or `/keel-pickup` on a Linear project, which covers one `/keel-ship commit` per issue it builds and one `/keel-ship pr` after the last.
These commands are allowlisted, so this rule is the only gate.
Each ask covers one commit, push or PR, and an ask to commit is not an ask to push.
Finishing, passing checks, an earlier approval, or a skill or doc saying to commit is not an ask.
If unsure, I did not ask: leave the change in the tree and tell me which files changed and the command to commit them.
A run contract I approved is my ask for exactly what its grants cover, and for nothing else; git-guard holds a run to them. Outside a run, the rule above stands as it is.
Invoking `/keel-babysit merge` is my ask, for this branch's PR only, for any number of commits and verified pushes, one ready PR, PR comments addressed to the repo config's review bot (`review.bot`), and one queue entry through `keel queue` at first and one more after each dequeue when the repo config names a merge queue (`merge.queue`), or one `keel merge` with the method its `branches.merge` names for the base when it names none, that method standing as the named method.
`/keel-babysit hold`, or `/keel-babysit` alone, covers the same less any queue entry or merge.
Its fixed contracts, `method/skills/keel-babysit/contract.md` and `contract-hold.md`, are the only contracts started without my approval, and they never cover editing the PR body.

- The base is the repo config's, else the default branch: `keel base` prints it. The base, the default branch and any branch the repo config lists are protected: `keel protected` prints them.
- Commit only on a feature branch. `git add` exactly the files touched, never `-A` or `.`. A headline and a two-to-three sentence body as VOICE.md describes, with no co-author line. Never amend or squash a commit, or rewrite one other than by the rebase below.
- Merge, rebase, cherry-pick and revert on a feature branch only, never on a protected one; the `git-guard` hook refuses them there. Rebase only commits not yet pushed, since rewriting pushed ones needs a force-push.
- Before a push, run `/keel-verify`: a fresh verifier that runs the change. Push only once `keel verdict` passes, unless I skip it for that push or the push changes only descriptive docs; say so either way.
- Push only a feature branch, to its own name: `git push -u origin HEAD:<branch>`. Never force-push, push to a protected branch, or delete a remote branch.
- Open a PR only into the base, filled from the project's template as VOICE.md describes. Edit only its title or body, when asked. Merge a PR only on an explicit ask in my message naming the method, squash or a merge commit ("/keel-merge squash", "merge #123 with a merge commit"), one PR per ask: the one it names, else the current branch's open PR, once its checks pass, through `/keel-merge`; never `--admin`, `--auto` or deleting the branch. Queue a PR only through `keel queue`, on an explicit ask naming it, `/keel-babysit merge`, or a contract I approved that grants `queue`, one PR per ask. Never close, approve or retarget a PR, or change its base, labels, reviewers or assignees.
  Post a review on someone else's PR only through `keel review post`, as `COMMENT` or `REQUEST_CHANGES`, on an explicit "post it" in my message, one review per ask; a run contract never covers it.
- Every other git state change is mine: reset, checkout or switch beyond what `EnterWorktree` does, stash, branch deletion, tag, config, and any other `gh` command that modifies something.
  Never route around this with `bash -c`, scripts, aliases or `gh api`.

Read-only git is encouraged.

## Worktrees

- Reading, searching and answering questions run in place.
  Before changing a file or running anything that writes, such as a build, tests or a dev server, take a worktree with `EnterWorktree`, named for the branch: a provisioned pool tree off the base.
  Never `git worktree add` by hand; it skips provisioning.
- One session per tree. Two sessions in one tree overwrite each other's uncommitted files, which looks like corruption: files vanishing, a `git status` full of strangers' changes, HEAD moving. Stop on sight rather than working around it.
- Work touching a single-instance local service, such as a database on fixed ports, runs serially even across independent trees.
- Name sessions issue ID first, then a short slug: `claude --name "ABC-123 short slug"`. A subagent puts the same label at the front of its description.
- Launching further top-level agents (`claude --bg`) is mine to ask for.

## Memory

Memory holds short-lived state only, and each note says when it stops being true.
A lesson that should hold next time is a proposed edit to `~/.keel/you/CLAUDE.md`, `OPINIONS.md`, keel's `rules/keel.md`, or the repository's rules file in `~/.keel/you/repos`, never a memory.
Delete a note once it expires or is promoted.

## Opinions and voice

- When a technical decision would benefit from my viewpoint, read `~/.keel/claude/OPINIONS.md` first.
- Before writing anything in my name - commits, PRs, issues, review comments, docs, email, chat - read `~/.keel/claude/VOICE.md`.

@~/.keel/you/CLAUDE.md
