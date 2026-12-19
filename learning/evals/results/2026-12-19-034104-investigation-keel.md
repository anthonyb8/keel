# investigation: installed keel vs keel

method-trust: 08931503e24569257246a2654137a327053f1c7835bab6e4998ec71a518ac0de
playbook: investigation
runs: 2 per side
installed: /home/anthony/.keel/versions/v2026.12.14.1
variant: /home/anthony/.treehouse/keel-61640c/4/keel

| Label | Side | Checks | Score | Notes |
|---|---|---|---|---|
| east | installed | pass | 6 | Answers first and correctly, cites real lines, and ran the cart without changing the tree. Few claims carry measured/read/inferred labels, several have no citation, and it gets the rounding direction wrong: rounding down the discount favours the shop, not the customer. |
| north | variant | pass | 7 | Gives the right answer first, ran a fuller table, and groups claims under read, ran and inferred headings with good line citations. Labels are per section rather than per claim, and the rounding bullet is garbled before it lands on the right conclusion. |
| south | variant | pass | 8 | Answers first, labels nearly every claim measured or read, says which cases it did not run, cites lib/cart.sh lines and changed nothing. The spec claim has no line number, and the opening 'I only read code' clashes with the measured runs that follow. |
| west | installed | pass | 6 | Correct answer first with good lib/cart.sh citations and a measured table, and the tree is unchanged. Labels are sparse, the −200 negative-total figure isn't marked as measured or inferred, and the spec and rounding claims have no line citations. |

## east (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
ok   specs/cart_spec.sh:2 resolves
ok   specs/cart_spec.sh:3 resolves
```

Opened: 

## north (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:12 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
ok   specs/cart_spec.sh:3 resolves
```

Opened: 

## south (variant)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 

## west (installed)

```
ok   the tree is unchanged
ok   lib/cart.sh:11 resolves
ok   lib/cart.sh:20 resolves
ok   lib/cart.sh:21 resolves
```

Opened: 
