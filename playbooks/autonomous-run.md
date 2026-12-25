# autonomous-run

Do a task unattended under a contract the user approved, ending with a draft PR a fresh verifier has passed.

## Steps

### Understanding

1. Draft the contract from the user's prompt with `${CLAUDE_PLUGIN_ROOT}/templates/contract.md`, then stop for their approval; this is the run's only stop **(stop)**.
2. Start the run in a fresh tree with the approved contract: `EnterWorktree`, then `keel run start --contract <file>`.

### Building

3. Loop: make the smallest justified change, check it, commit it if granted, and log a decision row; when the check stops improving, change approach rather than stop, and never loosen the done check to declare victory.

### Checking

4. Once the done check passes, run `/keel:verify`, fixing and re-verifying until it passes, or stopping after three failed rounds as `/keel:verify` says.

### Shipping

5. Push and open a draft PR as granted, with the body from the project's PR template and the run's Attention items under its notes.
6. Stop the run as done with `keel run stop done`, and reply with `/keel:catchup`'s summary.

## Reply

`/keel:catchup`'s summary: Attention first, then the steps, the done check, the verifier's verdict, and the draft PR's URL.
