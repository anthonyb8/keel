# keel rules

These hold in every repository.
The user's own `CLAUDE.md` adds to them, and wins where the two disagree.
A repository's rules, named by its repo config in `~/.keel/you/repos` and injected at session start, add to both and win where they disagree.

## Issues

- Write an issue with `/keel:spec`, from `keel template feature`, or `keel template bug` for something broken, and a build too big for one PR from `keel template project`.
  Build one with `/keel:mode`, which runs the issue playbook, or the bug-fix playbook for a bug.
- The facts injected at session start say where this repository's issues live.
  In Linear, `keel linear` reads, searches, files, updates and comments on them over Linear's API; run it before saying Linear cannot be reached.
- On GitHub, an issue ID is a number, such as `#12`, and keel's files, which name `keel linear` commands, mean these in their place:
  - `keel issue begin`: `gh issue view <n> --json number,title,body,state,labels,comments,url`. Go on when it is open, stop when it is closed, and ask when its text names an open blocker. Its branch is `fix/<n>-<slug>` for a bug, else `feature/<n>-<slug>`.
  - `keel linear get`, `search`, `create` and `comment`: `gh issue view`, `gh issue list --search`, `gh issue create` and `gh issue comment`, the last two only on the user's yes.
  - A project: the parent issue, or milestone, that lists its issues in order.
  - Moving an issue's state, assignee or priority: skip it.
  - A PR closes its issue with `Fixes #<n>` in its body.
- With no issue at all, the user's own description is the issue: work from it, and skip the steps that read or update one.

## Running things

- Stop every long-running process you started before you finish, by its PID, never a broad `pkill`.
  Leave up only what the user asked for and the tree's stack.
- When a task needs the app running and the repo config names a stack, bring it up with `keel stack up` from the worktree, and end the report with its URL and how to sign in.
  With no stack in the config, start it the way the repository documents.

## Agents

- When a keel agent stops because its model cannot be used, start it once more with `model` set to the one this session runs on, and tell the user which model failed and what ran instead.
  It is never a failed verifier round.

## Git

- Commit, push, open a PR, merge or post a review when the user asks for it, invokes the skill that does it, or approved a run contract whose grants cover it.
  An ask covers what it names: an ask to commit is not an ask to push.
- The base is the repo config's, else the default branch: `keel base` prints it. The base, the default branch and any branch the repo config lists are protected: `keel protected` prints them.
- Commit on a feature branch, never a protected one, adding exactly the files touched, in the repository's own commit style and the user's `VOICE.md`.
- Merge, rebase, cherry-pick and revert on a feature branch only; the `git-guard` hook refuses them on a protected one.
- Never force-push a shared branch, push to a protected one, or delete a remote branch unasked.
- Reset, restore, clean, stash, switching the branch of the user's checkout, deleting a branch, tags and git config are the user's: run one only when they ask for it.
- Before a push that changes behaviour, run `/keel:verify`: a fresh verifier that runs the change. Push once `keel verdict` passes, unless the user skips it, and say so when they do.
- Merge a PR through `/keel:ship merge`, and queue one through `keel queue`, once its checks pass, and never with `--admin` or `--auto`.
- Never close, approve or retarget a PR unless the user asks.
- Invoking `/keel:babysit merge` is the user's ask, for this branch's PR only, for the commits, verified pushes, one ready PR, comments to the review bot and the merge or queue entry its contract grants; `/keel:babysit hold`, or `/keel:babysit` alone, is the same less the merge.
  Its fixed contracts are the only ones started without the user's approval.

## Worktrees

- A worktree comes from `EnterWorktree`, named for its branch; run `keel provision` in a new one before using it.
- One session per tree: two in one tree overwrite each other's uncommitted files.
  Stop on sight of changes that are not yours rather than working around them.

## Opinions and voice

`keel init` makes both files, for the user to fill in.

- When a technical decision would benefit from the user's viewpoint, read `~/.keel/you/OPINIONS.md` first.
- Before writing anything in the user's name, such as a commit, PR, issue or review comment, read `~/.keel/you/VOICE.md`.
