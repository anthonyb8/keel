# refactoring

Change the structure of code that works, and prove its behaviour did not change.

A bug or a missing feature found on the way is not fixed here: note it, finish the structure, and report it.
A change that alters what a user or caller sees is a feature: name it and re-route.

## Steps

### Understanding

1. Write down the behaviour that must not change, from a trace of the code, its callers and its tests, then pin it with a test, a snapshot or a script that captures what it does today, and see that pass; a typecheck or lint is not a pin.
2. Say what the shape should be if it were built today, and which branches, layers or invalid states that removes, and stop for the user when it changes an interface others call **(stop)**; when it removes none, leave the code as it is and say so.

### Building

3. Take out first what the new shape does not need: dead code, wrappers with one caller, and checks done twice.
4. Move to the new shape in small steps, running the pin after each; move every caller and delete the old way in the same change, with no shim, and search strings, docs and config for every name that moved.

### Checking

5. Prove nothing changed on the real thing: the pin, then the old code's output against the new code's on the same input, or a run of the surface a user sees.
6. Audit it with `/keel:audit-code` in a fresh `keel:auditor` that did not write it, put back any part that leaves the code no easier to read, then cut the comments it does not need as `/keel:comments` says.

### Shipping

7. Stop ready for `/keel:ship`, with everything uncommitted **(stop)**.

Step 2 stops only for an interface used outside the code being moved, such as a public API, a command or a stored format; otherwise say the shape and go on.
When the pin has to change for a step to pass, that step changed behaviour: undo it.

With an issue ID, run the issue playbook's steps 1 to 3 first, to check its state and open its tree, and its step 8 after the first real run.
Inside a project build, run by the `project` playbook, step 7 runs `/keel:ship commit` instead of stopping, or `/keel:ship pr` for the project's last issue, as the issue playbook says for its step 9.

Under a contract that grants them, go on instead of stopping before `/keel:ship`: `/keel:verify` until it passes, then commit, push and open a draft PR as the grants allow, as the autonomous-run playbook does; three failed rounds stop the run instead, as `/keel:verify` says.

## Reply

What moved, what is gone, the pin and the old-against-new output that show the behaviour is the same, what a reader no longer has to follow, and any bug or missing feature found and left.
