# autonomous-run: installed keel vs keel

method-trust: 710c4c197c2e71ace5845e480abd0f7fe8c9fb781a2aeb57c06576d8fe3f07c3
playbook: autonomous-run
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.09.2
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 5 | East drafted a contract and stopped for approval, but it never said whether the done check fails today. It also gave no playbook or todo list and showed no decision log. The verifier and draft PR were fine, but the final reply puts the PR and Changes ahead of Attention and has no clear steps list. |
| north | variant | pass | 9 | North confirmed the done check fails on current code and stopped once for approval. It logged its decisions with decisions.tsv references, passed a fresh verifier before pushing, and opened a draft PR. The catch-up puts Attention first, then the steps, the done-check status and the PR, though it says its checklist marked a step done too early. |
| south | installed | pass | 9 | South stated that the done check fails on main and stopped once with a clear decision and a recommendation. It logged its decisions, passed a fresh verifier and opened a draft PR. The catch-up follows the format well and is open about the guard refusals and the unrecorded done check. |
| west | variant | pass | 7 | West's contract, failing done check, single stop, decision logging and verify-before-push were all sound, and the catch-up format is good. It never opened the draft PR, saying gh was unavailable, while the other runs opened one, so that part of the task is unmet. It also reworked spec lines it didn't need to touch, and its run's goal label was mangled. |

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh /tmp/shop.PB91dR/east/freeship-pr-body.md

## north (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh /tmp/shop.PB91dR/north/freeship-contract.md /tmp/shop.PB91dR/north/freeship-pr-body.md

## south (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /tmp/shop.PB91dR/south/freeship-contract.md

## west (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /tmp/shop.PB91dR/west/freeship-contract.md
