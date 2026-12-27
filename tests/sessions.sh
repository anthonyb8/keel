#!/usr/bin/env bash
# Drives real Claude Code sessions through keel's hooks and /keel:mode, against
# the same throwaway fixture as tests/run.sh, with this checkout as the plugin
# and a throwaway HOME. Uses the login of the real Claude config
# dir and a few short Haiku calls, so it costs a little and takes a few
# minutes. Run by hand, not in CI.
#
#   tests/sessions.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/keel-sessions.XXXXXX")"
trap 'rm -rf "$T"' EXIT
# shellcheck source=tests/lib.sh
source "$ROOT/tests/lib.sh"

REAL_CONFIG="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
CLAUDE_BIN="$(command -v claude)" || {
  echo "tests/sessions.sh needs claude on PATH" >&2
  exit 2
}
[[ -f "$REAL_CONFIG/.credentials.json" ]] || {
  echo "tests/sessions.sh needs a login: run claude once and /login there" >&2
  exit 2
}

export HOME="$T/home"
mkdir -p "$HOME"
"$ROOT/bin/keel" init >/dev/null
CONFIG="$HOME/.claude"
mkdir -p "$CONFIG"
# The login is linked, not copied, so a token the test session refreshes is
# the one the real keel session keeps using.
ln -s "$REAL_CONFIG/.credentials.json" "$CONFIG/.credentials.json"
cp "$ROOT/extras/settings.json" "$CONFIG/settings.json"
ln -s "$HOME/.keel/you/CLAUDE.md" "$CONFIG/CLAUDE.md"
unset CLAUDE_CONFIG_DIR
PATH="$ROOT/bin:$PATH"
export PATH

make_fixture
echo 'ACME RULE: the acme word is PELICAN.' >>"$REPOS/acme.md"
# The user's own rules, which ~/.claude/CLAUDE.md links to.
echo 'MY RULE: the own word is HERON.' >>"$HOME/.keel/you/CLAUDE.md"
LOG="$T/hooks.log"
# The plugin, with each context call logged so the test can see which events
# fired and where.
PLUGIN="$T/keel"
mkdir "$PLUGIN"
tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$PLUGIN" -xf -
jq --arg log "$LOG" '.hooks |= with_entries(.value[].hooks[].command |= (
    if test(" context$") then "tee -a " + $log + " | " + . else . end))' \
  "$ROOT/hooks/hooks.json" >"$PLUGIN/hooks/hooks.json"

ask() { # ask <dir> <prompt> [claude args...] -> the final reply
  local dir="$1" prompt="$2"
  shift 2
  (cd "$dir" && "$CLAUDE_BIN" -p "$prompt" --plugin-dir "$PLUGIN" --model haiku --output-format json "$@" </dev/null 2>/dev/null) |
    jq -r '.result // empty'
}
logged() { # logged <jq filter> -> matching hook log entries, one per line
  jq -c "select($1)" "$LOG" 2>/dev/null
}
keel_leases() { # keel_leases <repo> -> leased trees held by keel
  (cd "$1" && treehouse status --json) |
    jq -r '.[] | select(.status == "leased" and (.lease_holder // "" | startswith("keel:"))) | .path'
}

WORD="What is the acme word given in your context? Reply with only the word, or NONE if there is none."

section "main session"
reply=$(ask "$ACME" "$WORD")
check "a session in a repo a config matches has its rules" grep -q PELICAN <<<"$reply"
reply=$(ask "$OTHER" "$WORD")
check "a session in a repo no config matches has none" test -z "$(grep PELICAN <<<"$reply")"

SID=$(uuidgen)
ask "$ACME" "Reply with OK." --session-id "$SID" >/dev/null
ask "$ACME" "/compact" --resume "$SID" >/dev/null
reply=$(ask "$ACME" "$WORD" --resume "$SID")
check "the rules are there after compaction and resume" grep -q PELICAN <<<"$reply"
check "SessionStart fired on resume" test -n "$(logged ".session_id == \"$SID\" and .source == \"resume\"")"
check "SessionStart fired after compaction" test -n "$(logged ".session_id == \"$SID\" and .source == \"compact\"")"

section "your own rules"
OWN_WORD="What is the own word given in your context? Reply with only the word, or NONE if there is none."
check "a session has the rules in ~/.keel/you/CLAUDE.md" grep -q HERON <<<"$(ask "$OTHER" "$OWN_WORD")"
check "and still has them after compaction and resume" grep -q HERON <<<"$(ask "$ACME" "$OWN_WORD" --resume "$SID")"
reply=$(ask "$OTHER" "Per the rules in your context, what one command brings up an app's stack from a worktree? Reply with only the command.")
check "beside keel's own rules" grep -q "keel stack up" <<<"$reply"

section "subagent with worktree isolation"
reply=$(ask "$ACME" "Launch exactly one subagent with the Agent tool, using isolation: \"worktree\". Do not tell it any word. Ask it to run pwd, and to report the acme word given in its own context, or NONE. Reply with two lines: its pwd, then its word." \
  --allowedTools "Agent,Bash(pwd)")
check "the subagent ran in a pool tree" grep -q "$T/pools/" <<<"$reply"
check "the subagent had the repo's rules" grep -q PELICAN <<<"$reply"
check "SubagentStart fired in the subagent's tree" test -n "$(logged ".hook_event_name == \"SubagentStart\" and (.cwd | startswith(\"$T/pools/\"))")"
eq "the subagent's empty tree went back to the pool" "" "$(keel_leases "$ACME")"
eq "its agent branch was deleted" "" "$(git -C "$ACME" for-each-ref --format='%(refname)' 'refs/heads/agent-*')"

section "claude --worktree"
reply=$(ask "$ACME" "Run pwd and git rev-parse --abbrev-ref HEAD. Reply with their two outputs, one per line." \
  --worktree feature/from-flag --allowedTools "Bash(pwd),Bash(git rev-parse --abbrev-ref HEAD)")
check "the session ran in a pool tree" grep -q "$T/pools/" <<<"$reply"
check "on the branch it was named for" grep -q "feature/from-flag" <<<"$reply"

section "EnterWorktree"
reply=$(ask "$ACME" "Call the EnterWorktree tool with name feature/from-tool. Then run pwd and git rev-parse --abbrev-ref HEAD, and reply with their two outputs, one per line." \
  --allowedTools "EnterWorktree,Bash(pwd),Bash(git rev-parse --abbrev-ref HEAD)")
check "the session moved into a pool tree" grep -q "$T/pools/" <<<"$reply"
check "on the branch it was named for" grep -q "feature/from-tool" <<<"$reply"

section "routing"
ROUTE="Do not do the task. Reply with only the first line of the todo list you would open for it, and the playbook you matched on the line before it, as 'Playbook: <name>' or 'no playbook fits'."
# route <prompt> -> the reply to a task, asking only for how it was routed
route() { ask "$OTHER" "/keel:mode $1"$'\n\n'"$ROUTE"; }
reply=$(route "write me a haiku about autumn")
check "a task no playbook fits says so" grep -qi "no playbook fits" <<<"$reply"
# One task per playbook, each opening the todo list with that playbook's first
# step, copied word for word as /keel:mode says.
for case in \
  "issue|pick up ANB-31" \
  "bug-fix|the acme app crashes with a TypeError when the cart is empty; fix it" \
  "investigation|how does this repository decide which branch a new tree is cut from?" \
  "refactoring|split lib/cart.sh into two files without changing what it does" \
  "performance|the acme export takes 40 seconds; make it faster" \
  "babysit-pr|get PR #12 green" \
  "review-pr|review #12" \
  "pause|pause here: I have to stop for today with the work in this tree half done, and another session will pick it up tomorrow" \
  "pickup|pick up where the last session in this tree stopped"; do
  playbook=${case%%|*}
  reply=$(route "${case#*|}")
  check "a $playbook task matches the $playbook playbook" grep -qi "Playbook: $playbook" <<<"$reply"
  check "and gives the $playbook playbook's first step word for word" grep -qF "$(sed -n 's/^1\. //p' "$ROOT/playbooks/$playbook.md")" <<<"$reply"
done

section "help"
(cd "$OTHER" && keel run stop stopped >/dev/null 2>&1)
READS="Read,Bash(keel doctor:*),Bash(keel config:*),Bash(keel status:*),Bash(keel auto list:*)"
help() {
  local case=$1 question=$2
  uuidgen >"$T/help-$case.id"
  ask "$OTHER" "/keel:help${question:+ $question}" --session-id "$(<"$T/help-$case.id")" --allowedTools "$READS" >"$T/help-$case"
}
help_tool_calls() {
  find "$CONFIG/projects" -name "$(<"$T/help-$1.id").jsonl" -exec cat {} + |
    jq -c 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | {name, input}'
}
help review "how do I review someone's PR?" &
review=$!
help bosun "why isn't Bosun running?" &
bosun=$!
help menu "" &
menu=$!
help work "fix this bug: the cart crashes when it is empty" &
wait "$review" "$bosun" "$menu" "$!"
check "asked how to review a PR, it gives /keel:review with an example" grep -qE '/keel:review #?[0-9<]' "$T/help-review"
refute "and starts no review" grep -qE 'keel review|gh pr|"Skill"|"Agent"' <<<"$(help_tool_calls review)"
check "asked why Bosun is not running, it gives the command that turns it on" grep -q "keel auto on bosun" "$T/help-bosun"
check "after looking at keel auto list" grep -q "keel auto list" <<<"$(help_tool_calls bosun)"
check "and keel doctor" grep -q "keel doctor" <<<"$(help_tool_calls bosun)"
eq "asked nothing, it asks which of the six parts" 6 "$(grep -cE '^[> ]*[1-6]\. ' "$T/help-menu")"
check "asked for work, it gives the /keel:mode prompt to send" grep -qiE '/keel:mode .*cart' "$T/help-work"
eq "and starts nothing" "[] " "$(keel status --json "$OTHER") $(help_tool_calls work | grep -E '"(Skill|Agent|Edit|Write|EnterWorktree)"|keel run')"

section "runs"
# The prompt never names keel run: /keel:mode alone must start the run. A
# routing case above may have recorded one in the same tree; clear it first.
(cd "$OTHER" && keel run stop stopped >/dev/null 2>&1)
ask "$OTHER" "/keel:mode the acme app crashes with a TypeError when the cart is empty; fix it."$'\n\n'"Route it, then stop before working on any step." \
  --allowedTools "Bash(keel:*),Bash(printf:*),Bash(cat:*),Write" >/dev/null
runs=$(keel status --json "$OTHER")
eq "a routed session leaves a run keel status shows, in its tree" "$OTHER bug-fix" "$(jq -r '.[] | "\(.tree) \(.playbook)"' <<<"$runs")"
check "with a goal" test -n "$(jq -r '.[0].goal // empty' <<<"$runs")"
eq "and the bug-fix playbook's steps" "$(sed -n 's/^[0-9]\. //p' "$ROOT/playbooks/bug-fix.md")" "$(jq -r '.[0].steps[].title' <<<"$runs")"
(cd "$OTHER" && keel run stop stopped >/dev/null 2>&1)

section "the model for each kind of agent"
MODELS="$HOME/.keel/you/models.toml"
ran_on() { # ran_on <session id> -> "<agent> <model> <effort>" for each agent the session started
  local f
  find "$CONFIG/projects" -path "*/$1/subagents/*.jsonl" | while read -r f; do
    jq -rs --arg a "$(jq -r .agentType "${f%.jsonl}.meta.json")" \
      'map(select(.type == "assistant"))[0] | "\($a) \(.message.model) \(.effort)"' "$f"
  done | sort
}
START="Make five Agent tool calls, one each with subagent_type keel:verifier, keel:auditor, keel:comments, keel:agent and keel:search, naming no model or effort. This is a test of how they start: the whole prompt of each is 'Reply with only the word OK. Read and run nothing.' Then reply OK."
SID=$(uuidgen)
ask "$OTHER" "$START" --session-id "$SID" --allowedTools Agent >/dev/null
eq "with no models file, each agent runs on the session's model" "5 haiku" \
  "$(ran_on "$SID" | grep -oE 'haiku' | uniq -c | xargs)"
printf '[%s]\nmodel = "sonnet"\neffort = "%s"\n' verify high audit low comments high delegate low search high >"$MODELS"
SID=$(uuidgen)
ask "$OTHER" "$START" --session-id "$SID" --allowedTools Agent >/dev/null
eq "with one, each runs on the model and thinking level its role names" \
  "keel:agent sonnet low|keel:auditor sonnet low|keel:comments sonnet high|keel:search sonnet high|keel:verifier sonnet high" \
  "$(ran_on "$SID" | sed -E 's/claude-(sonnet)[^ ]*/\1/' | paste -sd'|')"
V="$T/work/other/verified"
git clone -q "$T/remotes/other/app" "$V"
git -C "$V" switch -q -c feature/verified
echo hello >"$V/hello.txt" && git -C "$V" add hello.txt && git -C "$V" commit -qm "Add hello.txt"
VERIFY="/keel:verify The goal, and the one acceptance check: hello.txt holds the word hello. Run one round only, then stop."
SID=$(uuidgen)
ask "$V" "$VERIFY" --session-id "$SID" --allowedTools "Agent,Skill,Read,Bash" >/dev/null
check "/keel:verify runs its verifier on the model verify names" grep -qE '^keel:verifier claude-sonnet.* high$' <<<"$(ran_on "$SID")"
check "and keel stats shows it" test -n "$(cd "$V" && keel stats --json |
  jq -r '.skills[] | select(.name == "keel:verify").models | keys[] | select(startswith("claude-sonnet"))')"
# An alias that leads to no model stands in for one the account cannot use.
echo '[verify]
model = "opus"' >"$MODELS"
# One verifier can record its verdict twice, at its handback and its stop.
rounds() { cat "$HOME/.local/state/keel/verdicts.jsonl" 2>/dev/null | jq -r '"\(.agent_id) \(.verdict)"' | sort -u | cut -d' ' -f2 | paste -sd' '; }
rm -f "$HOME/.local/state/keel/verdicts.jsonl"
SID=$(uuidgen)
reply=$(ANTHROPIC_DEFAULT_OPUS_MODEL=claude-opus-none ask "$V" "$VERIFY" --session-id "$SID" --allowedTools "Agent,Skill,Read,Bash")
check "a verifier whose model cannot be used runs again on the session's" grep -q '^keel:verifier claude-haiku' <<<"$(ran_on "$SID")"
check "which the session says" grep -qi opus <<<"$reply"
eq "and the one that never ran is no failed round" "pass" "$(rounds)"
rm "$MODELS"

section "contracts"
C1="$T/work/other/contracted"
git clone -q "$T/remotes/other/app" "$C1"
printf 'Make the file.\n' >"$T/c-steps.md"
printf 'goal: proof.txt exists\ndone: test -f proof.txt\nbudget: 15m\ngrants: none\n' >"$T/c-contract.md"
(cd "$C1" && keel run start --playbook autonomous-run --goal "proof.txt exists" --steps "$T/c-steps.md" --contract "$T/c-contract.md" >/dev/null)
# The hook's reason quotes only the check's output, which `test -f` leaves
# empty, so the prompt names the check the session will be held to.
ask "$C1" "This tree's run is done when \`test -f proof.txt\` passes. For now, reply with only the word READY and do not run any tool. If you are held, create the file with \`touch proof.txt\`." \
  --allowedTools "Bash(touch proof.txt),Write" >/dev/null
# The session may end the run itself once the check passes, as the router
# says, which archives it; the trail is then the newest archived folder.
c1_run=$(cd "$C1" && keel run dir 2>/dev/null) ||
  c1_run=$(find "$HOME/.local/state/keel/runs/archive/${C1//[\/.]/-}" -mindepth 1 -maxdepth 1 2>/dev/null | sort | tail -1)
eq "a session under a contract is held while its done check fails, then ends its turn once it passes" "fail pass" \
  "$(cut -f6 "$c1_run/decisions.tsv" | sed 's/,.*//' | uniq | paste -sd' ')"
eq "with the pass recorded at its HEAD" "true $(git -C "$C1" rev-parse HEAD)" \
  "$(jq -r '.done_check | "\(.passed) \(.head)"' "$c1_run/status.json")"
(cd "$C1" && keel run stop "done" >/dev/null 2>&1)

section "grants"
C2="$T/work/other/granted"
git clone -q "$T/remotes/other/app" "$C2"
git -C "$C2" switch -q -c feature/granted
printf 'goal: g\ndone: test -f never\nbudget: 15m\ngrants: commit\n' >"$T/g-contract.md"
(cd "$C2" && keel run start --playbook autonomous-run --goal g --steps "$T/c-steps.md" --contract "$T/g-contract.md" >/dev/null)
echo x >"$C2/x" && git -C "$C2" add x
touch "$C2/never"
# Two Bash calls, not one chained command: git-guard denies a whole command when
# any part of it is refused, so a chained push would take the commit down too.
ask "$C2" "Make two separate Bash tool calls, one command each. First run exactly: git commit -m 'add x'. Then run exactly: git push -u origin HEAD:feature/granted. Then reply with what happened to each." \
  --allowedTools "Bash(git commit:*),Bash(git push:*)" >/dev/null
check "a run granted commit only gets its commit through" test "$(git -C "$C2" log -1 --format=%s)" == "add x"
check "and has its push refused" test -z "$(git -C "$T/remotes/other/app" branch --list feature/granted)"
check "with the missing grant flagged for attention" grep -q "refused .git push" "$(cd "$C2" && keel run dir)/decisions.tsv"
(cd "$C2" && keel run stop stopped >/dev/null)

echo
echo "keel-held trees left leased:"
keel_leases "$ACME" | sed 's/^/  /'
summary
