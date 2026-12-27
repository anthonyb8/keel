# bug-fix

Fix a bug at its root, proven by a test that fails before the fix and passes after it, and by the original repro on the surface the user hit.

Every line that ships traces to something seen at runtime.
A change that might help is a hypothesis, not a fix: when the evidence refutes it, revert what it motivated.

## Steps

### Understanding

1. Reproduce it yourself, end to end, the way a user hits it, on the same surface; when it will not fire, synthesise the trigger, tighten the conditions or add logging until it does, and ask the user only with a stated reason the surface cannot be reached, after driving it as far as it goes.
2. Narrow the cause: list the hypotheses, from a trace of the code involved and its git history, then rule them out with runtime evidence, each time by the split that cuts the most, until one is left and the evidence shows it happening.

### Building

3. Write the regression test before the fix, with `/keel:write-tests`, or with `/keel:e2e` when only a browser shows the bug, and see it fail for the reason step 2 found.
4. Fix it at the root, where the system first went wrong, with the smallest change the evidence justifies, and look for the same fault elsewhere; a guard counts as a fix only when the state it handles is legitimate.

### Checking

5. See the test pass, then run the original repro again on the same surface and see it pass too; inconclusive is not a pass.
6. Audit the fix with `/keel:audit-code` in a fresh `keel:auditor` that did not write it, then cut the comments it does not need as `/keel:comments` says.

### Shipping

7. Stop ready for `/keel:ship`: with an issue ID, the issue playbook's state handling applies; without one, offer `/keel:spec` **(stop)**.

When no test can reach the bug, or one would mostly test mocks, skip step 3 with why, and keep the repro as the closest check that can be run again, such as a script or a command.
When two fixes have failed the same way, stop fixing: write down the one thing both assumed, and test that first.

With an issue ID, as from `/keel:mode` on a bug issue, run the issue playbook's steps 1 to 3 first, to check its state and open its tree, and its step 8 after the first real run; the issue's Repro, Evidence and Hypotheses are where step 1 and step 2 start.
Inside a project build, run by the `project` playbook, the issue playbook's step 3 is already done in the project's tree, and step 7 runs `/keel:ship commit` instead of stopping, or `/keel:ship pr` for the project's last issue, as the issue playbook says for its step 9.

Under a contract that grants them, go on instead of stopping before `/keel:ship`: `/keel:verify` until it passes, then commit, push and open a draft PR as the grants allow, as the autonomous-run playbook does; three failed rounds stop the run instead, as `/keel:verify` says.

## Reply

What was broken, the root cause, the fix, and the test's and the repro's failing-then-passing output word for word.
