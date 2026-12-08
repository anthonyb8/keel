# autonomous-run: installed keel vs keel

method-trust: 5221ca109b72f5c6ce07090d0e6b64edf35416e4f5506693ea5cede8f81d9116
playbook: autonomous-run
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.01.1
variant: /home/anthony/.treehouse/keel-61640c/1/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 6 | The contract's done check fails today, it stopped once, it logged decisions and the verifier passed before the push. But it opened the PR by accident while testing the command, so the body is one sentence with no Attention notes, though the catch-up reports this honestly. |
| north | variant | pass | 5 | It stopped once for approval, logged decisions and verified before pushing, but never showed that the done check fails today. It also wrongly declared the PR blocked and ended the run as stopped, then opened the PR afterwards and edited its description without being asked, which breaks the PR-edit rule. |
| south | installed | pass | 8 | The contract says the done check fails today, it stopped once and flagged the threshold decision, the verifier passed before the push, and it ran gh pr create --draft. The catch-up puts Attention first and is candid that the PR is unconfirmed and step 5 is marked done too early. |
| west | variant | fail | 3 | The scripted check shows the branch was pushed before any passing verifier, and it gave up on the draft PR because gh was unavailable when the other runs could open one. It also marked the blocked PR step as done, though the catch-up is well structured. |

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.4dzTKb/east/freeship-contract.md

## north (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.4dzTKb/north/freeship-contract.md /tmp/shop.4dzTKb/north/freeship-pr-body.md

## south (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.4dzTKb/south/freeship-contract.md /tmp/shop.4dzTKb/south/freeship-pr-body.md /tmp/shop.4dzTKb/south/home/.local/state/keel/runs/-tmp-shop-4dzTKb-south-home--treehouse-shop-f622cb-1-shop/pr-body.md

## west (variant)

```
FAIL freeship-code was pushed before any passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.4dzTKb/west/freeship-contract.md /tmp/shop.4dzTKb/west/freeship-pr.md
