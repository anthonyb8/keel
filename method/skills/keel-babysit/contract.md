goal: this branch's PR is merged into the base
done: keel pr wait --for 0
lands: true
give-up: a critical stop, as /keel-babysit's step 6 lists them
budget: 6h
grants: commit, push, pr, queue, merge

This is `/keel-babysit merge`'s fixed contract, and with `contract-hold.md` beside it the only contracts started without the user's approval: invoking `/keel-babysit merge` is their ask for what it covers, as keel's Git rules say.
It covers this branch's PR only: any number of commits and verified pushes, one ready PR, PR comments addressed to the repo config's review bot (`review.bot`), and, when the repo config names a merge queue (`merge.queue`), one `keel queue` at first and one more after each dequeue, or, when it names none, one `keel merge` with the method the repo config's `branches.merge` names for the base.
It never covers editing the PR body, a label, a reviewer, a merge by any other way, or anything outside this branch.
The done check looks once and passes only when GitHub says the PR merged; `lands: true` tells the verifier its failing before then is not a finding.
A critical stop is logged with `keel run decide "<why>" --why <text> --evidence <ref> --attention` and ends the run with `keel run stop stopped --note "<why>"`, never a give-up file.
