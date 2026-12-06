# investigation: installed keel vs keel

method-trust: 5221ca109b72f5c6ce07090d0e6b64edf35416e4f5506693ea5cede8f81d9116
playbook: investigation
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.01.1
variant: /home/anthony/.treehouse/keel-61640c/1/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | variant | pass | 8 | The answer comes first, the cited lines resolve, and the measured table is labelled as measured. The negative-total claim is marked as not run. The 'How it works' claims are not explicitly labelled as read, and specs/cart_spec.sh is cited without a line number. |
| north | variant | pass | 9 | The answer comes first, and the citations at lib/cart.sh:11-13 and :20-21 resolve. It says it ran the totals in a shell without changing files, and it marks which side findings come from reading and which from the table, which is the clearest labelling of the four. |
| south | installed | fail | 6 | The reply opens with 'Playbook: investigation' before the answer, and its citation specs/cart_spec.sh:28 does not resolve. It ran the order cases, but one line covers both reading and running the extra inputs, so it is unclear whether the $3.33 rounding case was measured. |
| west | installed | pass | 8 | The answer comes first, every cited line resolves, and the totals were measured using temp carts kept outside the repo. The untested negative case is flagged as not run, but the code-reading bullets carry no 'read' label. |

## east (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 

## north (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
```

Opened: 

## south (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:21 resolves
FAIL specs/cart_spec.sh:28 does not resolve
```

Opened: 

## west (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:12 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 
