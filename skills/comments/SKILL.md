---
name: comments
description: Cut the comments a change does not need and fix the code they were excusing - judged by a fresh agent that did not write them. Use when asked to clean up, review or remove comments, or when a skill or playbook step calls for it before /keel:verify.
argument-hint: "[diff | path]"
---

# Cut the comments

A comment that repeats the code costs every reader, and one that excuses the code hides something to fix.
Adapted from [pstack](https://github.com/cursor/plugins/tree/main/pstack)'s `no-comments`.

## 1. Have them judged

Spawn a fresh `keel:comments` agent with the tree's path and the scope: the path the user gave, else the diff against the base (`keel base`, else the default branch), uncommitted files included.
Give it no account of why any comment is there: its fresh view is the point.
With no comment added or changed in the scope, say so and stop.

## 2. Act on its list

Read the code at each line before acting on it.

- **GO**: delete it. Put one back only when it meets one of the reasons in `${CLAUDE_PLUGIN_ROOT}/agents/comments.md` and you can show that it does; that you wrote it for a reason is not one.
- **FIX**: make the smallest change to the code that leaves nothing to explain, such as a rename or a dead path deleted, then delete the comment. A guard or workaround is fixed at its cause.
  When the fix reaches outside the scope, or changes behaviour the task does not cover, leave the code, keep the comment to one plain line, and report it as open.
- **A comment that guards something**, such as `do not remove` or `talk to X first`, whose claim is true: a test, type or lint that enforces it is better. Offer the cheapest, and leave the comment until the user says yes.

Change nothing else, and in files outside the diff only when the user named them.

## 3. Check

Run the fast check, `checks.fast` in `keel config --json`, and the tests for whatever code a **FIX** touched.

## 4. Report

How many comments were judged, deleted and kept; each fix at `path:line`; each one put back, with its reason; and what is still open.
Do not commit.
