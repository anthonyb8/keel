---
name: pickup
description: Pick up an issue and carry it from audit to a change ready to ship, through keel's issue playbook or, for a bug, the bug-fix playbook, or a project and build its issues in order on one branch, through the project playbook. Use when given an issue like ABC-123 or a project's name to work on, implement or fix, or when beginning a session on a branch whose name carries an issue ID.
argument-hint: "ABC-123 | \"Project name\""
---

# Pick up an issue

Run the `issue` playbook, `${CLAUDE_PLUGIN_ROOT}/method/playbooks/issue.md`, for the ID given, as the router describes: restate the goal, name the playbook, and open the todo list with its steps word for word.

A bug is the exception: when `keel linear get <ID>` shows a description filed from `keel template bug`, with its `## Symptom` heading, run the `bug-fix` playbook, `${CLAUDE_PLUGIN_ROOT}/method/playbooks/bug-fix.md`, for it the same way.

A GitHub issue's number or URL, such as `#12`, is an issue ID too.

Any other argument that is not exactly an issue ID, the whole of it matching `[A-Za-z]+-[0-9]+`, is a project's name or code, such as `P-ANB-12`: run the `project` playbook, `${CLAUDE_PLUGIN_ROOT}/method/playbooks/project.md`, for it the same way.
