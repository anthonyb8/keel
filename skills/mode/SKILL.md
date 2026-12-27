---
name: mode
description: Work a task through one of keel's playbooks - restate the goal, match a playbook, and follow its steps in the open - or pick up an issue or a project to build.
argument-hint: "<task> | ABC-123 | #12 | \"Project name\""
disable-model-invocation: true
---

# keel mode

The text after `/keel:mode` is a task, matched afresh even if the session already routed an earlier one; with none, it is the task the conversation is on.
It goes through a playbook, so its steps are visible and a skipped one shows why.
Playbooks live in `${CLAUDE_PLUGIN_ROOT}/playbooks/`; `README.md` there is the index.

For that task, and each new one the user gives you after it:

1. **Restate it.** In your first reply, say the goal in one sentence and the smallest change you expect to meet it. Do not wait for confirmation.
2. **Match it.** Read the index and pick the playbook whose trigger fits the task. Name it: "Playbook: issue". If none fits, say "no playbook fits", work as the rules alone describe, and end your report with one line naming the task's shape, so a playbook can be written for it later.
3. **Open the todo list.** Read the matched playbook, then open the todo list with its steps as the first items, copied word for word: do not reword a step or fit it to the task, even where it says "it". The task's specifics go in your own items, added after the playbook's steps, never in place of them.
4. **Record the run.** Start a run with `keel run start --playbook <name> --goal "<the goal>"`, which records the playbook's steps itself and opens step 1. Move it on with the todo list: `keel run step <n> doing`, then `done --next` or `skip <code> "<note>" --next`, which also starts the step after, or either without `--next` on the last step; end it with `keel run stop done`, or `stopped` or `failed` with `--note`. "No playbook fits" starts no run. If `keel status --json .` already shows a paused run in this tree, continue it rather than start another: moving its next step to `doing` resumes it.
   A run started with an approved contract (`--contract`) is held to its done check by the Stop hook. In it, decide what you would otherwise ask, log it with `keel run decide "<decision>" --why <text> --evidence <ref> --attention`, and carry on, except for data deletion, anything leaving the machine beyond the contract's grants, and protected branches, which you still ask about.
5. **Skip visibly.** A step that does not apply stays on the list, marked done as `skip: <code>: <note>`. Never drop one silently.
   The code is one of: `not-applicable`, the step does not apply to this task; `already-done`, its work was done earlier, in this session or another; `user-said`, the user said to skip it; `blocked`, it cannot run here, such as no browser tests in the repository.
6. **Re-match** when the user says "new task", when `/keel:mode` is invoked, or when the work turns into a different kind of task, such as an investigation that becomes a fix.

Skip routing only for a one-line edit the user has fully specified, such as "rename x to y in foo.ts": just do it.
A question about this conversation, or a follow-up inside a task already routed, is not a new task.

Before writing or judging code, read `${CLAUDE_PLUGIN_ROOT}/rules/principles.md` once and hold to it, under the repository's own rules.

Reading, searching and answering questions run in place.
Before changing files, take a worktree with `EnterWorktree`, unless the user wants the work done where they are.

Delegated work runs in a `keel:agent` with a brief naming the playbook step it carries out. Review what it returns before relying on it.

## An issue or a project

An issue's ID, such as `ABC-123`, or a GitHub issue's number or URL, such as `#12`, is matched already: run the `issue` playbook, `${CLAUDE_PLUGIN_ROOT}/playbooks/issue.md`, for it, by the steps above.

A bug is the exception: when `keel linear get <ID>` or `gh issue view <n>` shows a description filed from `keel template bug`, with its `## Symptom` heading, or the issue is labelled a bug, run the `bug-fix` playbook, `${CLAUDE_PLUGIN_ROOT}/playbooks/bug-fix.md`, for it the same way.

For a project's name or code, such as `P-ANB-12`, or a GitHub milestone, run the `project` playbook, `${CLAUDE_PLUGIN_ROOT}/playbooks/project.md`, for it the same way.
