# pause

Stop safely mid-task and leave a note the next session can resume from.

## Steps

### Shipping

1. Stop at a safe boundary: finish or back out of the current step, start nothing new, and stop subagents.
2. Take no irreversible step to pause: no commit, push or PR; uncommitted work stays in the tree, which sweep and SubagentStop already refuse to return.
3. Write the resume note, and pause the run with it: `keel run pause < note.md` puts it in the run's folder as `resume.md`; with no run, write it to the path a treetop handoff request names. The note holds the goal, the playbook and its step, what is done and verified, what is not, next steps, key files, and the gotchas.

## Reply

Where it stopped, what is on disk, and the first action on resume.
