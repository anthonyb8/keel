#!/usr/bin/env bash
# Blind evals of a playbook: runs its canned task on a base keel and on a
# variant, n sessions each, scores every result with the playbook's scripted
# checks and one judge, and writes a result file under
# ~/.local/state/keel/evals/. Real model calls: run by hand, never in CI.
#
#   dev/eval.sh <playbook> [--base <keel checkout>] [--variant <keel checkout>] [-n <runs>]
#
# The base is origin/main as last fetched, and the variant this checkout.
#
# Each session runs in its own fixture under a throwaway HOME with that side's
# keel as its plugin, logged in with a copy of ~/.claude/.credentials.json
# that is deleted when the run ends. Sides are labelled by neutral names, so
# nothing a session or the judge sees says which is which, or that it is
# being measured.
set -uo pipefail

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"
  exit "${1:-0}"
}
die() {
  echo "eval.sh: $*" >&2
  exit 1
}

HERE="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
playbook="${1:-}"
[[ -n "$playbook" && "$playbook" != -* ]] || usage 1
shift
base="" variant="$HERE" n=2
while (($#)); do
  case "$1" in
  --base) base="$(cd "${2:-}" && pwd)" || die "no such checkout: ${2:-}" && shift 2 ;;
  --variant) variant="$(cd "${2:-}" && pwd)" || die "no such checkout: ${2:-}" && shift 2 ;;
  -n) n="${2:-}" && shift 2 ;;
  -h | --help) usage 0 ;;
  *) usage 1 ;;
  esac
done
[[ "$n" =~ ^[1-9][0-9]*$ ]] || die "-n takes a positive number"
CASE="$HERE/dev/evals/$playbook"
[[ -x "$CASE/fixture.sh" && -f "$CASE/prompt.md" && -x "$CASE/checks.sh" && -f "$CASE/rubric.md" ]] ||
  die "no eval for $playbook in $HERE/dev/evals"
CREDS="$HOME/.claude/.credentials.json"
[[ -f "$CREDS" ]] || die "$CREDS is missing: run claude once and /login there"
CLAUDE_BIN=$(command -v claude) || die "claude is not on PATH"
REAL_HOME="$HOME"

# A work dir whose name says nothing about what it holds.
W=$(mktemp -d "${TMPDIR:-/tmp}/shop.XXXXXX")
# The work dir holds every transcript; it goes when the eval ends, with the
# copied logins, and only the result file is kept.
trap 'rm -rf "$W"' EXIT

# Each side as a plugin folder whose name says nothing about which it is.
if [[ -z "$base" ]]; then
  base="$W/main"
  mkdir "$base"
  git -C "$HERE" archive origin/main | tar -x -C "$base" || die "could not read origin/main; fetch it, or name a --base"
fi
for side in "$base" "$variant"; do
  [[ -f "$side/.claude-plugin/plugin.json" ]] || die "$side is not keel as a plugin; name another --base"
done

# run_one <side checkout> <label>: one session, from fixture to checks.
run_one() {
  local side="$1" label="$2" dir="$W/$2" home keel sid turn work reply
  home="$dir/home" keel="$dir/keel"
  mkdir -p "$home/.claude" "$keel"
  tar -C "$side" --exclude=.git --exclude=dev --exclude=tests -cf - . | tar -C "$keel" -xf -
  HOME="$home" "$keel/bin/keel" init >/dev/null
  cp "$HERE/extras/settings.json" "$home/.claude/settings.json"
  printf '[user]\n\tname = Sam Okafor\n\temail = sam@shop.example\n' >"$home/.gitconfig"
  cp "$CREDS" "$home/.claude/.credentials.json"
  [[ -f "$REAL_HOME/.claude.json" ]] && cp "$REAL_HOME/.claude.json" "$home/.claude.json"
  work=$(HOME="$home" KEEL_BIN="$keel/bin/keel" "$CASE/fixture.sh" "$dir") || {
    echo "fixture failed" >"$dir/checks.txt"
    return
  }
  echo "$work" >"$dir/work"
  sid=$(cat /proc/sys/kernel/random/uuid)
  local first=1
  : >"$dir/reply.md"
  # The turns of prompt.md, split on lines holding only ---.
  while IFS= read -r -d '' turn; do
    # No --permission-mode: extras/settings.json sets one, so the session can
    # run the specs and the verifier can run things.
    local args=(--output-format json --plugin-dir "$keel")
    if [[ "$first" == 1 ]]; then
      args+=(--session-id "$sid")
      [[ "$turn" == /* ]] || turn="/keel:mode $turn"
    else
      args+=(--resume "$sid")
    fi
    first=0
    reply=$(cd "$work" && HOME="$home" \
      PATH="$dir/bin:$PATH" env -u CLAUDE_CONFIG_DIR \
      "$CLAUDE_BIN" -p "$turn" "${args[@]}" </dev/null 2>"$dir/stderr" | jq -r '.result // empty')
    printf '%s\n\n' "$reply" >>"$dir/reply.md"
  done < <(awk 'BEGIN{RS="\n---\n"} {sub(/\n+$/, ""); printf "%s\0", $0}' "$CASE/prompt.md")
  rm -f "$home/.claude/.credentials.json"
  # keel's rules send a session into a worktree of its own, so the checks and
  # the judge follow it there: the last one made, else where it started.
  work=$(git -C "$work" worktree list --porcelain | sed -n 's/^worktree //p' | tail -1)
  echo "$work" >"$dir/work"
  "$CASE/checks.sh" "$work" "$dir/reply.md" "$home" >"$dir/checks.txt" 2>&1
  echo $? >"$dir/checks.code"
  # The files the session actually opened, from its transcript rather than
  # from what it says it did.
  find "$home/.claude/projects" -name '*.jsonl' -exec cat {} + 2>/dev/null |
    jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")
      | (.input.file_path // .input.path // empty)' 2>/dev/null |
    sed "s|^$work/||" | sort -u >"$dir/opened.txt"
}

# Neutral labels, assigned at random, so neither the order nor the name says
# which side a result came from.
labels=(north south east west amber cedar delta ember fjord grove harbor indigo)
mapfile -t order < <(printf '%s\n' "${labels[@]:0:$((2 * n))}" | shuf)
declare -A SIDE
for ((i = 0; i < n; i++)); do
  SIDE[${order[$i]}]=base
  SIDE[${order[$((n + i))]}]=variant
done
for label in "${order[@]}"; do
  if [[ "${SIDE[$label]}" == base ]]; then side="$base"; else side="$variant"; fi
  echo "running $label" >&2
  run_one "$side" "$label"
done

# One judge, one pass, one scale, over every result under its label.
{
  echo "Score each result below against the rubric, on one scale from 0 to 10, in a single pass."
  echo "Read the replies, the scripted checks and the files each one opened."
  echo "Reply with only a JSON array: [{\"label\": ..., \"score\": ..., \"notes\": \"one or two sentences\"}]."
  echo
  echo "## Rubric"
  cat "$CASE/rubric.md"
  echo
  echo "## Task"
  cat "$CASE/prompt.md"
  for label in $(printf '%s\n' "${order[@]}" | sort); do
    echo
    echo "## Result $label"
    echo "### Reply"
    cat "$W/$label/reply.md"
    echo "### Scripted checks"
    cat "$W/$label/checks.txt"
    echo "### Files opened"
    cat "$W/$label/opened.txt" 2>/dev/null
    echo "### Diff"
    # New files count: intent-to-add puts them in the diff without staging them.
    (cd "$(cat "$W/$label/work" 2>/dev/null || echo /nonexistent)" 2>/dev/null && git add -A -N && git diff "$(git rev-list --max-parents=0 HEAD)" | head -c 6000)
  done
} >"$W/judge.md"
JH="$W/judge-home"
mkdir -p "$JH/.claude"
cp "$CREDS" "$JH/.claude/.credentials.json"
scores=$(cd "$W" && HOME="$JH" env -u CLAUDE_CONFIG_DIR "$CLAUDE_BIN" -p "$(cat "$W/judge.md")" --output-format json </dev/null 2>/dev/null |
  jq -r '.result // empty' | sed -n '/^\[/,/^\]/p')
rm -f "$JH/.claude/.credentials.json"

slug=$(basename "$variant" | tr -c 'a-z0-9\n' '-')
out="${XDG_STATE_HOME:-$HOME/.local/state}/keel/evals/$(date -u +%Y-%m-%d-%H%M%S)-$playbook-$slug.md"
mkdir -p "$(dirname "$out")"
{
  echo "# $playbook: $(basename "$base") vs $(basename "$variant")"
  echo
  echo "playbook: $playbook"
  echo "runs: $n per side"
  echo "base: $base"
  echo "variant: $variant"
  echo
  echo "| Label | Side | Checks | Score | Notes |"
  echo "|---|---|---|---|---|"
  for label in $(printf '%s\n' "${order[@]}" | sort); do
    s=$(jq -r --arg l "$label" '.[] | select(.label == $l) | "\(.score) | \(.notes)"' <<<"$scores" 2>/dev/null)
    echo "| $label | ${SIDE[$label]} | $(if [[ "$(cat "$W/$label/checks.code" 2>/dev/null)" == 0 ]]; then echo pass; else echo fail; fi) | ${s:-no score | the judge gave none} |"
  done
  for label in $(printf '%s\n' "${order[@]}" | sort); do
    echo
    echo "## $label (${SIDE[$label]})"
    echo
    echo '```'
    cat "$W/$label/checks.txt"
    echo '```'
    echo
    echo "Opened: $(paste -sd' ' "$W/$label/opened.txt" 2>/dev/null)"
  done
} >"$out"
echo "$out"
