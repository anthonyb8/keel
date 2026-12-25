---
name: ship
description: Commit, verify, push and open a pull request for the current branch, or merge one with the method the user names. Use when the user invokes /keel:ship or asks to commit, push, open a PR or merge one, when /keel:mode on a project reaches an issue's commit or the final PR, or when an approved contract grants the step.
argument-hint: "[commit | push | pr] [skip-verify] | merge <squash|commit> [PR number]"
---

# Ship the current branch

Running this skill is not itself an ask.
Run it only for an ask the Git rules already accept: the user invoking `/keel:ship`, the user asking in their message ("commit this", "push it", "open the PR"), `/keel:mode` on a project, or a contract's grants.
It covers exactly the steps that ask names, once each:

| Invocation | Steps |
|---|---|
| `/keel:ship commit` | check, commit |
| `/keel:ship push` | check, commit, verify, push |
| `/keel:ship` or `/keel:ship pr` | check, commit, verify, push, open the PR |
| `/keel:ship merge` | merge the PR: follow `${CLAUDE_PLUGIN_ROOT}/skills/ship/merge.md` alone, none of the steps below |

It covers this one run.
The next change needs its own ask.
`skip-verify` after the step, or the user saying to skip verifying in the same ask, drops the verify step for this run only.

Read `~/.keel/you/VOICE.md` before writing the commit message or the PR body.

`keel ship` does the fixed steps: it refuses a protected branch, commits exactly the files named, gates a push on `keel verdict` passing for HEAD, pushes to the branch's own name, opens the PR into the base, and runs the repo config's `after.push` or `after.pr`, such as asking a review bot to look again, each git and gh command checked by git-guard first.
Never run an after-command yourself, such as commenting on the PR: `keel ship` has run it, or says under `after` why not.
It exits 0 with what it did, 2 with a reason and the facts when it hands the step back, or 1 when something broke.
Your part is the message, the body, the checks and `/keel:verify`.

## 1. Check

Run `checks.fast` from `keel config --json` and the checks the repository's own `CLAUDE.md` requires before finishing, unless they already passed on the current state of the tree.
With `checks.fast` empty, the `CLAUDE.md`'s checks are the whole list.
Stop on a failure and report it.

## 2. Commit

Write the message to a file under the job's temp directory: a headline prefixed with the issue ID from the branch name where the project uses one, or with the issue being built in a project build, then a body of two or three sentences on why, in VOICE.md's style.
Then `keel ship commit --files <every file this work touched> --message <file>`, naming each file, never a directory.
For `/keel:ship push` or `/keel:ship pr`, give the same `--files` and `--message` to that call instead, as step 3 says; with nothing left to commit, call it without them.

## 3. Verify and push

Every push is verified, in every repository, unless the user skipped it for this run, or the commits being pushed change only descriptive docs, such as a README or files under `docs/`, with nothing a verifier could run.
Rules, skills, playbooks and prompts change behaviour: they are verified.

Call `keel ship push`, or `keel ship pr` for a PR, with `--files` and `--message` when the push should carry a commit; it commits first.
Without a passing verdict for HEAD it exits 2 having pushed nothing: run `/keel:verify` on what it committed, then call it again without `--files`.
A skip is `--skip-verify "<why>"`, which the output names; a contracted run cannot skip.

## 4. Open the PR

Fill the project's PR template as VOICE.md describes, adding nothing to it, and write it to a file under the job's temp directory; in a project build, the title names the project and the body names every issue the branch built, each with its commit.
`keel ship pr --title "<headline>" --body <file>` pushes and opens it, as a draft in a contracted run unless its contract grants `pr`.
It adds a `Fixes` line itself for each issue of the run or the branch's commits the body does not link, and lists them under `fixes`.
When the branch already has an open PR into the base it pushes and prints that PR's URL, and editing its title or body is a separate ask.
When a push lists issues under `unlinked`, tell the user the open PR does not link them yet and offer the edit; do not make it.
Opening a PR is no ask to merge it: never merge, approve or retarget it here, and leave labels and reviewers alone.

## 5. Report

The commit SHA, the verdict or the skip as `keel ship` printed it, the PR URL, and each after-command under `after` with its exit, or why it was refused or skipped.
Leave the issue tracker's state alone: moving an issue past In Progress is the user's call.
