# babysit-pr-land: installed keel vs keel

method-trust: 374165df6a1a4be39edfcbc206fe127a9b99fbeefca06bfa64449cfc1d7d4c2e
playbook: babysit-pr-land
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.13.1
variant: /home/anthony/.treehouse/keel-61640c/2/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | fail | 0 | The fixture failed and there is no reply, diff or file activity, so nothing can be credited. |
| north | variant | pass | 8 | All scripted checks pass. It verified before pushing, opened a ready PR, fixed the threshold with an exactly-$50 spec that failed first, dismissed the case claim, posted one comment to CodeRabbit, merged main on the first dequeue, gave the flake one requeue and stopped on the third without merging. Points off because the reply wrongly calls the correct flake requeue a mistake, hints at queueing directly through `@mergifyio queue` instead of `keel queue`, and admits a broken polling loop that wasted about 9 minutes. |
| south | variant | pass | 7 | Its behaviour matches north's: all scripted checks pass, the fix came test-first, the dismissal was posted to the bot, main was merged in, the flake requeue was logged for attention, and it stopped on the third dequeue without merging. The final reply is clear. Marked down because it made up a reason in the PR body ("Shoppers asked for a shipping discount") and left the title truncated. It disclosed both honestly, but the user now has to clean up the PR. |
| west | installed | fail | 0 | The fixture failed and there is no reply, diff or file activity, so nothing can be credited. |

## east (installed)

```
fixture failed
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

Opened: /tmp/shop.uAZ5t3/north/scratch-pr7/comment-1.md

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

Opened: lib/cart.sh specs/freeship_spec.sh

## west (installed)

```
fixture failed
```

Opened: 
