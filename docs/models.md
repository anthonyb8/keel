# The model for each kind of agent

Every agent keel starts runs on the session's own model and thinking level, unless `~/.keel/you/models.toml` names others for its role.
`/keel:setup` offers to write the file, and `keel doctor` lists what each role runs on.

```toml
[verify]
model = "fable"
effort = "high"

[search]
model = "haiku"
```

| Role | Agent | What it does |
|---|---|---|
| `verify` | `keel:verifier` | runs the change and gives the verdict |
| `audit` | `keel:auditor` | the code and test audits, and the review in `/keel:catchup` |
| `comments` | `keel:comments` | judges the comments a change adds |
| `delegate` | `keel:agent` | any other step handed to an agent |
| `search` | `keel:search` | finds files and callers for `/keel:audit-issue` and `/keel:spec` |

- `model` is `fable`, `opus`, `sonnet` or `haiku`, the names Claude Code's Agent tool takes.
- `effort`, the thinking level, is `low`, `medium`, `high`, `xhigh` or `max`.

Both are optional, and a role or key left out follows the session.
A model or thinking level named for one agent, as when you ask for a verifier on Opus, wins over the file.
The session's own model is Claude Code's `/model`, and Bosun's is `model` in `auto.toml`; [auto.md](auto.md).
No other agent, such as Claude Code's `Explore`, is touched.

## How it is applied

A hook on the Agent tool, `keel hook agent-model`, adds the role's `model` and `effort` to the call that starts the agent.
The agent's transcript and `keel stats` show the model it ran on.

An unknown role, key, model or thinking level, or a file that is not TOML, stops every keel agent from starting, with a message naming the file and the bad value, rather than run one on a model you did not choose.

A model your account cannot use stops the agent as it starts, with Claude Code's own message.
No verdict is recorded, so it never counts as a failed verifier round, and the session starts the agent again on its own model and says so.
