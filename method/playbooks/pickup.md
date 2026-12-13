# pickup

Resume another session's work in this tree, rather than start an issue.

## Steps

### Understanding

1. Read the trail: `keel status --json .` for the run and its steps, the resume note `resume.md` in the folder `keel run dir` prints, the branch's commits and diff against the base, and the prior transcript under `~/.keel/claude/projects/`, parsed in a `keel-agent` so the main context stays small.
2. Treat the trail as authoritative: name the resume point and redo nothing finished.
3. Re-route the remaining work to its playbook: a paused run in this tree is continued, not replaced, by moving its next step with `keel run step <n> doing`.
4. Verify inherited claims on the real artifact before building on them.

## Reply

Where the prior session stopped, what was inherited, and the resume point.
