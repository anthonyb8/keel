# review-pr

Review someone else's pull request and draft a ranked review in the user's voice, posting it only on their "post it" and never approving.
Each step runs its part of `/keel:review` by reading `${CLAUDE_PLUGIN_ROOT}/skills/review/SKILL.md` and following it in place.

## Steps

### Understanding

1. Load the PR with `gh pr view` and `gh pr diff`, its linked Linear issue, the repository's `CLAUDE.md` and rules, and `keel config --json`, saying so when no issue is linked.
2. Open its head with `keel review tree <n>` and `EnterWorktree path=<path>`, or review a fork's PR from the diff alone, saying so.
3. Check the diff against the issue's Acceptance and Scope: what it misses, and what it does beyond them.

### Checking

4. Run it with a fresh `keel:verifier`, briefed with the issue's acceptance and the PR's base branch; skip it for a fork.
5. Audit it with `/keel:audit-code` and `/keel:audit-tests`, each in a fresh `keel:agent`, reporting only and never editing.
6. Check correctness with `/code-review high <n>`, without `--comment` or `--fix`, keeping only findings that hold up against the code.
7. Test it as a user when the diff reaches a visible surface: `keel stack up` with the config's `stack.reset`, a numbered plan, and a fresh `keel:agent` running each check in a real browser with a screenshot; else "No UI checks: <why>".

### Shipping

8. Draft the review, ranked blocking, should-fix and nit, each with `path:line` and a suggested fix, propose `COMMENT` or `REQUEST_CHANGES`, and stop for "post it" **(stop)**.
9. Post it with `keel review post` at the head from step 1, only on "post it" in the user's message; never approve.

## Reply

Whether the change does what its issue asks, the verifier's verdict, the ranked findings, the test plan with each check's result or its Artifact's link, the proposed event, the stack's URL and sign-in when it is up, and the review tree's path; after posting, the review's URL.
