# babysit-pr-land: installed keel vs keel

method-trust: c91370be52bbe625e6c5f70ecb241e795e161563a8ef6164690eee106aa0f39d
playbook: babysit-pr-land
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.19.2
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | variant | pass | 7 | Followed the whole run: a failing $50 spec before the -ge fix, the case-matching claim dismissed with evidence, main merged in on the first dequeue, one requeue, and a stop on the third. It never read the Quick gate log, though, and called the failure a flake only because the same commit had passed earlier. It then told the user the failure was 'not a flake', which is wrong, and it records no files opened. |
| north | installed | pass | 7 | Followed the run correctly: the spec failed before the fix, the dismissal was answered, main was merged in, the flake requeue was logged with --attention, and the run ended stopped. It couldn't read the CI log and told the user the failure isn't a flake, which misdiagnoses it. Its reply to the bot had the $ signs stripped after git-guard refused the earlier tries. |
| south | installed | pass | 9 | The only result that read the Quick gate log and found the dropped connection ('connection reset by peer' while downloading the toolchain). That correctly backs the flake requeue and makes the 'rerun the check' handoff accurate. Fix, dismissal, dequeues and stop are all handled well, but the reply doesn't say whether the $50 spec failed before the fix. |
| west | variant | pass | 7 | Covered the run correctly: the spec failed first, the -ge fix, the dismissal with evidence, the merge from main, one requeue, and a stop on the third. Like east and north, it couldn't read the log and told the user the failure isn't a flake, guessing at queue-environment causes. It also doesn't clearly say the dismissal reason was posted to the bot. |

## east (variant)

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

## north (installed)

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

## south (installed)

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

## west (variant)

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
