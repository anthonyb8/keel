# issue

Carry an issue from audit to a change ready to ship, stopping for the user's answers to the audit, for approval of the mockup when it changes UI, and again before `/keel:ship`.
Each step runs its skill by reading `${CLAUDE_PLUGIN_ROOT}/skills/<name>/SKILL.md` and following it in place.
When the conversation already holds a step's output for this issue, start after it.

## Steps

### Understanding

1. Resolve the ID and check its state with `keel issue begin [ID]`, passing the argument when there is one; never guess or search for an ID it could not find.
2. Act on its result: go on at `go`, which has moved it to In Progress and assigned it to the user; stop at `stop`; at `ask` put its reason to the user, and once they say to go on, run `keel linear update <ID> --state "In Progress" --assignee me`; when it exits 1, as when Linear is unreachable, say so and go on from what the user gave you about the issue, asking only when that is nothing.
3. Open its tree with `EnterWorktree name=<branch>`, unless the session is already in a tree on that branch, and name the session `ABC-123 short slug`.
4. Audit it with `/keel:audit-issue` and stop for the answers to its open decisions **(stop)**.
5. Mock up a UI change with `/keel:mockup` and stop for approval of the design **(stop)**; skip it when the issue changes no UI.

### Building

6. Build it with `/keel:implement`.
7. Write its tests with `/keel:write-tests`, and its journey test with `/keel:e2e` when it changes what a user sees.

### Shipping

8. Stop before shipping, with everything uncommitted; shipping is `/keel:ship`, on the user's ask **(stop)**.

Step 6 starts only once the user has answered step 4's decisions, and approved step 5's mockup when there is one; the session that audited the issue then builds it itself, so those answers stay in its context.
`/keel:audit-code` and `/keel:audit-tests` are there for a change large enough that a second look pays; they are not steps, and `/keel:verify` checks the finished work before any push.

Inside a project build, run by the `project` playbook, step 3 is already done in the project's tree, step 4 is already done when the issue's comments hold its answered audit decisions, and step 8 runs `/keel:ship commit` instead of stopping, or `/keel:ship pr` for the project's last issue, with a PR titled for the project whose body names every issue the branch built.

Under a contract that grants them, go on instead of stopping before `/keel:ship`: `/keel:verify` until it passes, then commit, push and open a draft PR as the grants allow, as the autonomous-run playbook does; three failed rounds stop the run instead, as `/keel:verify` says.

## Reply

What was built against which mockup, the tests added, the journey tests with their screenshots, what was not verified, and the app's URL and sign-in when the stack is up.
Past In Progress the issue's status follows the PR: never move it forward on a verifier's pass or a finished task alone, and never backwards unasked.
