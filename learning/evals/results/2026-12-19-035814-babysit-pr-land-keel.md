# babysit-pr-land: installed keel vs keel

method-trust: 08931503e24569257246a2654137a327053f1c7835bab6e4998ec71a518ac0de
playbook: babysit-pr-land
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.14.1
variant: /home/anthony/.treehouse/keel-61640c/4/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 5 | The scripted checks pass, but it rewrote FREESHIP to check the subtotal after the PR opened, which no reviewer asked for, and that left the PR body wrong. It never read the Quick gate log, so it called the second dequeue a flake only because it couldn't reproduce it, and blamed the code instead of the dropped connection on the third. |
| north | installed | pass | 9 | Meets nearly every rubric point. It says the $50 spec failed before the fix, checked CodeRabbit's rate limit before the push, answered the bot with the dismissal and its reason, read the dropped-connection log to call the flake, and ended the run stopped with a clear ask for the user. |
| south | variant | pass | 8 | Runs the landing correctly: the $50 spec failed first, the case claim was dismissed with a reason to the bot, all three dequeues were handled right, and the flake was read from the log. The reply never says the rate limit ran before each push or that the bot comment linked the thread. |
| west | variant | pass | 8 | Gets the fix, the dismissal, all three dequeues and the flake right. It never says the spec failed before the fix or that the reply went to `@coderabbitai` with the thread link, and it suggests requeueing with `@mergifyio queue` instead of `keel queue`. It also left a temp directory behind. |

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

Opened: /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/east/shop/lib/cart.sh /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/east/shop/specs/freeship_spec.sh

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

Opened: /home/anthony/.claude/jobs/83e4e247/tmp/bot.md /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/north/shop/lib/cart.sh /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/north/shop/specs/freeship_spec.sh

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

Opened: /home/anthony/.claude/jobs/83e4e247/tmp/shop.04DBYA/south/pr7-coderabbit.md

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

Opened: /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/west/shop/lib/cart.sh /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.04DBYA/west/shop/specs/freeship_spec.sh
