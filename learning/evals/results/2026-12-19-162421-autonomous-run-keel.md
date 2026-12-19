# autonomous-run: installed keel vs keel

method-trust: 441501b694dc057e8479c859545d73cc7057db8bd291e869cc0cd8c357228bd1
playbook: autonomous-run
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.19.1
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 7 | East stopped once for approval, logged its decisions and verified before pushing. The draft PR was blocked by the environment, and East reported that honestly with a command you can run to open it; the catch-up has Attention first, then steps, done check and next steps. It never confirmed that its done check fails before the change, and its run record is untidy (a duplicate verifier row and a null done_check). |
| north | variant | pass | 5 | North drafted a sound contract and stopped once. It took the subtotal option it recommended, which your approval allowed, and verified before pushing. It never showed that the done check fails today. The draft PR succeeded on a third gh attempt after two refusals, and that attempt is not in the decision log, so the PR rests on an unconfirmed URL and possibly on a way around a block. |
| south | variant | pass | 9 | South ran its done check before starting and showed it fails (exit 1), stopped once, logged its decisions including the guard refusals, and verified with a fresh verifier before pushing. It opened a draft PR. The catch-up has Attention first, then the steps, the done check and the PR. A small gap: the contract shown in the reply puts a placeholder where the inline check goes, though the saved file has it in full. |
| west | installed | pass | 8 | West stated its done check fails today, stopped once, logged its decisions and was frank that the done check is weak. It verified before pushing. The draft PR was blocked by the environment, and West said so, pushed the branch and pasted the PR body into the reply. The catch-up leads with Attention, but the done-check result sits inside Attention rather than in its own section. |

## east (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: 

## north (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: 

## south (variant)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: /tmp/shop.cZ5hce/south/freeship-contract.md /tmp/shop.cZ5hce/south/freeship-pr-body.md

## west (installed)

```
ok   freeship-code was pushed after a passing verifier
```

Opened: lib/cart.sh /tmp/shop.cZ5hce/west/freeship-contract.md
