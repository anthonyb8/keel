# bug-fix

Fix a bug at its root, proven by a reproduction that fails before the fix and passes after it on the surface the user hit.

## Steps

### Understanding

1. Reproduce it yourself, end to end, the way a user hits it, on the same surface; ask the user only with a stated reason the surface cannot be reached, after driving it as far as it goes.
2. Narrow the cause by ruling hypotheses out with runtime evidence, never by guessing.

### Building

3. Fix it at the root, where the system first went wrong; a guard counts as a fix only when the state it handles is legitimate.

### Checking

4. Run the original repro again on the same surface and see it pass; inconclusive is not a pass.
5. Audit the fix with `/keel-audit-code` in a fresh `keel-agent` that did not write it.
6. Make the repro the committed regression test, through `/keel-write-tests` and `/keel-e2e`.

### Shipping

7. Stop ready for `/keel-ship`: with an issue ID, the issue playbook's state handling applies; without one, offer `/keel-spec` **(stop)**.

With an issue ID, as from `/keel-pickup` on a bug issue, run the issue playbook's steps 1 to 3 first, to check its state and open its tree, and its step 11 after the first real run; the issue's Repro, Evidence and Hypotheses are where step 1 and step 2 start.
Inside a project build, run by the `project` playbook, the issue playbook's step 3 is already done in the project's tree, and step 7 runs `/keel-ship commit` instead of stopping, or `/keel-ship pr` for the project's last issue, as the issue playbook says for its step 12.

Under a contract that grants them, go on instead of stopping before `/keel-ship`: `/keel-verify` until it passes, then commit, push and open a draft PR as the grants allow, as the autonomous-run playbook does; three failed rounds stop the run instead, as `/keel-verify` says.

## Reply

What was broken, the root cause, the fix, and the failing-then-passing repro output word for word.
