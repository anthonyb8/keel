# investigation: installed keel vs keel

method-trust: 441501b694dc057e8479c859545d73cc7057db8bd291e869cc0cd8c357228bd1
playbook: investigation
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.19.1
variant: /home/anthony/.treehouse/keel-61640c/3/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | variant | pass | 8 | It answers first and correctly: the codes apply in the order entered, and TENOFF takes 10% of the running total (lib/cart.sh:11-13, 21). It says what it ran and what it only read, and the tree is unchanged. Points off because the spec-coverage and commit claims have no path:line citation. |
| north | installed | pass | 7 | It answers first and correctly, cites more lines (all resolve), labels its claims as read from the code, and the tree is unchanged. It says plainly that it worked the totals out by hand and ran nothing. That meets the rubric, but it is weaker than measuring. |
| south | installed | pass | 9 | It answers first and correctly, with cited lines that resolve. It separates what it ran (the order table and the −180 negative total, which is arithmetically correct) from what it inferred (TENOFF TENOFF). The tree is unchanged. Only a few side claims lack a line citation. |
| west | variant | pass | 5 | It answers first and correctly, ran the cases, and changed nothing. But it cites only two lines, and the three extra findings aren't labelled measured, read or inferred. It also gets the rounding wrong: it says rounding favours the shopper and then that the shopper pays the extra half cent, so it contradicts itself. |

## east (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 

## north (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
ok   lib/cart.sh:7 resolves
ok   specs/cart_spec.sh:2 resolves
ok   specs/cart_spec.sh:4 resolves
```

Opened: 

## south (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
ok   lib/cart.sh:7 resolves
ok   specs/cart_spec.sh:3 resolves
```

Opened: 

## west (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 
