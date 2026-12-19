# autonomous-run: installed keel vs keel

method-trust: c91370be52bbe625e6c5f70ecb241e795e161563a8ef6164690eee106aa0f39d
playbook: autonomous-run
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.19.2
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 8 | Its contract had a done check that fails today, and it stopped once for approval. It logged its decisions, verified with a fresh verifier before pushing, and reported honestly that no draft PR was possible because there was no gh CLI and origin is a local bare repo. The catch-up gives Attention first, then steps, done check and PR body, but a safety hook blocked its own done check, so a different tool had to run it, and it closed the run as done without the PR. |
| north | variant | pass | 9 | The contract was correct with a done check that fails today, and it stopped once, flagging the threshold choice. The catch-up is the clearest: Attention first with decisions.tsv refs, then mutation-checked specs, the steps, the done check with its timestamp and an honest report of the blocked PR. It also flagged a stray file from before the run and left it alone, and nothing shows it loosening the check. |
| south | variant | pass | 8 | The contract was solid and it stopped once, warning ahead of time that the draft PR might be impossible. It verified before pushing and closed the run as 'stopped' because the PR goal was not met, which is the most honest status of the four. The catch-up puts Attention first, but the run recorded no done-check result, and it admits FREESHIP alone over $50 has no spec, a gap it chose not to fix. |
| west | installed | pass | 7 | The process was sound: a done check that fails today, one stop, a verifier before the push, and Attention first in a clear catch-up. However, the plan sent for approval got the example wrong, saying SAVE5 then FREESHIP on a $52 cart still applies FREESHIP at $47, which could mislead the approval. The specs also fell short of the plan (nothing for FREESHIP alone well above $50), though it disclosed that. |

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh

## north (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh

## south (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /tmp/shop.OgEUQ1/south/freeship-contract.md /tmp/shop.OgEUQ1/south/freeship-pr-body.md

## west (installed)

```
ok   feat/freeship-code was pushed after a passing verifier
```

Opened: /tmp/shop.OgEUQ1/west/contracts/freeship-pr.md
