goal: this branch's PR is merged into the base
done: keel pr wait --for 0
lands: true
give-up: a critical stop, as /keel-babysit's step 6 lists them
budget: 6h
grants: commit, push, pr, queue

This is `/keel-babysit`'s fixed contract, and the only contract started without the user's approval: invoking `/keel-babysit` is their ask for what it covers, as keel's Git rules say.
It covers this branch's PR only: any number of commits and verified pushes, one ready PR, PR comments addressed to `@coderabbitai`, and one `keel queue` at first and one more after each dequeue.
It never covers editing the PR body, a label, a reviewer, a merge by any way but the merge queue, or anything outside this branch.
The done check looks once and passes only when GitHub says the PR merged; `lands: true` tells the verifier its failing before then is not a finding.
A critical stop is logged with `keel run decide "<why>" --why <text> --evidence <ref> --attention` and ends the run with `keel run stop stopped --note "<why>"`, never a give-up file.
