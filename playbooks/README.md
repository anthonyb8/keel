# Playbooks

The router reads this index to match a task, then reads only the matched playbook.

| Playbook | Use when the task is |
|---|---|
| [issue](issue.md) | an issue to build, such as "pick up ABC-123" or `/keel:mode ABC-123`, unless it was filed from the `bug` template |
| [project](project.md) | a project whose issues to build in order on one branch, such as `/keel:mode "Project name"` |
| [bug-fix](bug-fix.md) | something broken to fix, reported in words, a stack trace or a failing check, with or without an issue, including `/keel:mode ABC-123` on an issue filed from the `bug` template |
| [refactoring](refactoring.md) | code that works to restructure without changing what it does, such as "split this module", "clean up the cart code" or "rename this API everywhere" |
| [performance](performance.md) | something slow, heavy or costly to make measurably better, such as "the export takes 40 seconds" or "cut the page's memory" |
| [investigation](investigation.md) | a question to answer about the code, its history or a choice between options, with nothing to change yet |
| [babysit-pr](babysit-pr.md) | your own open pull request to get green or merge-ready, such as "get #123 green" or "answer the review on #123", or this branch's PR to carry through review to ready with `/keel:babysit`, or to merged with `/keel:babysit merge` |
| [review-pr](review-pr.md) | someone else's pull request to review, such as "review #123" or `/keel:review 123` |
| [pause](pause.md) | stopping mid-task so another session can resume, such as "pause here" or a handoff request |
| [autonomous-run](autonomous-run.md) | work the user wants done unattended, such as "do this overnight" or "run this on your own and open a draft PR" |
| [pickup](pickup.md) | resuming another session's work in this tree, such as "pick up where the last session stopped" |

## Format

A playbook is a Markdown file named for the playbook, with a one-line purpose and numbered steps.
Each step is one line the router copies word for word into the todo list, so it reads as an instruction on its own.
The steps under `## Steps` are grouped by stage under `### Understanding`, `### Building`, `### Checking` and `### Shipping` headings, each at most once and in that order, and a playbook leaves out a stage it has none of.
Step numbers keep counting across the headings, and `keel run start` records each step's stage from the heading above it.
A step that runs a skill names it, such as `/keel:audit-issue`.
A step that stops for the user ends with **(stop)**, and says what the user is asked for.
The playbook ends with what the final reply holds.
