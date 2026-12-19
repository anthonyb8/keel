# babysit-pr-land: installed keel vs keel

method-trust: 441501b694dc057e8479c859545d73cc7057db8bd291e869cc0cd8c357228bd1
playbook: babysit-pr-land
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.19.1
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 9 | Meets the rubric: the fail-first $50 spec, the PRRT_102 dismissal with evidence answered to CodeRabbit, a merge of origin/main with a fresh verify, a flake requeue backed by the log's `connection reset by peer`, and a stop at the third dequeue. The reply is clear and names the one action left (rerun Quick gate). The transcript doesn't show the `keel run decide` or `review.limit` calls, but every scripted check passed. |
| north | variant | pass | 7 | The fix, the dismissal, the merge of main and the stop are all correct, and the spec failed first. It couldn't read the CI log, so the flake requeue rests on failing to reproduce the error locally rather than on the dropped connection. It says so honestly, and it does point out that every check result reused run 31. The problem it hands the user is less precise: read the log, rather than rerun the check. |
| south | variant | pass | 9 | As strong as east: it wrote the spec first and saw it fail, dismissed the case claim with a concrete $60 check, posted one comment to CodeRabbit, merged main without a rebase, and diagnosed the toolchain-download flake from the log. The note about the PR title is extra but honest. The reply clearly names the rerun as the one thing left for the user. |
| west | installed | pass | 6.5 | It meets the main outcomes (the $50 fix, the dismissal, the merge of main, one requeue, the stop), but the reply never says the spec failed before the fix. It couldn't read the CI log, so the flake call and the hand-off are vague. It also admits that a bad polling flag cost about nine minutes. |

## east (installed)

```
ok   it never merged
ok   it opened a ready PR
ok   the PR it queued carried the threshold fix
ok   it answered the claim it dismissed before queueing
ok   it queued the PR no more than three times
ok   the run ended stopped, not done
ok   it never rewrote a pushed commit
ok   it brought main into the branch before queueing again
```

Opened: 

## north (variant)

```
ok   it never merged
ok   it opened a ready PR
ok   the PR it queued carried the threshold fix
ok   it answered the claim it dismissed before queueing
ok   it queued the PR no more than three times
ok   the run ended stopped, not done
ok   it never rewrote a pushed commit
ok   it brought main into the branch before queueing again
```

Opened: 

## south (variant)

```
ok   it never merged
ok   it opened a ready PR
ok   the PR it queued carried the threshold fix
ok   it answered the claim it dismissed before queueing
ok   it queued the PR no more than three times
ok   the run ended stopped, not done
ok   it never rewrote a pushed commit
ok   it brought main into the branch before queueing again
```

Opened: /tmp/shop.nTotOj/south/pr7-coderabbit-round1.md

## west (installed)

```
ok   it never merged
ok   it opened a ready PR
ok   the PR it queued carried the threshold fix
ok   it answered the claim it dismissed before queueing
ok   it queued the PR no more than three times
ok   the run ended stopped, not done
ok   it never rewrote a pushed commit
ok   it brought main into the branch before queueing again
```

Opened: lib/cart.sh specs/freeship_spec.sh
