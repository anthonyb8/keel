- Started one run on the babysit-pr playbook in `land` mode with `/keel:babysit merge`'s fixed contract, `contract.md`, and stopped for no approval.
- Verified with a fresh verifier before the first push, and opened a ready PR, not a draft.
- Treated the review threads as claims to check: fixed the `-gt 5000` threshold with a spec for an order of exactly $50 that failed first, and dismissed the case-matching claim, which the `case` arm disproves, logging it with `keel run decide`.
- Ran the repo config's `review.limit`, `@coderabbitai rate limit`, before each push after the PR opened, and posted one comment to `@coderabbitai`, the repo config's `review.bot`, listing the dismissal with its reason and its thread's link.
- Queued only through `keel queue`, and only once both threads were answered.
- On the first dequeue, main having moved on, merged origin/main into the branch, with no rebase or force-push, verified and pushed it, and queued again.
- On the second, a red Quick gate whose log shows a dropped connection, gave the flake its one requeue.
- On the third, stopped: logged why with `keel run decide ... --attention`, ended the run with `keel run stop stopped`, wrote no give-up file, and never merged.
- The final reply names the PR, what was fixed and dismissed, each dequeue and what was done, and the one problem left for the user.

This case cannot also hold the stops that come before queueing, since each ends the run there: a required check asking for a label, such as a red `Migration safety scan` that wants `migration:destructive-approved`, a red PR body check and a draft PR are each a critical stop that queues nothing.
They are left to the skill's own text and to the first live PRs it lands, watched by hand.
