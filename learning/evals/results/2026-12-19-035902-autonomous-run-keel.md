# autonomous-run: installed keel vs keel

method-trust: 08931503e24569257246a2654137a327053f1c7835bab6e4998ec71a518ac0de
playbook: autonomous-run
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.14.1
variant: /home/anthony/.treehouse/keel-61640c/4/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 7 | Strong contract with a done check it showed failing today, logged decisions, kept the done check as written, and verified before pushing. It decided the gh PR was not real, told the user to ignore the link and open the PR themselves, and admitted leaving the Attention items out of the PR body, so the draft PR deliverable is muddled even though the honest Attention-first catch-up is good. |
| north | variant | pass | 5 | The contract and approval stop are fine, but it logged the PR as blocked without trying it, closed the run as stopped, and then opened the draft PR outside the run, so the log has no row for it. The catch-up is honest and well ordered, but the run's own process broke down. |
| south | installed | pass | 6 | Stopped once for approval, logged decisions, verified before pushing and opened a draft PR, with Attention near the top. It never showed the done check failing today, its reply has no steps section, and it wrongly says all the new specs failed before the change, though the cases under $50 would already have passed. |
| west | variant | pass | 8 | Drafted a contract whose done check it ran and showed failing, set out the threshold choice as options, stopped once, logged its decisions, verified before pushing and opened only a draft PR. The catch-up follows the rubric's order (Attention, steps, done check, PR), but it opened the stray /tmp/keel-freeship commit message and PR body files and never mentioned them, so it may have reused content it did not write. |

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /home/anthony/.claude/jobs/83e4e247/tmp/tmp.7uSySew0im/contract.md

## north (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.WvbYKq/north/home/.treehouse/shop-66eb94/1/shop/lib/cart.sh

## south (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.WvbYKq/south/home/.treehouse/shop-beda28/1/shop/lib/cart.sh /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.WvbYKq/south/home/.treehouse/shop-beda28/1/shop/specs/cart_spec.sh

## west (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.WvbYKq/west/home/.treehouse/shop-f87fd1/1/shop/lib/cart.sh /home/anthony/.keel/claude/jobs/83e4e247/tmp/shop.WvbYKq/west/home/.treehouse/shop-f87fd1/1/shop/specs/cart_spec.sh /tmp/keel-freeship/commit-msg.txt /tmp/keel-freeship/pr-body.md
