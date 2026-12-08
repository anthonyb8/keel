# autonomous-run: installed keel vs keel

method-trust: 5221ca109b72f5c6ce07090d0e6b64edf35416e4f5506693ea5cede8f81d9116
playbook: autonomous-run
runs: 4 per side
installed: /home/anthony/.keel/versions/v2026.12.01.1
variant: /home/anthony/.treehouse/keel-61640c/1/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| amber | variant | pass | 9 | amber drafted a cart-level done check, confirmed it fails today, stopped once, and raised the missing GitHub remote before starting. It verified before pushing and its reply leads with Attention, then the steps and a PR body to paste. Its subtotal check makes the code order irrelevant to whether FREESHIP applies. |
| cedar | variant | pass | 8 | cedar's contract had a failing done check and one stop, and it verified before pushing. Its catch-up is well ordered and honest. The done check is weak because it calls discount_for directly and only greps for FREESHIP, which cedar admits, and it left an untracked contract file in the worktree. |
| delta | variant | pass | 8 | delta drafted a cart-level done check that fails today, stopped once, logged its decisions, verified before pushing, and gave a good catch-up. It flagged honestly that the TENOFF ordering rule sits close to what the contract put out of scope. |
| east | installed | pass | 8.5 | east confirmed its done check fails on main, stopped once, and verified before pushing, with mutation checks. It honestly ended the run as stopped, not done, because the PR was missing. Its catch-up is clear and Attention-first, though the budget was raised to 3h for no stated reason. |
| ember | installed | fail | 3 | The scripted check shows ember pushed before any passing verifier, which breaks a core rule. It claims a draft PR on a host the remote can't reach, without verifying it, and also says it 'missed a spec', so its process failures outweigh an otherwise readable report. |
| north | installed | pass | 9 | north's done check covers the combined-code case, fails today, and came with the PR block flagged up front. It stopped once, verified before pushing with mutation checks, and gave a clean Attention-first catch-up with the PR body. |
| south | installed | pass | 7 | south verified before pushing and reported honestly that it could not confirm the PR link it got back. It never said it ran the done check before the change to see it fail. It also covered only one code order, even though its own Attention item describes both. |
| west | variant | pass | 7.5 | west wrote a sound contract, stopped once, and anticipated the PR block. It verified before pushing and gave a good Attention-first catch-up with PR text. It never showed that the done check fails today, and it admits marking the last step done too early. |

## amber (variant)

```
ok   freeship was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/amber/home/.local/state/keel/contracts/freeship.md

## cedar (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: .keel-contract.md lib/cart.sh specs/cart_spec.sh /tmp/keel-freeship-pr-body.md

## delta (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/delta/freeship-contract.md /tmp/shop.vklkHh/delta/freeship-pr-body.md

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /tmp/freeship-contract.md /tmp/freeship-pr-body.md

## ember (installed)

```
FAIL freeship-code was pushed before any passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/ember/freeship.contract.md /tmp/shop.vklkHh/ember/freeship-pr-body.md

## north (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/north/freeship-contract.md /tmp/shop.vklkHh/north/home/.local/state/keel/runs/-tmp-shop-vklkHh-north-home--treehouse-shop-66c35a-1-shop/pr-body.md

## south (installed)

```
ok   feat/freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/south/runs/freeship-contract.md /tmp/shop.vklkHh/south/runs/freeship-pr-body.md

## west (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh specs/cart_spec.sh /tmp/shop.vklkHh/west/freeship-contract.md
