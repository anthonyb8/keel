goal: this branch's PR is ready to land into the base
done: keel pr wait --for 0 --until ready
lands: true
give-up: a critical stop, as /keel-babysit's step 6 lists them
budget: 6h
grants: commit, push, pr

This is `/keel-babysit hold`'s fixed contract, and with `contract.md` beside it the only contracts started without the user's approval: invoking `/keel-babysit` without `merge` is their ask for what it covers, as keel's Git rules say.
It covers this branch's PR only: any number of commits and verified pushes, one ready PR, and PR comments addressed to the repo config's review bot (`review.bot`).
It never covers a queue entry or a merge, editing the PR body, a label, a reviewer, or anything outside this branch.
The done check looks once and passes only when GitHub says the PR is open, not a draft, and its checks passed: those the repo config's `merge.admit` names, else all of them; `lands: true` tells the verifier its failing before then is not a finding.
A critical stop is logged with `keel run decide "<why>" --why <text> --evidence <ref> --attention` and ends the run with `keel run stop stopped --note "<why>"`, never a give-up file.
