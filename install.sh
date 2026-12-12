#!/usr/bin/env bash
# Make this copy of keel the one every session runs: point ~/.keel/current at
# it, and every live path keel owns at its file through ~/.keel/current, so
# the next switch is that one link. The personal paths point at ~/.keel/you.
# Idempotent: safe to re-run, and re-running repairs a link an application
# replaced with a regular file. `keel update`, `keel rollback` and `keel use`
# all switch by running the target copy's install.sh.
#
#   install.sh                         link everything
#   install.sh --check                 report drift without changing anything
#   install.sh --global                say what each step of the switch from harness
#                                      would do, and run none of them
#   install.sh --global --step <n>     run step n of the switch, 1 to 4, and print
#                                      how to undo it; docs/switch.md
#   install.sh --global [--step <n>] --check
#                                      report whether each step, or step n, is done
#
# Without --global, keel owns ~/.keel and ~/.local/bin/keel, and writes
# nothing else: harness's paths stay exactly as they are. --global's steps
# take over harness's paths one at a time: 1 Claude Code (~/.claude, and the
# tools in ~/.local/bin), 2 treehouse's config, 3 the shell line in ~/.zshrc,
# 4 treetop's config; 3 and 4 only print the lines to change. A displaced
# regular file is kept next to its live path as <name>.bak.
#
# ~/.keel/you holds the user's own rules, voice, opinions and settings, made by
# `keel init` when it is missing and never overwritten. keel's settings are
# merged into ~/.keel/you/settings.json rather than linked, since Claude Code
# writes to that file itself. Each skill in ~/.keel/you/skills is linked
# beside keel's, unless keel has one of its name.
set -uo pipefail

# The real path, so running ~/.keel/current/install.sh never points current at itself.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CONFIG="$HOME/.keel/claude"
YOU="$HOME/.keel/you"
# The keel settings last merged into the user's, so the next merge knows which
# entries are keel's to take out.
MERGED="$HOME/.keel/rails.json"
# The copy of keel sessions run, and the one it replaced, for `keel rollback`.
CURRENT="$HOME/.keel/current"
PREVIOUS="$HOME/.keel/previous"
# harness's checkout, where the shim and the undo lines point.
HARNESS="$HOME/harness"
MODE="link"
DRIFT=0
GLOBAL=0
STEP=""

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"
  exit "${1:-0}"
}

PAIRS=(
  "$CURRENT/rules/keel.md|$CONFIG/CLAUDE.md"
  "$YOU/OPINIONS.md|$CONFIG/OPINIONS.md"
  "$YOU/VOICE.md|$CONFIG/VOICE.md"
  "$YOU/settings.json|$CONFIG/settings.json"
  "$CURRENT/rails/bin/keel|$HOME/.local/bin/keel"
  "$CURRENT/method|$HOME/.keel/method"
  "$CURRENT/trust|$HOME/.keel/trust"
)

# Each skill and agent is linked on its own into real directories, so what
# Claude Code installs there never lands in the repository.
method_pairs() {
  local s a
  for s in "$ROOT"/method/skills/*/ "$ROOT"/trust/skills/*/ "$ROOT"/learning/skills/*/; do
    [[ -f "$s/SKILL.md" ]] || continue
    s="${s%/}"
    echo "$CURRENT/${s#"$ROOT"/}|$CONFIG/skills/$(basename "$s")"
  done
  for a in "$ROOT"/method/agents/*.md; do
    [[ -f "$a" ]] || continue
    echo "$CURRENT/${a#"$ROOT"/}|$CONFIG/agents/$(basename "$a")"
  done
  # Your own skills, from ~/.keel/you/skills, beside keel's. One named like a
  # keel skill is left out, so keel's always wins.
  for s in "$YOU"/skills/*/; do
    [[ -f "$s/SKILL.md" ]] || continue
    s="${s%/}"
    if [[ -d "$ROOT/method/skills/${s##*/}" || -d "$ROOT/trust/skills/${s##*/}" || -d "$ROOT/learning/skills/${s##*/}" ]]; then
      echo "skipped  $s: keel has a skill of that name" >&2
      continue
    fi
    echo "$s|$CONFIG/skills/${s##*/}"
  done
}

# A skill or agent dropped from the repository leaves a dangling link behind.
prune() {
  local l
  for l in "$CONFIG"/skills/* "$CONFIG"/agents/*; do
    [[ -L "$l" && ! -e "$l" ]] || continue
    if [[ "$MODE" == check ]]; then
      echo "DANGLING: $l"
      DRIFT=$((DRIFT + 1))
    else
      rm "$l"
      echo "removed  $l (it is gone from the repository)"
    fi
  done
}

link_one() {
  local repo="$1" live="$2"
  if [[ -L "$live" && "$(readlink "$live")" == "$repo" ]]; then
    return
  fi
  if [[ "$MODE" == check ]]; then
    if [[ -L "$live" ]]; then
      echo "WRONG LINK: $live -> $(readlink "$live")"
    elif [[ -e "$live" ]]; then
      echo "NOT LINKED: $live is a regular file"
    else
      echo "MISSING: $live"
    fi
    DRIFT=$((DRIFT + 1))
    return
  fi
  mkdir -p "$(dirname "$live")"
  if [[ -L "$live" ]]; then
    echo "relinked $live (was -> $(readlink "$live"))"
    rm "$live"
  elif [[ -e "$live" ]]; then
    rm -rf "$live.bak"
    mv "$live" "$live.bak"
    echo "linked   $live (previous copy at $live.bak)"
  else
    echo "linked   $live"
  fi
  ln -s "$repo" "$live"
}

# Merges keel's settings into the user's in three steps: take out what the
# previous keel settings added, keep everything else, add the new ones. Lists
# are sets: an entry keel no longer has goes, and the user's own entries and
# Claude Code's writes stay. A value keel sets is the user's once they change
# it. Running with the settings of an older keel undoes a newer one's.
# shellcheck disable=SC2016 # a jq program, its $names are jq's
MERGE_JQ='
def has_entry($x): any(.[]; . == $x);
def strip($o):
  if type == "object" and ($o | type) == "object" then
    with_entries(.key as $k | if $o | has($k) then .value |= strip($o[$k]) else . end)
    | with_entries(select(.value != null))
  elif type == "array" and ($o | type) == "array" then
    map(select(. as $x | $o | has_entry($x) | not))
  elif . == $o then null
  else . end;
def add($n):
  if type == "object" and ($n | type) == "object" then
    reduce ($n | keys_unsorted[]) as $k (.; if has($k) then .[$k] |= add($n[$k]) else .[$k] = $n[$k] end)
  elif type == "array" and ($n | type) == "array" then
    . as $l | . + [$n[] | select(. as $x | $l | has_entry($x) | not)]
  else . end;
strip($old) | add($new)
'

# Whether step 1 of the switch is in effect: ~/.claude is keel's config dir.
switched() { [[ "$HOME/.claude" -ef "$CONFIG" ]]; }

# keel's settings as they are merged. Before the switch they exclude
# ~/.claude/CLAUDE.md, harness's rules, which Claude Code would otherwise read
# as a project file in every session under the home directory. After it that
# path is keel's own rules, so the exclusion goes, and is back once step 1 is
# undone and install.sh runs again.
keel_settings() {
  if switched; then
    jq 'del(.claudeMdExcludes)' "$ROOT/rails/settings.json"
  else
    cat "$ROOT/rails/settings.json"
  fi
}

merge_settings() {
  local live="$YOU/settings.json" old='{}' new want tmp
  [[ -f "$MERGED" ]] && old=$(cat "$MERGED")
  new=$(keel_settings)
  if ! want=$(jq --argjson old "$old" --argjson new "$new" "$MERGE_JQ" "$live"); then
    echo "BROKEN: $live is not valid JSON; fix it and run install.sh again" >&2
    DRIFT=$((DRIFT + 1))
    return
  fi
  if [[ "$(jq -S . <<<"$want")" == "$(jq -S . "$live")" && "$new" == "$old" ]]; then
    return
  fi
  if [[ "$MODE" == check ]]; then
    echo "NOT MERGED: keel's settings into $live"
    DRIFT=$((DRIFT + 1))
    return
  fi
  tmp=$(mktemp "$live.XXXXXX")
  echo "$want" >"$tmp" && mv "$tmp" "$live"
  echo "$new" >"$MERGED"
  echo "merged   keel's settings into $live"
}

# Swaps ~/.keel/current to this copy in one rename, so no session ever sees it
# missing, and keeps the copy it replaced as ~/.keel/previous.
switch_current() {
  local was tmp
  was=$(readlink "$CURRENT" 2>/dev/null) || was=""
  [[ "$was" == "$ROOT" ]] && return
  if [[ "$MODE" == check ]]; then
    echo "NOT CURRENT: $CURRENT -> ${was:-nothing}, not $ROOT"
    DRIFT=$((DRIFT + 1))
    return
  fi
  mkdir -p "$(dirname "$CURRENT")"
  if [[ -n "$was" ]]; then
    tmp="$PREVIOUS.$$"
    ln -sfn "$was" "$tmp" && mv -T "$tmp" "$PREVIOUS"
  fi
  tmp="$CURRENT.$$"
  ln -sfn "$ROOT" "$tmp" && mv -T "$tmp" "$CURRENT"
  echo "current  $CURRENT -> $ROOT"
}

# The switch from harness, install.sh --global; docs/switch.md.

STEP_NAMES=("" "Claude Code" "treehouse" "shell" "treetop")
STEP_DOES=(""
  "moves ~/.claude to ~/.claude-harness and ~/.claude.json to ~/.claude-harness.json, links ~/.claude to ~/.keel/claude, copies ~/.keel/claude/.claude.json to ~/.claude.json, links keel's devproxy and the harness shim into ~/.local/bin, removes harness's agent-fanout and handoff links there, and drops claudeMdExcludes from your settings; refuses while any process uses ~/.claude"
  "links ~/.config/treehouse/config.toml to keel's, whose post_create runs keel provision"
  "prints the line of ~/.zshrc to change so it sources keel's shell file in place of harness's; edits nothing"
  "prints the lines of ~/.config/treetop/config.toml to change so its hooks run keel and it reads sessions from ~/.claude alone; edits nothing"
)
ZSHRC="$HOME/.zshrc"
TREETOP="$HOME/.config/treetop/config.toml"
KEEL_ZSH='[[ -f ~/.keel/current/rails/shell/keel.zsh ]] && source ~/.keel/current/rails/shell/keel.zsh'

refuse() {
  echo "install.sh: $*" >&2
  exit 1
}

# Step 1 failing after it moved harness's files: say where they are, since a
# second run refuses while they sit there.
half() {
  refuse "$*
step 1 stopped part way. harness's files are in $HOME/.claude-harness and $HOME/.claude-harness.json, if it had them;
move them back to $HOME/.claude and $HOME/.claude.json once those paths are free, then run step 1 again."
}

# A command's words quoted so it can be pasted as it is.
quote() {
  local s
  s=$(printf '%q ' "$@")
  printf '%s' "${s% }"
}

# One undo command, quoted so it can be pasted as it is.
say_cmd() {
  echo "  $(quote "$@")"
}

# Undo commands as one, chained with &&, so pasting it stops at the first that
# fails rather than run the rest on a state they were not written for.
say_chain() {
  local i last=$(($# - 1)) cmds=("$@")
  for i in "${!cmds[@]}"; do
    if ((i < last)); then echo "  ${cmds[i]} &&"; else echo "  ${cmds[i]}"; fi
  done
}

# Every process with a file open, or its working directory, under a directory,
# as "pid command line". On Linux it reads /proc, which needs nothing installed
# and is quick where lsof +D walks every file in the tree; elsewhere it asks lsof.
holders() {
  local dir pid
  dir=$(cd "$1" 2>/dev/null && pwd -P) || return 0
  if [[ -d /proc/self/fd ]]; then
    find /proc/[0-9]*/fd/ /proc/[0-9]*/cwd -maxdepth 1 \( -lname "$dir" -o -lname "$dir/*" \) 2>/dev/null |
      cut -d/ -f3 | sort -un | while read -r pid; do
      echo "$pid $(tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline")"
    done
  elif command -v lsof >/dev/null; then
    lsof -t +D "$dir" 2>/dev/null | sort -un | while read -r pid; do
      echo "$pid $(ps -o args= -p "$pid")"
    done
  else
    echo "? neither /proc nor lsof is here to tell which processes use $dir"
  fi
}

# Every Claude Code process whose config dir is ~/.claude, as "pid command
# line": a session sitting idle holds no file open there, so holders misses
# it, yet it would go on writing to ~/.claude and ~/.claude.json once they are
# keel's. Sessions on keel's config dir are not counted. Linux only, through
# /proc; elsewhere stopping every harness session is on you.
claude_sessions() {
  local d a0 a1 kv cfg home
  for d in /proc/[0-9]*; do
    a0="" a1="" cfg="" home=""
    { IFS= read -r -d '' a0 && IFS= read -r -d '' a1; } 2>/dev/null <"$d/cmdline"
    [[ "${a0##*/}" == claude || "${a1##*/}" == claude || "$(readlink "$d/exe" 2>/dev/null)" == */claude/versions/* ]] ||
      continue
    while IFS= read -r -d '' kv; do
      case "$kv" in
      CLAUDE_CONFIG_DIR=*) cfg=${kv#*=} ;;
      HOME=*) home=${kv#*=} ;;
      esac
    done <"$d/environ" 2>/dev/null
    [[ -n "$cfg$home" && "${cfg:-$home/.claude}" -ef "$HOME/.claude" ]] &&
      echo "${d#/proc/} $(tr '\0' ' ' 2>/dev/null <"$d/cmdline")"
  done
  return 0
}

# Step 1: ~/.claude becomes keel's config dir, so a plain claude runs on keel
# with keel's login, chats, memory and jobs, none of them copied. harness's
# ~/.claude and ~/.claude.json are moved aside, never deleted. ~/.claude.json
# is copied rather than linked: Claude Code saves it by renaming a temp file
# over it, which would turn a link back into a file.
step1() {
  local p tool held
  if switched; then
    :
  elif [[ "$MODE" == check ]]; then
    echo "NOT SWITCHED: $HOME/.claude is not a link to $CONFIG"
    DRIFT=$((DRIFT + 1))
  else
    for p in "$HOME/.claude-harness" "$HOME/.claude-harness.json"; do
      [[ -e "$p" || -L "$p" ]] && refuse "$p is already there, so harness's copy has nowhere to go; move it away first"
    done
    if [[ -e "$HOME/.claude" || -L "$HOME/.claude" ]]; then
      held=$({
        holders "$HOME/.claude"
        claude_sessions
      } | sort -u)
      [[ -z "$held" ]] || refuse "these processes use $HOME/.claude; stop them and run step 1 again:
$held"
      mv "$HOME/.claude" "$HOME/.claude-harness" || refuse "could not move $HOME/.claude"
      echo "moved    $HOME/.claude to $HOME/.claude-harness"
    fi
    # -L too: cp below would write through a dangling link.
    if [[ -e "$HOME/.claude.json" || -L "$HOME/.claude.json" ]]; then
      mv "$HOME/.claude.json" "$HOME/.claude-harness.json" || half "could not move $HOME/.claude.json"
      echo "moved    $HOME/.claude.json to $HOME/.claude-harness.json"
    fi
    # ln would put the link inside a ~/.claude made again since the move.
    [[ -e "$HOME/.claude" || -L "$HOME/.claude" ]] && half "something made $HOME/.claude again after the move"
    ln -s "$CONFIG" "$HOME/.claude" || half "could not link $HOME/.claude to $CONFIG"
    echo "linked   $HOME/.claude -> $CONFIG"
    if [[ -f "$CONFIG/.claude.json" ]]; then
      cp -p "$CONFIG/.claude.json" "$HOME/.claude.json" && echo "copied   $CONFIG/.claude.json to $HOME/.claude.json"
    fi
  fi
  link_one "$CURRENT/rails/bin/devproxy" "$HOME/.local/bin/devproxy"
  # The shim logs who still calls harness for the week before it is archived.
  [[ -e "$HARNESS/bin/harness" ]] && link_one "$CURRENT/rails/bin/harness-shim" "$HOME/.local/bin/harness"
  # treetop's N and handoffs cover these two, so keel has no copy of them.
  for tool in agent-fanout handoff; do
    p="$HOME/.local/bin/$tool"
    [[ -L "$p" && "$(readlink "$p")" == "$HARNESS"/* ]] || continue
    if [[ "$MODE" == check ]]; then
      echo "LEFT OVER: $p -> $(readlink "$p")"
      DRIFT=$((DRIFT + 1))
    else
      rm "$p" && echo "removed  $p"
    fi
  done
  [[ -f "$YOU/settings.json" ]] && merge_settings
}

# One command: were ~/.claude a real folder again, its rm would fail and a mv
# after it would put harness's folder inside it.
undo1() {
  local tool cmds=()
  cmds+=("$(quote rm "$HOME/.claude")")
  # What a plain claude saved while switched goes back to keel's own copy,
  # checked when the undo runs: claude makes the file if step 1 copied none.
  cmds+=("if [ -e $(quote "$HOME/.claude.json") ]; then $(quote mv "$HOME/.claude.json" "$CONFIG/.claude.json"); fi")
  [[ -e "$HOME/.claude-harness" ]] && cmds+=("$(quote mv "$HOME/.claude-harness" "$HOME/.claude")")
  [[ -e "$HOME/.claude-harness.json" ]] && cmds+=("$(quote mv "$HOME/.claude-harness.json" "$HOME/.claude.json")")
  for tool in harness devproxy agent-fanout handoff; do
    [[ -e "$HARNESS/bin/$tool" ]] && cmds+=("$(quote ln -sfn "$HARNESS/bin/$tool" "$HOME/.local/bin/$tool")")
  done
  cmds+=("$(quote "$CURRENT/install.sh")")
  echo "To undo step 1, with no claude session running, paste this one command; it stops at the first part that fails:"
  say_chain "${cmds[@]}"
}

# Step 2: new pool trees are provisioned by keel.
step2() {
  link_one "$CURRENT/rails/treehouse/config.toml" "$HOME/.config/treehouse/config.toml"
}

undo2() {
  echo "To undo step 2:"
  say_cmd ln -sfn "$HARNESS/treehouse/config.toml" "$HOME/.config/treehouse/config.toml"
  [[ -e "$HOME/.config/treehouse/config.toml.bak" ]] &&
    echo "  or, to put back the file step 2 displaced, mv it back from $HOME/.config/treehouse/config.toml.bak"
  echo "  $HARNESS/install.sh relinks it too, but only once step 1 is undone: until then it would link harness's files into $CONFIG."
}

# Step 3: th, thr, tt and ttr call keel. ~/.zshrc is the user's file, so the
# line is printed, never edited.
step3() {
  local old n line
  old=$(grep -n -E '^[^#]*harness/shell/harness\.zsh' "$ZSHRC" 2>/dev/null)
  if [[ -z "$old" ]] && grep -q -E '^[^#]*rails/shell/keel\.zsh' "$ZSHRC" 2>/dev/null; then
    [[ "$MODE" == check ]] || echo "$ZSHRC already sources keel's shell file."
    return
  fi
  if [[ "$MODE" == check ]]; then
    echo "NOT SWITCHED: $ZSHRC does not source keel's rails/shell/keel.zsh in place of harness.zsh"
    DRIFT=$((DRIFT + 1))
    return
  fi
  echo "Change $ZSHRC yourself, then open a new shell; install.sh never edits it:"
  if [[ -z "$old" ]]; then
    echo "  add:  $KEEL_ZSH"
    return
  fi
  while IFS=: read -r n line; do
    echo "  line $n: $line"
    echo "  to:     $KEEL_ZSH"
  done <<<"$old"
}

undo3() {
  echo "To undo step 3, change that line of $ZSHRC back to:"
  echo "  [[ -f ~/harness/shell/harness.zsh ]] && source ~/harness/shell/harness.zsh"
}

# Step 4: treetop's hooks run keel, and it reads sessions from ~/.claude
# alone: after step 1 that is keel's config dir, so listing ~/.keel/claude too
# would show every session twice. The file is the user's, so the lines are
# printed, never edited.
step4() {
  local lines n line
  [[ -f "$TREETOP" ]] &&
    lines=$(grep -n -E '^[[:space:]]*((on_return|on_catch_up)[[:space:]]*=.*"harness"|config_dirs[[:space:]]*=)' "$TREETOP" |
      grep -v -F 'config_dirs = ["~/.claude"]')
  if [[ -z "${lines:-}" ]]; then
    [[ "$MODE" == check ]] || echo "$TREETOP has nothing left to change."
    return
  fi
  if [[ "$MODE" == check ]]; then
    echo "NOT SWITCHED: $TREETOP still runs harness or reads sessions from more than ~/.claude"
    DRIFT=$((DRIFT + 1))
    return
  fi
  echo "Change these lines of $TREETOP yourself; install.sh never edits it:"
  while IFS=: read -r n line; do
    echo "  line $n: $line"
    if [[ "$line" == *config_dirs* ]]; then
      echo '  to:     config_dirs = ["~/.claude"]'
    else
      echo "  to:     ${line//\"harness\"/\"keel\"}"
    fi
  done <<<"$lines"
}

undo4() {
  echo "To undo step 4, put back the lines of $TREETOP as they were above: \"harness\" in place of \"keel\" in its hooks,"
  echo '  and config_dirs = ["~/.keel/claude", "~/.claude"] if you had both.'
}

# Whether step n is done, checked without printing or counting anything.
step_done() {
  local MODE=check DRIFT=0
  "step$1" >/dev/null 2>&1
  ((DRIFT == 0))
}

# A bare --global only says what each step would do: step 1 moves every
# claude session onto keel, and is proved on its own before steps 2 to 4.
plan() {
  local n state
  echo "install.sh --global runs a step only when --step names it, so step 1 can be proved on its own before steps 2 to 4; docs/switch.md."
  for n in 1 2 3 4; do
    if step_done "$n"; then state="done"; else state="not done"; fi
    echo
    echo "step $n, ${STEP_NAMES[n]}: $state"
    echo "  ${STEP_DOES[n]}"
    echo "  run: $ROOT/install.sh --global --step $n"
  done
}

global() {
  local n before steps=(1 2 3 4)
  [[ -d "$CONFIG" && -e "$CURRENT/rails/bin/harness-shim" ]] ||
    refuse "the keel at $CURRENT has no switch, or keel is not installed: run install.sh, or keel update, first"
  if [[ -z "$STEP" && "$MODE" != check ]]; then
    plan
    return 0
  fi
  [[ -n "$STEP" ]] && steps=("$STEP")
  for n in "${steps[@]}"; do
    if [[ "$MODE" == check ]]; then
      before=$DRIFT
      "step$n"
      if ((DRIFT == before)); then
        echo "step $n, ${STEP_NAMES[n]}: done"
      else
        echo "step $n, ${STEP_NAMES[n]}: not done"
      fi
    else
      "step$n"
      echo
      "undo$n"
    fi
  done
  [[ "$DRIFT" -eq 0 ]]
}

while (($#)); do
  case "$1" in
  -h | --help) usage 0 ;;
  --check) MODE=check ;;
  --global) GLOBAL=1 ;;
  --step)
    [[ "${2:-}" =~ ^[1-4]$ ]] || usage 1
    STEP="$2"
    shift
    ;;
  *) usage 1 ;;
  esac
  shift
done
[[ -z "$STEP" || "$GLOBAL" == 1 ]] || usage 1
if [[ "$GLOBAL" == 1 ]]; then
  global
  exit
fi

if [[ "$MODE" == check ]]; then
  for f in "$ROOT"/templates/you/*; do
    [[ -e "$YOU/${f##*/}" ]] && continue
    echo "MISSING: $YOU/${f##*/}, which \`keel init\` makes"
    DRIFT=$((DRIFT + 1))
  done
else
  "$ROOT/rails/bin/keel" init
fi
[[ -f "$YOU/settings.json" ]] && merge_settings
switch_current

for pair in "${PAIRS[@]}"; do
  link_one "${pair%%|*}" "${pair##*|}"
done
while IFS= read -r pair; do
  link_one "${pair%%|*}" "${pair##*|}"
done < <(method_pairs)
prune

[[ "$MODE" == check ]] && echo "$DRIFT item(s) need attention."
[[ "$DRIFT" -eq 0 ]]
