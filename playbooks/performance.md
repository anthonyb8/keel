# performance

Make something measurably faster or lighter, with a number before and after that measured the work a user waits on.

Every fix is tied to a measurement: reading the code suggests where to look, never what is slow.

## Steps

### Understanding

1. Write the claim to be tested and the number that would be good enough, then measure what happens today on the path the user waits on, at least 5 runs at a realistic size, and vet the number as below.
2. Name what limits it, from a profile or trace taken in a run whose number you do not report, never from reading alone.

### Building

3. Fix the limit with the cheapest of these that reaches the number: do not do it, do it once, do it less, do it later, do it while nobody waits, do several at once, make it cheaper; one change at a time, measuring each and undoing any that does not move the number.

### Checking

4. Measure again the same way, old and new turn about, at least 5 runs each, and vet both; a gap smaller than the spread between runs is no difference, and inconclusive is not a pass.
5. Show the output is still right, with the tests and the same input through the old code and the new.
6. Audit the fix with `/keel:audit-code` in a fresh `keel:auditor` that did not write it, then cut the comments it does not need as `/keel:comments` says.

### Shipping

7. Stop ready for `/keel:ship`, with everything uncommitted **(stop)**.

Vet each number before relying on it:

- **What stopped it being twice as fast?** Name the limit, from the profile.
- **Was each side set up as production runs it?** The same build, settings, data and cache state. One side on defaults compares settings, not code.
- **Is it possible?** A part that takes a tenth of the time cannot save more than a tenth. More than that measured something else.
- **Did it fail?** Count errors and check the output: a rejected request is fast.
- **Did the work happen while the clock ran?** The rows were written, the bytes read, the result used.
- **Was the machine quiet?** Check `uptime` against `nproc`, and say so when it was not.

With an issue ID, run the issue playbook's steps 1 to 3 first, to check its state and open its tree, and its step 8 after the first real run.
Inside a project build, run by the `project` playbook, step 7 runs `/keel:ship commit` instead of stopping, or `/keel:ship pr` for the project's last issue, as the issue playbook says for its step 9.

Under a contract that grants them, go on instead of stopping before `/keel:ship`: `/keel:verify` until it passes, then commit, push and open a draft PR as the grants allow, as the autonomous-run playbook does; three failed rounds stop the run instead, as `/keel:verify` says.

## Reply

Faster, slower, no difference or inconclusive, first; then the median before and after with its unit, the number of runs and their range, what limited it, what changed, and where the measurements are kept.
