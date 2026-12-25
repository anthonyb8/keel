#!/usr/bin/env bash
# Moves a machine from the keel install.sh put in place, before keel was a
# plugin, to the plugin. Install the plugin first; until this runs, its hooks
# do nothing beside the old ones.
#
#   switch.sh          say what would change, and change nothing
#   switch.sh --run    change it, and print how to go back
#
# It takes the old hooks out of your settings, removes the links to the old
# skills and agents, points your CLAUDE.md at ~/.keel/you/CLAUDE.md, and puts
# copies of extras/ where links into the old keel were. Your permissions,
# ~/.keel/you, chats and logins stay as they are, and so does the old keel in
# ~/.keel/versions, which is what going back runs.
set -euo pipefail

EXTRAS="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
CONFIG="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
OLD="$HOME/.keel/current"
RUN=""
case "${1:-}" in
--run) RUN=1 ;;
"") ;;
*)
  awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"
  exit 1
  ;;
esac

die() {
  echo "switch.sh: $*" >&2
  exit 1
}

# step <what it does> <command...>
step() {
  echo "$1"
  [[ -z "$RUN" ]] || "${@:2}"
}

old_link() { [[ -L "$1" && "$(readlink "$1")" == "$OLD/"* ]]; }

# Written through the link, since settings.json may be one into ~/.keel/you.
drop_hooks() {
  local kept
  kept=$(jq 'def olds: (.command // "") | contains(".local/bin/keel\" hook");
    .hooks |= (with_entries(.value |= (map(.hooks |= map(select(olds | not))) | map(select(.hooks != []))))
      | with_entries(select(.value != [])))' "$1")
  cp "$1" "$HOME/.keel/settings.before-plugin.json"
  printf '%s\n' "$kept" >"$1"
}

copy_over() { # copy_over <file in extras> <path>
  rm "$2"
  cp "$EXTRAS/$1" "$2"
}

[[ -L "$OLD" ]] || die "no keel from install.sh here: there is nothing to switch from"
"$EXTRAS/keel" version >/dev/null || die "install the plugin first"
[[ -f "$HOME/.keel/you/CLAUDE.md" ]] || die "$HOME/.keel/you/CLAUDE.md, your own rules, is not there"
jq -e . "$CONFIG/settings.json" >/dev/null || die "$CONFIG/settings.json is not valid JSON"

[[ -n "$RUN" ]] || echo "Would do this; --run does it:"
grep -qF '.local/bin/keel\" hook' "$CONFIG/settings.json" &&
  step "take the old keel's hooks out of $CONFIG/settings.json" drop_hooks "$CONFIG/settings.json"
for l in "$CONFIG"/skills/* "$CONFIG"/agents/*; do
  old_link "$l" && step "remove the link $l" rm "$l"
done
old_link "$CONFIG/CLAUDE.md" &&
  step "point $CONFIG/CLAUDE.md at your own rules" ln -sfn "$HOME/.keel/you/CLAUDE.md" "$CONFIG/CLAUDE.md"
old_link "$HOME/.local/bin/keel" && step "copy keel to $HOME/.local/bin" copy_over keel "$HOME/.local/bin/keel"
old_link "$HOME/.local/bin/devproxy" &&
  step "remove the link $HOME/.local/bin/devproxy, which the plugin does not have" rm "$HOME/.local/bin/devproxy"
old_link "$HOME/.config/treehouse/config.toml" &&
  step "copy treehouse's config to $HOME/.config/treehouse" copy_over treehouse.toml "$HOME/.config/treehouse/config.toml"
if grep -qE '^[^#]*keel/current/rails/shell/keel\.zsh' "$HOME/.zshrc" 2>/dev/null; then
  step "copy th, thr, tt and ttr to $HOME/.keel/keel.zsh" cp "$EXTRAS/keel.zsh" "$HOME/.keel/keel.zsh"
  echo "yours to do: in $HOME/.zshrc, change the line that sources keel.zsh to: source ~/.keel/keel.zsh"
fi
[[ -z "$RUN" ]] || cat <<EOF
Done. Start a new claude session, then type /keel:mode.
To go back, disable the plugin with /plugin, then run:
  $OLD/install.sh
  $OLD/install.sh --global --step 1
  $OLD/install.sh --global --step 2
EOF
