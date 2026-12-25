goal: <what is true when the run succeeds, in one sentence>
done: <a shell command, run from the tree's root, whose exit 0 means done; it must fail today and finish within the done check's 10-minute limit (KEEL_DONE_TIMEOUT)>
give-up: <when to stop and write up why, such as "the same check fails three times with no new commit">
budget: <a wall-clock limit such as 4h, after which the Stop hook stops holding the session>
grants: <what the run may do without asking: none, or any of commit, push, draft-pr, pr, queue, merge>

The lines above are the contract; the Stop hook reads them, and changing them mid-run blocks the turn.
Free notes go here, below the blank line: the scope, what is out, and anything the run should know.
A done check that reads the PR's state on GitHub, such as `keel pr wait --for 0` waiting on the merge or `keel pr wait --for 0 --until ready` on the PR being ready, fails until then by design: add `lands: true` to the lines above, so `keel verify-brief` does not run it and the verifier judges the change against the issue's acceptance instead.

Draft it from the user's prompt and stop for their approval before starting the run: approving it is their ask for exactly what its grants cover, and nothing else.
The only contracts started without that stop are `/keel:babysit`'s fixed ones, `${CLAUDE_PLUGIN_ROOT}/skills/babysit/contract.md` for `merge` and `contract-hold.md` for `hold`, since invoking `/keel:babysit` is the ask.
Start it with `keel run start --playbook <name> --goal "<goal>" --contract <this file>`.
A done check that already passes is refused, since it could never tell the work is done.
