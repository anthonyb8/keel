#!/usr/bin/env bash
# What pstack has changed since keel borrowed from it. upstream/pstack/ holds
# pstack's own files, untouched, at the commit in upstream/pstack/COMMIT; keel's
# versions of them live in its own folders.
#
#   dev/pstack.sh             show each borrowed file's changes, and what is new
#   dev/pstack.sh take        bring upstream/pstack/ up to date, once you have
#                             carried over what keel wants
#   dev/pstack.sh add <path>  borrow another file, by its path in pstack
#
# It reads https://github.com/cursor/plugins, or the repository in $PSTACK_REPO.
set -euo pipefail

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"
  exit "${1:-0}"
}
die() {
  echo "pstack.sh: $*" >&2
  exit 1
}

OURS="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")/upstream/pstack"
verb="${1:-show}"
case "$verb:$#" in
show:0 | show:1 | take:1 | add:2) ;;
-h:* | --help:*) usage ;;
*) usage 1 ;;
esac

clone=$(mktemp -d)
trap 'rm -rf "$clone"' EXIT
# Without file contents, so the whole history costs little.
git clone -q --filter=blob:none "${PSTACK_REPO:-https://github.com/cursor/plugins}" "$clone" || die "could not read pstack"
new=$(git -C "$clone" rev-parse HEAD)
theirs="$clone/pstack"

borrowed() { (cd "$OURS" && find . -type f ! -name COMMIT | sed 's|^\./||' | sort); }

case "$verb" in
show)
  old=$(<"$OURS/COMMIT")
  changed=0
  while IFS= read -r f; do
    if [[ ! -f "$theirs/$f" ]]; then
      echo "gone from pstack: $f"
    elif ! diff -u --label "borrowed/$f" --label "pstack/$f" "$OURS/$f" "$theirs/$f"; then
      :
    else
      continue
    fi
    changed=$((changed + 1))
  done < <(borrowed)
  echo "$changed borrowed file(s) changed since ${old:0:12}; pstack is at ${new:0:12}"
  git -C "$clone" diff --name-only --diff-filter=A "$old" HEAD -- pstack/skills pstack/agents 2>/dev/null |
    sed 's|^pstack/|new in pstack: |'
  ;;
take)
  while IFS= read -r f; do
    if [[ -f "$theirs/$f" ]]; then cp "$theirs/$f" "$OURS/$f"; else echo "gone from pstack, kept: $f"; fi
  done < <(borrowed)
  echo "$new" >"$OURS/COMMIT"
  echo "upstream/pstack is at ${new:0:12}"
  ;;
add)
  [[ -f "$theirs/$2" ]] || die "pstack has no $2"
  [[ "$new" == "$(cat "$OURS/COMMIT" 2>/dev/null || echo "$new")" ]] || die "pstack has moved on: run dev/pstack.sh, then take, first"
  mkdir -p "$(dirname "$OURS/$2")"
  cp "$theirs/$2" "$OURS/$2"
  echo "$new" >"$OURS/COMMIT"
  ;;
esac
