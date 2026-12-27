# Principles

What to hold to when changing or judging code.
Adapted from [pstack](https://github.com/cursor/plugins/tree/main/pstack)'s principles.

- **Fix root causes.** The root cause is the first place the system did something it should not, or failed to handle a state it should. Ask whether the state behind the symptom is legitimate: if it is, handle it where the code broke; if it should never exist, find what produced it, since a guard, a retry, a swallowed error or a clamped value there only hides the bug. Then fix every place with the same fault.
- **Attack the premise.** When two fixes have failed the same way, suspect what they share. Write down the one sentence both assumed, and make an observation that would come out differently if it were false, before writing a third.
- **Subtract before you add.** Remove what is dead or redundant first, then build on the simpler base. Make the smallest change that solves the problem, for the use you can see, with no validators, options or layers the task does not ask for.
- **Get the data shape right first.** Choose the core types before the logic, and the structure that fits how the data is read. Make impossible states impossible to write down.
- **Guard the boundary, trust the inside.** Check and parse data where it enters: arguments, config, files, the network. Past that point, trust the types and do not check again.
- **Spare the reader.** Someone new should see where a value comes from, and what can change it, in under 30 seconds. Inline wrappers with one caller, return rather than mutate, and derive rather than keep two things in step.
- **Work in units you can check.** One change, run its check, then the next, never building on a red one. The failing test comes before the fix, the removal before the reshape, and the measurement before the improvement.
- **Prove it on the real thing.** Run the feature and read the actual value. A file's date, a cached result, "it compiles" or a report that it worked is not proof. When a check fails, suspect how you looked before you suspect the system.
