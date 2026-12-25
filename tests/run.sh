#!/usr/bin/env bash
# Exercises keel end to end against throwaway repositories, a throwaway
# treehouse pool and a throwaway repo config, under a temporary HOME seeded with a
# fake harness install, so nothing on the machine is touched. Needs bash, git,
# jq, curl, python3 and treehouse; no Claude calls: a stub stands in for claude.
#
#   tests/run.sh
# shellcheck disable=SC2016,SC2088 # expected text holds a literal $, ~ and backticks
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/keel-test.XXXXXX")" || exit 1
export T
trap 'rm -rf "$T"' EXIT
# A fixture path left empty must never name the checkout the suite started
# from: from $T, `git -C ""` finds no repository and fails instead of
# committing there.
cd "$T" || exit 1

# shellcheck source=tests/lib.sh
source "$ROOT/tests/lib.sh"

export HOME="$T/home"
# A run from inside a keel session must not inherit its config dir.
unset CLAUDE_CONFIG_DIR
mkdir -p "$HOME" "$T/stubs"
export PATH="$T/stubs:$HOME/.local/bin:$PATH"
K="$HOME/.local/bin/keel"

# claude, replaced by a stub that reports what it was started with.
cat >"$T/stubs/claude" <<'STUB'
#!/usr/bin/env bash
echo "config=${CLAUDE_CONFIG_DIR:-}"
printf 'arg=%s\n' "$@"
STUB
chmod +x "$T/stubs/claude"

section "install"
seed_harness
before=$(snapshot_harness)
out=$("$ROOT/install.sh")
eq "install writes only under ~/.keel and ~/.local/bin/keel" "" \
  "$(grep -v -e "^linked   $HOME/.keel/" -e "^wrote    $HOME/.keel/you/" -e "^git init $HOME/.keel/you\$" \
    -e "^current  $HOME/.keel/current -> $ROOT\$" \
    -e "^merged   keel's settings into $HOME/.keel/you/settings.json\$" -e "^linked   $HOME/.local/bin/keel\$" <<<"$out")"
eq "running install again changes nothing" "" "$("$ROOT/install.sh")"
check "--check is clean after install" "$ROOT/install.sh" --check
check "settings.json is valid JSON, or Claude Code would drop every permission" jq empty "$HOME/.keel/claude/settings.json"
# A hook left out never fires, and one that runs harness acts on harness's
# trees: each event must reach the keel hook that handles it, and only that.
eq "settings wire each hook event to keel's hook for it, never harness's" \
  "$(printf '%s\n' 'PostToolUse handback' 'PreToolUse git-guard' 'SessionStart context' 'Stop stop' 'SubagentStart context' 'SubagentStop subagent-stop' 'WorktreeCreate worktree-create' 'WorktreeRemove worktree-remove')" \
  "$(jq -r '.hooks | to_entries[] | .key + " " + (.value[].hooks[].command | ltrimstr("\"$HOME/.local/bin/keel\" hook "))' "$HOME/.keel/claude/settings.json" | sort)"
eq "git-guard guards Bash and blocks the command when it cannot run" "Bash block" \
  "$(jq -r '.hooks.PreToolUse[0] | "\(.matcher) \(.hooks[0].onFailure)"' "$HOME/.keel/claude/settings.json")"
# A keel session under the home directory would otherwise load harness's
# ~/.claude/CLAUDE.md as a project file: Claude Code reads .claude/CLAUDE.md
# in every directory above the one it starts in.
excludes() { jq -r '.claudeMdExcludes[]' "$HOME/.keel/claude/settings.json"; }
excluded() { # excluded <path> -> whether some pattern matches it, a * within one segment as Claude Code's globs match
  local pattern i
  local -a path parts
  IFS=/ read -r -a path <<<"$1"
  while IFS= read -r pattern; do
    IFS=/ read -r -a parts <<<"$pattern"
    [[ ${#parts[@]} -eq ${#path[@]} ]] || continue
    for i in "${!parts[@]}"; do
      # shellcheck disable=SC2053 # each part is a glob on purpose
      [[ "${path[i]}" == ${parts[i]} ]] || continue 2
    done
    return 0
  done < <(excludes)
  return 1
}
check "settings leave out a Linux home's own .claude/CLAUDE.md" excluded /home/someone/.claude/CLAUDE.md
check "and a macOS home's" excluded /Users/someone/.claude/CLAUDE.md
refute "but never a repository's .claude/CLAUDE.md" excluded /home/someone/app/.claude/CLAUDE.md
refute "nor its own CLAUDE.md" excluded /home/someone/app/CLAUDE.md
rm "$HOME/.keel/claude/CLAUDE.md"
out=$("$ROOT/install.sh" --check)
refute "--check fails on a removed link" "$ROOT/install.sh" --check
check "and names it MISSING" grep -qx "MISSING: $HOME/.keel/claude/CLAUDE.md" <<<"$out"
"$ROOT/install.sh" >/dev/null
eq "install puts it back" "$HOME/.keel/current/rules/keel.md" "$(readlink "$HOME/.keel/claude/CLAUDE.md")"
eq "install links every skill in method/, trust/ and learning/" "$(for d in "$ROOT"/method/skills/*/ "$ROOT"/trust/skills/*/ "$ROOT"/learning/skills/*/; do basename "$d"; done | sort)" "$(ls "$HOME/.keel/claude/skills")"
eq "each to its directory in the repository, through ~/.keel/current" "$HOME/.keel/current/method/skills/keel-spec" "$(readlink "$HOME/.keel/claude/skills/keel-spec")"
eq "and the keel-agent subagent" "$HOME/.keel/current/method/agents/keel-agent.md" "$(readlink "$HOME/.keel/claude/agents/keel-agent.md")"
check "and method/, where the router and skills read playbooks by an absolute path" test -f "$HOME/.keel/method/playbooks/issue.md"
ln -s "$T/gone" "$HOME/.keel/claude/skills/gone"
out=$("$ROOT/install.sh" --check)
refute "--check fails on a skill gone from the repository" "$ROOT/install.sh" --check
check "and names it DANGLING" grep -qx "DANGLING: $HOME/.keel/claude/skills/gone" <<<"$out"
"$ROOT/install.sh" >/dev/null
check "and install removes its link" test ! -L "$HOME/.keel/claude/skills/gone"
echo stale >"$HOME/.keel/claude/VOICE.md.tmp" && mv "$HOME/.keel/claude/VOICE.md.tmp" "$HOME/.keel/claude/VOICE.md"
"$ROOT/install.sh" >/dev/null
eq "a link replaced with a file is relinked" "$HOME/.keel/you/VOICE.md" "$(readlink "$HOME/.keel/claude/VOICE.md")"
eq "and the file is kept as .bak" "stale" "$(cat "$HOME/.keel/claude/VOICE.md.bak")"
# One skill of yours named like keel's in each of method/, trust/ and learning/.
clash=(method/skills/keel-spec trust/skills/keel-verify learning/skills/keel-reflect)
mkdir -p "$HOME/.keel/you/skills/mine"
echo "# mine" >"$HOME/.keel/you/skills/mine/SKILL.md"
for c in "${clash[@]}"; do
  mkdir -p "$HOME/.keel/you/skills/${c##*/}"
  echo "# not keel's" >"$HOME/.keel/you/skills/${c##*/}/SKILL.md"
done
err=$("$ROOT/install.sh" 2>&1 >/dev/null)
eq "install links a skill of your own from ~/.keel/you/skills" "$HOME/.keel/you/skills/mine" "$(readlink "$HOME/.keel/claude/skills/mine")"
eq "but never over one of keel's, from method/, trust/ or learning/" \
  "$(for c in "${clash[@]}"; do echo "$HOME/.keel/current/$c"; done)" \
  "$(for c in "${clash[@]}"; do readlink "$HOME/.keel/claude/skills/${c##*/}"; done)"
check "and says it left yours out" grep -qx "skipped  $HOME/.keel/you/skills/keel-spec: keel has a skill of that name" <<<"$err"
rm -r "$HOME/.keel/you/skills"
"$ROOT/install.sh" >/dev/null
check "a skill of yours you remove loses its link" test ! -L "$HOME/.keel/claude/skills/mine"

section "your own files"
YOU="$HOME/.keel/you"
check "install makes ~/.keel/you from the starter files" cmp "$ROOT/templates/you/VOICE.md" "$YOU/VOICE.md"
# --git-dir, so a repository above a TMPDIR cannot answer for it.
check "with a git history of its own" git --git-dir="$YOU/.git" rev-parse --git-dir
echo "I write short." >"$YOU/VOICE.md"
"$ROOT/install.sh" >/dev/null
eq "install keeps a file you wrote" "I write short." "$(cat "$YOU/VOICE.md")"
eq "keel's rules end by importing yours" "@~/.keel/you/CLAUDE.md" "$(tail -n 1 "$HOME/.keel/claude/CLAUDE.md")"
rm "$YOU/OPINIONS.md"
out=$("$ROOT/install.sh" --check)
check "--check names a file gone from ~/.keel/you MISSING" grep -qx "MISSING: $YOU/OPINIONS.md, which \`keel init\` makes" <<<"$out"
"$ROOT/install.sh" >/dev/null
check "and install writes it again" cmp "$ROOT/templates/you/OPINIONS.md" "$YOU/OPINIONS.md"
check "install copies the repo config example into ~/.keel/you/repos" cmp "$ROOT/templates/you/repos/example.toml" "$YOU/repos/example.toml"
rm "$YOU/repos/example.toml"
echo 'match = []' >"$YOU/repos/mine.toml"
"$ROOT/install.sh" >/dev/null
eq "a repos dir you already have is kept as it is" "mine.toml" "$(ls "$YOU/repos")"
check "and --check does not ask for the example back" "$ROOT/install.sh" --check
rm "$YOU/repos/mine.toml" && cp "$ROOT/templates/you/repos/example.toml" "$YOU/repos/"

section "settings merge"
live="$YOU/settings.json"
allowed() { jq -e --arg r "$1" '.permissions.allow | index($r)' "$live"; }
# shellcheck disable=SC2317,SC2329 # called through check and refute
denied() { jq -e --arg r "$1" '.permissions.deny | index($r)' "$live"; }
# Claude Code writes to the live file itself, and the user adds to it.
jq '.theme = "light" | .permissions.allow += ["Bash(make:*)"] | .permissions.defaultMode = "default"' "$live" >"$T/s" && cat "$T/s" >"$live"
"$ROOT/install.sh" >/dev/null
eq "install keeps what Claude Code and you wrote" "light default" "$(jq -r '"\(.theme) \(.permissions.defaultMode)"' "$live")"
check "and your own allow rule" allowed "Bash(make:*)"
jq '.permissions.deny -= ["Bash(git reset:*)"]' "$live" >"$T/s" && cat "$T/s" >"$live"
out=$("$ROOT/install.sh" --check)
refute "--check fails when a keel deny is gone from your settings" "$ROOT/install.sh" --check
check "and names the file NOT MERGED" grep -qx "NOT MERGED: keel's settings into $live" <<<"$out"
"$ROOT/install.sh" >/dev/null
check "install puts keel's deny back" denied "Bash(git reset:*)"
# A newer keel adds a deny and drops an allow; going back to this one undoes both.
cp -r "$ROOT" "$T/newer"
jq '.permissions.deny += ["Bash(newer-deny)"] | .permissions.allow -= ["Bash(git blame:*)"]' \
  "$ROOT/rails/settings.json" >"$T/newer/rails/settings.json"
"$T/newer/install.sh" >/dev/null
check "a newer keel's deny reaches your settings" denied "Bash(newer-deny)"
refute "and the allow it dropped leaves them" allowed "Bash(git blame:*)"
check "while your allow stays" allowed "Bash(make:*)"
"$ROOT/install.sh" >/dev/null
refute "going back to the older keel takes its deny out" denied "Bash(newer-deny)"
check "and brings back the allow" allowed "Bash(git blame:*)"
eq "keeping what Claude Code and you wrote" "light default" "$(jq -r '"\(.theme) \(.permissions.defaultMode)"' "$live")"
check "install is clean after going back" "$ROOT/install.sh" --check
before_broken=$(cat "$live")
echo '{"permissions": ' >"$live"
# The newer keel, so there is something to merge: with nothing new, install
# would leave the file alone even without its guard.
err=$("$T/newer/install.sh" 2>&1 >/dev/null)
refute "install fails on settings that are not valid JSON" test $? -eq 0
check "and names the file BROKEN" grep -q "^BROKEN: $live " <<<"$err"
eq "and leaves the file as it was" '{"permissions": ' "$(cat "$live")"
echo "$before_broken" >"$live"
"$ROOT/install.sh" >/dev/null

section "versions"
# A GitHub served from files: tag archives as GitHub builds them, with one
# top directory, and the API's newest release.
GH="$T/github"
mkdir -p "$GH/web/acme/keel/archive/refs/tags" "$GH/api/repos/acme/keel/releases" "$T/release-src"
tar -C "$ROOT" --exclude=.git -cf - . | (mkdir -p "$T/release-src/base" && tar -C "$T/release-src/base" -xf -)
cp -r "$T/release-src/base" "$T/release-src/two"
echo "TWO RULE: this is the second release." >>"$T/release-src/two/rules/keel.md"
release() { # release <version> <source dir name>: publish it, and make it the newest
  tar -C "$T/release-src" -czf "$GH/web/acme/keel/archive/refs/tags/$1.tar.gz" \
    --transform "s|^$2|keel-${1#v}|" "$2"
  echo "{\"tag_name\": \"$1\"}" >"$GH/api/repos/acme/keel/releases/latest"
}
kv() { KEEL_REPO=acme/keel KEEL_GITHUB="file://$GH/web" KEEL_API="file://$GH/api" "$K" "$@"; }
rules() { cat "$HOME/.keel/claude/CLAUDE.md"; }
release v2026.01.01.1 base
release v2026.01.02.1 two
# The version before is the checkout, not a release, so pruning has no release to keep for it.
check "keel update succeeds when the version before is not a release" kv update
eq "keel update installs the newest release" "v2026.01.02.1" "$(kv version)"
check "and sessions load its rules" grep -q "TWO RULE" <<<"$(rules)"
ln -s "$HOME" "$T/home-link"
eq "keel version names it when HOME is reached through a link" "v2026.01.02.1" "$(HOME="$T/home-link" kv version)"
eq "through ~/.keel/current" "$HOME/.keel/versions/v2026.01.02.1" "$(readlink "$HOME/.keel/current")"
check "which a checkout's install.sh --check reports as not current" grep -q "^NOT CURRENT: $HOME/.keel/current -> " <<<"$("$ROOT/install.sh" --check)"
kv update v2026.01.01.1 >/dev/null
eq "keel update <version> switches to that one" "v2026.01.01.1" "$(kv version)"
refute "and its rules replace the newer one's" grep -q "TWO RULE" <<<"$(rules)"
kv rollback >/dev/null
eq "keel rollback goes back to the version before" "v2026.01.02.1" "$(kv version)"
check "with its rules" grep -q "TWO RULE" <<<"$(rules)"
kv use "$ROOT" >/dev/null
eq "keel use <checkout> runs sessions on the checkout" "$ROOT (a checkout, through keel use)" "$(kv version)"
eq "so an edit there is the live file" "$ROOT/rules/keel.md" "$(readlink -f "$HOME/.keel/claude/CLAUDE.md")"
kv rollback >/dev/null
eq "and keel rollback leaves it for the release again" "v2026.01.02.1" "$(kv version)"
refute "a version that was never released fails" kv update v2026.01.03.1
eq "leaving nothing half unpacked" "$(printf 'v2026.01.0%s.1\n' 1 2)" "$(ls -A "$HOME/.keel/versions")"
eq "and the version in use as it was" "v2026.01.02.1" "$(kv version)"
# An archive under a name that is not a version, so only the name check can refuse it.
cp "$GH/web/acme/keel/archive/refs/tags/v2026.01.01.1.tar.gz" "$GH/web/acme/keel/archive/refs/tags/main.tar.gz"
refute "a name that is not a version is refused" kv update main
check "and installs nothing" test ! -e "$HOME/.keel/versions/main"
# A release from before keel managed ~/.keel/current: its install.sh never takes it over.
cp -r "$T/release-src/base" "$T/release-src/old" && sed -i '/^switch_current$/d' "$T/release-src/old/install.sh"
tar -C "$T/release-src" -czf "$GH/web/acme/keel/archive/refs/tags/v2026.01.00.1.tar.gz" --transform "s|^old|keel-2026.01.00.1|" old
check "a release from before version switching is refused by name" grep -q "predates keel's version switching" <<<"$(kv update v2026.01.00.1 2>&1)"
eq "and the version in use stays" "v2026.01.02.1" "$(kv version)"
# Claude Code records each running session as sessions/<pid>.json; this shell stands in for one.
mkdir -p "$HOME/.keel/claude/sessions" && echo "{\"pid\": $$}" >"$HOME/.keel/claude/sessions/$$.json"
check "a switch warns when a keel session is running" grep -q "1 keel session(s) running" <<<"$(kv update v2026.01.01.1 2>&1 >/dev/null)"
eq "keel update switches to a version already downloaded" "v2026.01.01.1" "$(kv version)"
rm "$HOME/.keel/claude/sessions/$$.json"
(exit 0) &
gone=$!
wait "$gone"
echo "{\"pid\": $gone}" >"$HOME/.keel/claude/sessions/$gone.json"
refute "but not for a session that has exited" grep -q "session(s) running" <<<"$(kv update v2026.01.01.1 2>&1 >/dev/null)"
rm "$HOME/.keel/claude/sessions/$gone.json"
for d in 03 04 05 06 07; do release "v2026.01.$d.1" base; kv update >/dev/null; done
eq "keel keeps the newest 5 versions" "$(printf 'v2026.01.%s.1\n' 03 04 05 06 07)" "$(ls "$HOME/.keel/versions")"
kv update v2026.01.01.1 >/dev/null
eq "and the one in use, however old" "$(printf 'v2026.01.%s.1\n' 01 03 04 05 06 07)" "$(ls "$HOME/.keel/versions")"
release v2026.01.08.1 base
kv update >/dev/null
kv rollback >/dev/null
eq "and the one keel rollback goes back to" "v2026.01.01.1" "$(kv version)"
check "bootstrap.sh succeeds on a new machine, with no version before" \
  env HOME="$T/fresh" KEEL_REPO=acme/keel KEEL_GITHUB="file://$GH/web" KEEL_API="file://$GH/api" "$ROOT/bootstrap.sh"
eq "bootstrap.sh installs the newest release on a new machine" "$T/fresh/.keel/versions/v2026.01.08.1" "$(readlink "$T/fresh/.keel/current")"
check "with starter files in ~/.keel/you" test -f "$T/fresh/.keel/you/CLAUDE.md"
"$ROOT/install.sh" >/dev/null
eq "running a checkout's install.sh makes it current again" "$ROOT" "$(readlink "$HOME/.keel/current")"
"$HOME/.keel/current/install.sh" >/dev/null
eq "and running it through ~/.keel/current leaves current on the real path" "$ROOT" "$(readlink "$HOME/.keel/current")"
check "where --check is clean" "$HOME/.keel/current/install.sh" --check

section "keel claude"
out=$("$K" claude --resume "two words")
eq "keel claude runs claude on keel's config dir" "config=$HOME/.keel/claude" "$(head -1 <<<"$out")"
eq "and passes its arguments through untouched" "$(printf 'arg=--resume\narg=two words')" "$(tail -n +2 <<<"$out")"
check "keel help succeeds" "$K" help
check "and documents keel claude" grep -q "keel claude \[args\]" <<<"$("$K" help)"
refute "an unknown verb fails" "$K" nope

section "base and protected"
make_fixture
eq "the base comes from the repo config" "develop" "$($K base "$ACME")"
eq "with no config, the base is the default branch" "main" "$($K base "$OTHER")"
eq "a repo without the config's base falls back to its default" "main" "$($K base "$SITE")"
acme_config 'branches.protected = ["release"]'
eq "the base, the default branch and the config's list are protected" "$(printf 'develop\nmain\nrelease')" "$($K protected "$ACME")"
eq "a repo with no config protects its default" "main" "$($K protected "$OTHER")"
# A gate checkout is a clone of its own, not a worktree of the main checkout,
# and gets the same config through its origin.
GATE="$T/no-mistakes/worktrees/acme"
git clone -q "$T/remotes/acme/app" "$GATE"
eq "a clone that is no worktree of another checkout gets the same base and list" "develop|develop main release" \
  "$($K base "$GATE")|$($K protected "$GATE" | paste -sd' ')"
acme_config
eq "harness's packs are never read, whether a repo config matches or not" "develop|develop main|main|main" \
  "$($K base "$ACME")|$($K protected "$ACME" | paste -sd' ')|$($K base "$OTHER")|$($K protected "$OTHER" | paste -sd' ')"
echo 'match = [' >"$REPOS/broken.toml"
for c in base protected; do
  res=$($K "$c" "$ACME" 2>&1; echo "exit $?")
  eq "with a broken config, keel $c fails naming the file, printing no branch" "exit 1|keel: $REPOS/broken.toml: not valid TOML" \
    "$(tail -1 <<<"$res")|$(head -1 <<<"$res" | cut -d: -f1-3)"
done
rm "$REPOS/broken.toml"

section "repo config"
cat >"$REPOS/acme.toml" <<'TOML'
match = ["*/remotes/acme/*"]
[branches]
base = "develop"
protected = ["release"]
merge = { develop = "squash", "release/1.0" = "commit" }
TOML
eq "a repo a config file matches gets its base" "develop" "$($K config branches.base "$ACME")"
eq "its protected list adds the base and the default branch" "$(printf 'develop\nmain\nrelease')" "$($K config branches.protected "$ACME")"
eq "--sources names the file a value came from" "branches.base = \"develop\"  # $REPOS/acme.toml" "$($K config branches.base --sources "$ACME")"
eq "a table prints as full key = value lines, quoting a key that is not bare" "$(printf 'branches.merge.develop = "squash"\nbranches.merge."release/1.0" = "commit"')" "$($K config branches.merge "$ACME")"
eq "--json prints JSON for jq" "squash" "$($K config branches --json "$ACME" | jq -r '.merge.develop')"
eq "a key the file leaves unset prints nothing" "" "$($K config stack.run "$ACME")"
eq "and is null as JSON" "null" "$($K config stack.run --json "$ACME")"
refute "a key that cannot exist fails" "$K" config stak.run "$ACME"
eq "with no dir it reads the current directory" "develop" "$(cd "$ACME" && $K config branches.base)"
eq "a repo without the file's base falls back to its default branch" \
  "branches.base = \"main\"  # default, since origin has no develop" "$($K config branches.base --sources "$SITE")"
out=$($K config --sources "$OTHER")
eq "a repo no file matches shows every value as a default" "branches.base = \"main\"  # default|branches.protected = [\"main\"]  # default" "$(paste -sd'|' <<<"$out")"
mkdir -p "$T/no-git"
echo '{"scripts":{"test":"vitest"}}' >"$T/no-git/package.json"
echo '{}' >"$T/no-git/package-lock.json"
eq "the default fast check is npm test when package.json has a test script" "npm test" "$($K config checks.fast "$T/no-git")"
eq "the default provision is npm ci when there is a lockfile" "npm ci" "$($K config provision.run "$T/no-git")"
eq "with no origin/HEAD, main and master are both protected and there is no base" "main|master|" \
  "$($K config branches.protected "$T/no-git" | paste -sd'|')|$($K config branches.base "$T/no-git")"
printf 'match = ["*/remotes/acme/app"]\n[linear]\nteam = "APP"\n' >"$REPOS/0-app.toml"
eq "the first file in name order wins, whole: nothing merges from the next" "APP|main" \
  "$($K config linear.team "$ACME")|$($K config branches.base "$ACME")"
rm "$REPOS/0-app.toml"
# A real group glob against GitHub's own origin forms, ssh and https: the [/:]
# class takes either separator and * crosses /.
E="$T/endo-clone"
git init -q -b main "$E"
git -C "$E" commit -q --allow-empty -m root
git -C "$E" update-ref refs/remotes/origin/main HEAD
git -C "$E" update-ref refs/remotes/origin/development HEAD
git -C "$E" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
printf 'match = ["*github.com[/:]endoox/*"]\n[branches]\nbase = "development"\n' >"$REPOS/endo.toml"
git -C "$E" remote add origin git@github.com:endoox/app.git
eq "a group glob matches an ssh GitHub origin" "development" "$($K config branches.base "$E")"
git -C "$E" remote set-url origin https://github.com/endoox/app.git
eq "and an https one" "development" "$($K config branches.base "$E")"
git -C "$E" remote set-url origin git@github.com:endooxx/app.git
eq "but not another owner whose name starts the same" "main" "$($K config branches.base "$E")"
rm "$REPOS/endo.toml"
printf '[stak]\nrun = "x"\n' >>"$REPOS/acme.toml"
refute "a misspelt section fails every lookup" "$K" config branches.base "$ACME"
check "naming the file and the key" grep -qx "keel: $REPOS/acme.toml: stak: unknown key" <<<"$($K config "$ACME" 2>&1)"
refute "even in a repo the file does not match" "$K" config "$OTHER"
sed -i '/^\[stak\]/,$d' "$REPOS/acme.toml"
sed -i 's/^base = "develop"/base = 1/' "$REPOS/acme.toml"
check "a wrong type fails, naming the key" grep -qx "keel: $REPOS/acme.toml: branches.base: should be a string" <<<"$($K config "$ACME" 2>&1)"
sed -i 's/^base = 1/base = "develop"/' "$REPOS/acme.toml"
echo 'match = [' >"$REPOS/broken.toml"
check "a file that is not TOML fails every lookup, naming it" grep -q "keel: $REPOS/broken.toml: not valid TOML" <<<"$($K config "$OTHER" 2>&1)"
rm "$REPOS/broken.toml"
# The review bot and the merge queue are config, so a vendor switch is an edit there.
cp "$REPOS/acme.toml" "$T/acme.saved"
printf '%s\n' '[review]' 'bot = "coderabbitai"' "limit = \"gh pr comment {pr} --body '@coderabbitai rate limit'\"" \
  '[merge]' 'queue_kind = "mergify"' 'admit = ["Quick gate", "Code / docs / Linear linkage"]' >>"$REPOS/acme.toml"
eq "it reads the review bot, its rate-limit check, the queue's kind and the checks it admits on" \
  "coderabbitai|gh pr comment {pr} --body '@coderabbitai rate limit'|mergify|Quick gate,Code / docs / Linear linkage" \
  "$($K config review.bot "$ACME")|$($K config review.limit "$ACME")|$($K config merge.queue_kind "$ACME")|$($K config merge.admit --json "$ACME" | jq -r 'join(",")')"
mv "$T/acme.saved" "$REPOS/acme.toml"

configcheck() { (cd "$ACME" && $K config check "$@"); }
eq "check passes a matched file the tree satisfies" "$REPOS/acme.toml: ok" "$(configcheck)"
printf '[repo]\ntesting = "docs/testing.md"\n' >>"$REPOS/acme.toml"
refute "check fails on a [repo] path the tree does not have" configcheck
check "naming the key" grep -q "acme.toml: repo.testing: docs/testing.md does not exist" <<<"$(configcheck)"
mkdir -p "$ACME/docs" && touch "$ACME/docs/testing.md"
check "and passes once it exists" configcheck
cp "$REPOS/acme.toml" "$T/stak.toml" && printf '[stak]\nrun = "x"\n' >>"$T/stak.toml"
check "check on a file fails on a misspelt key, naming it" grep -qx "$T/stak.toml: stak: unknown key" <<<"$(configcheck "$T/stak.toml")"
refute "and exits non-zero" configcheck "$T/stak.toml"
cat >"$T/bad.toml" <<'TOML'
match = []
rules = "gone.md"
[checks]
fast = "npm run lint && npm test"
select = "node select.mjs {branch} ${HOME} {base}"
[e2e]
dir = "e2e"
[repo]
skills = { implement = ["style"] }
TOML
echo '{"scripts":{"test":"vitest"}}' >"$ACME/package.json"
eq "check names every missing path, script, skill and unknown placeholder" "$(printf '%s\n' \
  "$T/bad.toml: rules: gone.md is not beside the config file" \
  "$T/bad.toml: checks.fast: runs npm script lint, which package.json does not have" \
  "$T/bad.toml: checks.select: unknown placeholder {branch}; a command can use {base}, {pr} and {spec}" \
  "$T/bad.toml: e2e.dir: e2e does not exist in $ACME" \
  "$T/bad.toml: repo.skills.implement: no skill style in $ACME/.claude/skills")" "$(configcheck "$T/bad.toml")"
eq "check in a repo no file matches says the defaults apply" "no config in $REPOS matches this repository; keel's defaults apply" "$(cd "$OTHER" && $K config check)"
# The example sets every key, so it passing in a tree that has what it names
# shows each key and type it documents is one keel accepts.
EX="$T/example-tree"
mkdir -p "$EX/e2e" "$EX/docs" "$EX/supabase" "$EX/.claude/skills/code-style" "$EX/.claude/skills/testing" "$T/example-repos"
touch "$EX/e2e/login.ts" "$EX/docs/testing.md" "$EX/supabase/schema.sql" "$T/example-repos/example.md"
echo '{"scripts":{"check":"x","gate":"x","start":"x"}}' >"$EX/package.json"
cp "$ROOT/templates/you/repos/example.toml" "$T/example-repos/"
eq "the shipped example passes check in a tree that has what it names" "$T/example-repos/example.toml: ok" "$(cd "$EX" && $K config check "$T/example-repos/example.toml")"
rm -r "$ACME/docs" "$ACME/package.json"
acme_config

section "templates"
eq "a template prints keel's own" "$(cat "$ROOT/templates/feature.md")" "$(cd "$ACME" && $K template feature)"
eq "no name lists keel's templates" "$(printf 'bug\nfeature\nproject')" "$(cd "$ACME" && $K template)"
refute "an unknown template fails" "$K" template nope
refute "a path is not a template name, even one that resolves to a template" "$K" template ../templates/feature
named=$(grep -rhoE 'keel template [a-z0-9-]+|`[a-z0-9-]+` template' "$ROOT/method" "$ROOT/rules" "$ROOT/templates" "$ROOT/README.md" |
  sed -E 's/keel template //; s/`([^`]*)` template/\1/' | sort -u)
eq "every template the method and rules name exists" "" "$(for n in $named; do [[ -f "$ROOT/templates/$n.md" ]] || echo "$n"; done)"

section "context hook"
out=$(jq -n --arg c "$ACME" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context)
ctx=$(jq -r .hookSpecificOutput.additionalContext <<<"$out")
check "SessionStart in a repo a config matches injects the rules file it names" grep -q "ACME RULE" <<<"$ctx"
check "headed with the rules file and the config file that names it" \
  grep -qF "Rules for this repository, from ~/.keel/you/repos/acme.md, which its repo config $REPOS/acme.toml names." <<<"$ctx"
check "and points at keel's CLAUDE.md, not harness's" grep -qF "~/.keel/claude/CLAUDE.md" <<<"$ctx"
refute "with no note mapping harness verbs onto keel" grep -qF 'harness <verb>' <<<"$ctx"
eq "and ends with the config's facts, only those it sets" "$(printf '%s\n' "Facts from $REPOS/acme.toml, as \`keel config\` prints them:" \
  "- base: develop" "- protected branches: develop, main")" "$(sed -n '/^Facts from /,$p' <<<"$ctx")"
acme_config 'checks.fast = "npm run check"' 'stack.sign_in = "admin, see .env"' 'e2e.run = "npx playwright test {spec}"' \
  'repo.roles = ["admin"]' 'repo.testing = "docs/testing.md"'
out=$(jq -n --arg c "$ACME" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context)
eq "the facts are the checks, sign-in, e2e runner and [repo] paths when set" "$(printf '%s\n' "- base: develop" "- protected branches: develop, main" \
  "- checks.fast: npm run check" "- stack.sign_in: admin, see .env" "- e2e.run: npx playwright test {spec}" "- repo.testing: docs/testing.md")" \
  "$(jq -r .hookSpecificOutput.additionalContext <<<"$out" | sed -n '/^Facts from /,$p' | tail -n +2)"
acme_config
out=$(jq -n --arg c "$GATE" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context)
check "a gate checkout, no worktree of ACME, gets the same rules" grep -q "ACME RULE" <<<"$(jq -r .hookSpecificOutput.additionalContext <<<"$out")"
mv "$REPOS/acme.md" "$T/acme.md"
out=$(jq -n --arg c "$ACME" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context)
check "a rules file that is missing is named, so the session knows it has none" \
  grep -qF "names the rules file acme.md, which ~/.keel/you/repos does not have" <<<"$(jq -r .hookSpecificOutput.additionalContext <<<"$out")"
mv "$T/acme.md" "$REPOS/acme.md"
eq "SessionStart output names its event" "SessionStart" "$(jq -r .hookSpecificOutput.hookEventName <<<"$out")"
out=$(jq -n --arg c "$ACME" '{hook_event_name:"SubagentStart",cwd:$c}' | $K hook context)
eq "SubagentStart output names its event" "SubagentStart" "$(jq -r .hookSpecificOutput.hookEventName <<<"$out")"
sub=$(jq -r .hookSpecificOutput.additionalContext <<<"$out")
check "a subagent gets the rules too" grep -q "ACME RULE" <<<"$sub"
refute "but not the router, so it never routes a task of its own" grep -qF "$(head -1 "$ROOT/method/router.md")" <<<"$sub"
check "it is told to follow its brief instead" grep -q "follow your brief" <<<"$sub"
router=$(cat "$ROOT/method/router.md")
check "a main session gets the router, whole" test "${ctx#*"$router"}" != "$ctx"
out=$(jq -n --arg c "$OTHER" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context)
eq "a repo no config matches gets the router and no rules" "$(cat "$ROOT/method/router.md")" "$(jq -r .hookSpecificOutput.additionalContext <<<"$out")"
echo 'match = [' >"$REPOS/broken.toml"
res=$(jq -n --arg c "$ACME" '{hook_event_name:"SessionStart",source:"startup",cwd:$c}' | $K hook context; echo "exit $?")
ctx=$(sed '$d' <<<"$res" | jq -r .hookSpecificOutput.additionalContext)
eq "with a broken config a session still starts, with the router" "exit 0|true" "$(tail -1 <<<"$res")|$([[ "$ctx" == "$(cat "$ROOT/method/router.md")"* ]] && echo true)"
check "told why it has no rules, naming the file" grep -qF "so this session has no repository rules and keel's commands here fail until it is fixed: $REPOS/broken.toml: not valid TOML" <<<"$ctx"
refute "and given none" grep -q "ACME RULE" <<<"$ctx"
rm "$REPOS/broken.toml"

worktree_create() { # worktree_create <repo> <name>: the hook's own output and exit
  jq -n --arg c "$1" --arg n "$2" '{hook_event_name:"WorktreeCreate",cwd:$c,name:$n}' | $K hook worktree-create
}
# Sets the variable rather than printing the path, so a tree that is not
# created fails the test here, in the suite's own shell, not in a subshell
# whose failure count is lost.
create() { # create <var> <repo> <name>
  local path
  path=$(worktree_create "$2" "$3" 2>"$T/create-err")
  [[ -n "$path" ]] || fail "a tree is created for $3" "$(tail -1 "$T/create-err")"
  printf -v "$1" '%s' "$path"
}
stop() { # stop <tree> <agent id>
  jq -n --arg c "$1" --arg a "$2" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:$a}' | $K hook subagent-stop 2>/dev/null
}
holder() { # holder <repo> <path>
  (cd "$1" && treehouse status --json) | jq -r --arg p "$2" '.[] | select(.path == $p) | .lease_holder'
}
# A tree leased the way a harness session leases one.
harness_lease() { # harness_lease <repo> <name>
  (cd "$1" && treehouse get --lease --lease-holder "claude:$2" --branch "$2" 2>/dev/null)
}

section "worktree create"
create P "$ACME" feature/acme-1-thing
check "a new name leases a pool tree" test -d "$P"
eq "the tree is on a branch of that name" "feature/acme-1-thing" "$(git -C "$P" rev-parse --abbrev-ref HEAD)"
eq "the tree is cut from the config's base" "$DEVELOP" "$(git -C "$P" rev-parse HEAD)"
eq "the lease is held by keel, not claude" "keel:feature/acme-1-thing" "$(holder "$ACME" "$P")"
create P2 "$ACME" feature/acme-1-thing
eq "the same name again resumes the same tree" "$P" "$P2"
eq "resuming leases nothing new" "1" "$( (cd "$ACME" && treehouse status --json) | jq '[.[] | select(.status == "leased")] | length')"

create Q "$OTHER" feature/plain
eq "with no config the tree is cut from the default branch" "$(git -C "$OTHER" rev-parse origin/main)" "$(git -C "$Q" rev-parse HEAD)"
create S "$SITE" feature/site-1
eq "a repo without the config's base leases off its default" "$(git -C "$SITE" rev-parse origin/main)" "$(git -C "$S" rev-parse HEAD)"

refute "a directory outside git is refused" worktree_create "$T" anything
echo 'match = [' >"$REPOS/broken.toml"
res=$(worktree_create "$ACME" feature/broken 2>&1; echo "exit $?")
eq "with a broken config no tree is leased, and keel says why" "exit 1|keel: $REPOS/broken.toml: not valid TOML|false" \
  "$(tail -1 <<<"$res")|$(head -1 <<<"$res" | cut -d: -f1-3)|$(git -C "$ACME" rev-parse --verify --quiet refs/heads/feature/broken >/dev/null && echo true || echo false)"
rm "$REPOS/broken.toml"
eq "a refused create prints no path" "" "$(worktree_create "$T" anything 2>/dev/null)"

section "th"
# th from rails/shell/keel.zsh, against a stub keel and a treehouse that logs
# its arguments and prints a path, so the lease it would ask for is visible.
TH="$T/th-stubs"
mkdir -p "$TH"
cat >"$TH/treehouse" <<SH
#!/bin/sh
echo "\$*" >>"$T/th-calls"
echo "$T"
SH
th_run() { # th_run <keel base output> <keel base exit> -> th's exit and its output
  # Like keel, it prints the base on stdout, or its error on stderr.
  printf '#!/bin/sh\n[ "$1" = base ] || exit 9\nif [ %s = 0 ]; then echo "%s"; else echo "%s" >&2; fi\nexit %s\n' "$2" "$1" "$1" "$2" >"$TH/keel"
  chmod +x "$TH/keel" "$TH/treehouse"
  rm -f "$T/th-calls"
  zsh -fc "source '$ROOT/rails/shell/keel.zsh'; PATH='$TH':\$PATH; th feature/t" 2>&1
  echo "exit $?"
}
res=$(th_run develop 0)
check "th leases off the base keel names" grep -qx -- "get --lease --lease-holder .* --branch feature/t --base develop" "$T/th-calls"
res=$(th_run "keel: broken config" 1)
eq "with a broken config th stops with keel's message and leases nothing" "keel: broken config|exit 1|no lease" \
  "$(head -1 <<<"$res")|$(tail -1 <<<"$res")|$([[ -e "$T/th-calls" ]] && echo leased || echo "no lease")"

section "default provision"
# Stand-ins for npm, which counts its installs, and node, whose version the
# stamp records.
mkdir -p "$T/npm-tree"
printf '#!/bin/sh\nmkdir -p node_modules && echo ci >>"%s/npm-calls"\n' "$T" >"$T/stubs/npm"
printf '#!/bin/sh\necho "${NODE_VERSION:-v1}"\n' >"$T/stubs/node"
chmod +x "$T/stubs/npm" "$T/stubs/node"
echo '{"v":1}' >"$T/npm-tree/package-lock.json"
installs() { $K provision "$T/npm-tree" && wc -l <"$T/npm-calls" | tr -d ' '; }
eq "a tree without node_modules gets npm ci" "1" "$(installs)"
eq "a tree already installed from the same lockfile skips it" "1" "$(installs)"
check "under harness's stamp, so neither system reinstalls the other's tree" test -f "$T/npm-tree/node_modules/.harness-provisioned"
echo '{"v":2}' >"$T/npm-tree/package-lock.json"
eq "a changed lockfile installs again" "2" "$(installs)"
eq "a changed Node installs again" "3" "$(NODE_VERSION=v2 installs)"
# A lockfile in ACME, so a provision.run that ran npm ci instead would count.
echo '{}' >"$ACME/package-lock.json"
acme_config 'provision.run = "pwd >>.provisioned"'
mkdir -p "$ACME/sub"
calls=$(wc -l <"$T/npm-calls" | tr -d ' ')
$K provision "$ACME/sub"
$K provision "$ACME/sub"
eq "the config's provision.run replaces npm ci, runs from the tree's top, and runs every time" "$ACME|$ACME|$calls" \
  "$(paste -sd'|' "$ACME/.provisioned" 2>/dev/null)|$(wc -l <"$T/npm-calls" | tr -d ' ')"
acme_config
rm -r "$ACME/sub" "$ACME/.provisioned" "$ACME/package-lock.json"
rm "$T/stubs/npm" "$T/stubs/node"

section "worktree remove and re-create"
jq -n --arg p "$P" '{hook_event_name:"WorktreeRemove",worktree_path:$p}' | $K hook worktree-remove >/dev/null 2>&1
eq "remove returns the tree to the pool" "available" "$(lease_status "$ACME" "$P")"
check "and releases its stack" grep -qxF "$P" "$T/released"
check "the branch survives the return" git -C "$ACME" rev-parse --verify --quiet refs/heads/feature/acme-1-thing
create P3 "$ACME" feature/acme-1-thing
eq "an existing branch with no tree gets a tree on that branch" "feature/acme-1-thing" "$(git -C "$P3" rev-parse --abbrev-ref HEAD)"
eq "and that lease is held" "leased" "$(lease_status "$ACME" "$P3")"

section "subagent stop"
create A "$ACME" agent-aaa111
eq "a subagent's tree is held as keel:agent-<id>" "keel:agent-aaa111" "$(holder "$ACME" "$A")"
stop "$A" bbb222
eq "a stop from another agent leaves the tree alone" "leased" "$(lease_status "$ACME" "$A")"
echo wip >"$A/wip.txt"
: >"$T/released"
stop "$A" aaa111
eq "a tree with uncommitted work is kept" "leased" "$(lease_status "$ACME" "$A")"
# treehouse itself refuses to return a dirty tree, so the lease alone cannot
# show keel's own check ran: a released stack would mean keel tore it down.
check "and its stack is left running" test ! -s "$T/released"
git -C "$A" add wip.txt && git -C "$A" commit -q -m wip
stop "$A" aaa111
eq "a tree with a commit missing from the remote is kept" "leased" "$(lease_status "$ACME" "$A")"
create B "$ACME" agent-ccc333
stop "$B" ccc333
eq "an empty tree is returned" "available" "$(lease_status "$ACME" "$B")"
check "and its stack released" grep -qxF "$B" "$T/released"
check "and its agent branch is deleted" test -z "$(git -C "$ACME" for-each-ref refs/heads/agent-ccc333)"
HA=$(harness_lease "$ACME" agent-eee555)
stop "$HA" eee555
eq "a stop never returns a tree a harness subagent holds" "leased" "$(lease_status "$ACME" "$HA")"
: >"$T/released"
stop "$ACME" aaa111
check "a stop in the main checkout is a no-op" test ! -s "$T/released"

section "sweep"
create C "$ACME" agent-ddd444
HS=$(harness_lease "$ACME" feature/harness-idle)
before_pool=$( (cd "$ACME" && treehouse status --json) | jq -c '[.[] | {path, status}]')
listed=$(cd "$ACME" && $K sweep)
check "a dry run lists the idle keel trees" grep -q "$C" <<<"$listed"
refute "a dry run never lists a tree harness holds" grep -q "$HS" <<<"$listed"
eq "a dry run changes nothing" "$before_pool" "$( (cd "$ACME" && treehouse status --json) | jq -c '[.[] | {path, status}]')"
swept=$(cd "$ACME" && $K sweep --apply 2>&1 >/dev/null)
eq "apply returns the empty tree" "available" "$(lease_status "$ACME" "$C")"
eq "apply keeps the tree with work" "leased" "$(lease_status "$ACME" "$A")"
check "and says why it kept it" grep -qxF "kept $A: commits not on any remote" <<<"$swept"
eq "apply never returns an empty tree harness holds" "leased" "$(lease_status "$ACME" "$HS")"
check "a dry run names the returned trees whose stacks it would release" grep -q "would release the stack of $C" <<<"$(cd "$ACME" && $K sweep)"
: >"$T/released"
(cd "$ACME" && $K sweep --apply >/dev/null 2>&1)
check "apply releases the stacks of returned trees" grep -qxF "$C" "$T/released"
check "apply never releases the stack of a leased tree" test -z "$(grep -xF "$A" "$T/released")"
mkdir -p "$HOME/.config/keel"
echo "$C" >"$HOME/.config/keel/keep"
: >"$T/released"
(cd "$ACME" && $K sweep --apply >/dev/null 2>&1)
check "apply never releases the stack of a tree on keel's keep list" test -z "$(grep -xF "$C" "$T/released")"
rm "$HOME/.config/keel/keep"

section "stack"
export STACK_PORT
STACK_PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
create KT "$ACME" feature/acme-2-stack
out=$(cd "$KT" && $K stack up 2>/dev/null)
eq "up prints the URL once it serves" "http://127.0.0.1:$STACK_PORT/" "$out"
check "the stack answers after up returns" curl -s -o /dev/null "$out"
check "status reports it running" bash -c "cd '$KT' && $K stack status"
eq "a running stack leaves the tree clean" "" "$(git -C "$KT" status --porcelain)"
eq "up again reuses the running stack" "$out" "$(cd "$KT" && $K stack up 2>/dev/null)"
(cd "$KT" && $K stack down >/dev/null)
refute "down stops the server" curl -s -o /dev/null "$out"
refute "status fails once stopped" bash -c "cd '$KT' && $K stack status"
if err=$(cd "$KT" && STACK_FAIL=1 KEEL_STACK_TIMEOUT=20 $K stack up 2>&1); then fail "a stack that dies makes up fail"; else pass "a stack that dies makes up fail"; fi
check "and says it exited rather than waiting out the timeout" grep -q "exited before it served" <<<"$err"
check "and up shows its log" grep -q "stack broke" <<<"$err"
(cd "$KT" && $K stack up >/dev/null 2>&1)
jq -n --arg p "$KT" '{hook_event_name:"WorktreeRemove",worktree_path:$p}' | $K hook worktree-remove >/dev/null 2>&1
refute "removing the tree stops its stack" curl -s -o /dev/null "$out"
res=$(cd "$OTHER" && $K stack up 2>&1; echo "exit $?")
eq "up refuses a repo whose config sets no stack.run, saying where to add it" \
  "exit 1|keel: the repo config for $OTHER sets no stack.run: add it under [stack] in its file in ~/.keel/you/repos" "$(tail -1 <<<"$res")|$(head -1 <<<"$res")"
# A stack whose new session starts late, as on a loaded machine, is still
# starting, not dead: setsid made slow takes the race out of chance.
mkdir -p "$T/slow"
printf '#!/bin/sh\nsleep 1\nexec %s "$@"\n' "$(command -v setsid)" >"$T/slow/setsid"
chmod +x "$T/slow/setsid"
create KS "$ACME" feature/acme-3-slow
out=$(cd "$KS" && PATH="$T/slow:$PATH" $K stack up 2>/dev/null)
eq "up waits for a stack whose session starts late" "http://127.0.0.1:$STACK_PORT/" "$out"
(cd "$KS" && $K stack down >/dev/null)

section "stack release"
: >"$T/released"
(cd "$KT" && $K stack release >/dev/null 2>&1)
check "release runs the config's stack.release in the tree" grep -qxF "$KT" "$T/released"
eq "a release that exits 2, having nothing to free, succeeds and says nothing" "exit 0" "$(cd "$KT" && STACK_NO_RELEASE=1 $K stack release 2>&1; echo "exit $?")"
check "a repo whose config sets no stack.release has nothing to release" bash -c "cd '$OTHER' && $K stack release"

section "stack reset"
# The fixture's stack with a reset, the paths that need one and a sign-in.
# up_args brings KR's stack up and down again and prints the arguments its
# run was given, with up's stdout in $T/up-out and its stderr in $T/up-err.
acme_config 'stack.reset = "--reset"' 'stack.reset_when = "db/migrations/**"' 'stack.sign_in = "admin@example.com, password in .env"'
create KR "$ACME" feature/acme-4-reset
up_args() { # up_args [up args]...
  (cd "$KR" && $K stack up "$@" >"$T/up-out" 2>"$T/up-err") || fail "up starts the stack" "$(tail -1 "$T/up-err")"
  (cd "$KR" && $K stack down >/dev/null)
  tail -1 "$T/stack-runs"
}
eq "a tree's first up adds the reset" "--reset" "$(up_args)"
check "and says why" grep -qF "keel: adding stack.reset (--reset), since this tree has no record of an earlier up" "$T/up-err"
eq "up prints the sign-in on its own line after the URL" "$(printf '%s\n' "http://127.0.0.1:$STACK_PORT/" "sign in: admin@example.com, password in .env")" "$(cat "$T/up-out")"
eq "a second up does not" "" "$(up_args)"
mkdir -p "$KR/src" "$KR/db/migrations/2026"
echo x >"$KR/src/app.js"
git -C "$KR" add src/app.js && git -C "$KR" commit -q -m "app"
eq "a commit outside reset_when does not reset" "" "$(up_args)"
echo "create table t ();" >"$KR/db/migrations/2026/0002_t.sql"
git -C "$KR" add db && git -C "$KR" commit -q -m "migration"
eq "a commit adding a file at any depth under reset_when resets on the next up" "--reset" "$(up_args)"
check "and says which paths changed" grep -qF "since files matching db/migrations/** changed since the last up" "$T/up-err"
eq "and only that one" "" "$(up_args)"
echo "create table u ();" >"$KR/db/migrations/0003_u.sql"
eq "an uncommitted new file under reset_when resets" "--reset" "$(up_args)"
eq "but only once while it is unchanged" "" "$(up_args)"
git -C "$KR" add db && git -C "$KR" commit -q -m "migration u"
eq "committing that same file does not reset again" "" "$(up_args)"
git -C "$KR" rm -q db/migrations/0003_u.sql && git -C "$KR" commit -q -m "drop u"
eq "deleting a file under reset_when resets" "--reset" "$(up_args)"
git -C "$KR" switch -q -c feature/acme-4-other
eq "a branch switch resets" "--reset" "$(up_args)"
check "and says from which branch" grep -qF "since the last up ran on feature/acme-4-reset, not feature/acme-4-other" "$T/up-err"
(cd "$KR" && $K stack release >/dev/null 2>&1)
eq "release clears the record, so the next up resets" "--reset" "$(up_args)"
(cd "$KR" && $K stack release >/dev/null 2>&1)
eq "a reset the caller passes is not added twice" "--reset" "$(up_args --reset)"
check "and up says it is already there" grep -qF "and stack.reset (--reset) is already in the arguments" "$T/up-err"
(cd "$KR" && $K stack up >/dev/null 2>&1)
echo "create table v ();" >"$KR/db/migrations/0004_v.sql"
out=$(cd "$KR" && $K stack up 2>&1 >/dev/null)
check "up on a running stack says a reset is due rather than start one" grep -qF "it needs stack.reset (--reset), since files matching" <<<"$out"
(cd "$KR" && $K stack down >/dev/null)
eq "and leaves the record for the next start to reset" "--reset" "$(up_args)"
# A start held back until $T/serve exists, so the up gives up on it every time.
if err=$(cd "$KR" && STACK_SERVE_AFTER="$T/serve" KEEL_STACK_TIMEOUT=0 $K stack up 2>&1); then fail "an up that gives up before the stack serves fails"; else pass "an up that gives up before the stack serves fails"; fi
check "and says the stack is still starting" grep -qF "did not serve in time and is still running" <<<"$err"
echo "create table w ();" >"$KR/db/migrations/0005_w.sql"
touch "$T/serve"
(cd "$KR" && $K stack up >/dev/null 2>&1) || fail "up waits for a stack started by an up that gave up"
(cd "$KR" && $K stack down >/dev/null)
eq "the up that sees it serve records the tree as it was started, so the file added while it booted still resets" "--reset" "$(up_args)"
eq "a stack that served through a later up is not reset again" "" "$(up_args)"
echo "create table x ();" >"$KR/db/migrations/0006_x.sql"
(cd "$KR" && STACK_FAIL=1 $K stack up >/dev/null 2>&1) && fail "up fails when the stack dies before it serves"
eq "a start that dies before it serves leaves its reset to the next up" "--reset" "$(up_args)"
rm "$KR/db/migrations/0005_w.sql" "$KR/db/migrations/0006_x.sql"
acme_config 'stack.reset = "--reset"' 'stack.reset_when = "../outside/**"'
: >"$T/stack-runs"
res=$(cd "$KR" && $K stack up 2>&1; echo "exit $?")
eq "a reset_when git cannot match fails up, starting nothing" "exit 1|1|" \
  "$(tail -1 <<<"$res")|$(grep -cF "stack.reset_when (../outside/**) is not a path git can match" <<<"$res")|$(cat "$T/stack-runs")"
acme_config 'stack.reset_when = "db/migrations/**"'
(cd "$KR" && $K stack release >/dev/null 2>&1)
eq "with no stack.reset, nothing is added even to a first up" "" "$(up_args)"
acme_config 'stack.reset = "--reset"' 'stack.bogus = "x"'
: >"$T/stack-runs"
res=$(cd "$KR" && $K stack up 2>&1; echo "exit $?")
eq "a config keel cannot read fails up with its message, starting nothing" \
  "exit 1|1|" "$(tail -1 <<<"$res")|$(grep -cF "$REPOS/acme.toml: stack.bogus: unknown key" <<<"$res")|$(cat "$T/stack-runs")"
acme_config
# Back to the pool, so later sections have trees to lease.
rm "$KR/db/migrations/0004_v.sql"
jq -n --arg p "$KR" '{hook_event_name:"WorktreeRemove",worktree_path:$p}' | $K hook worktree-remove >/dev/null 2>&1
eq "the reset tree goes back to the pool" "available" "$(lease_status "$ACME" "$KR")"

section "e2e"
if err=$(cd "$ACME" && STACK_NO_PORTS=1 $K e2e true 2>&1); then fail "e2e refuses a stack that names no ports"; else pass "e2e refuses a stack that names no ports"; fi
check "and says why" grep -q "named no ports" <<<"$err"
if err=$(cd "$ACME" && $K e2e true 2>&1); then fail "e2e refuses a tree without Playwright"; else pass "e2e refuses a tree without Playwright"; fi
check "and says why" grep -q "no @playwright/test" <<<"$err"
if err=$(cd "$ACME" && $K e2e -e NOEQUALS true 2>&1); then fail "e2e refuses an -e without a value"; else pass "e2e refuses an -e without a value"; fi
check "and says how to use it" grep -q "usage: keel e2e" <<<"$err"
# A runner that logs where it ran, each argument it got and E, and exits with
# E2E_EXIT; run from a subdirectory, so running from the top shows.
printf '#!/bin/sh\n{ pwd; echo "$#"; for a; do echo "[$a]"; done; echo "E=$E"; } >"%s"\nexit "${E2E_EXIT:-0}"\n' "$T/e2e-ran" >"$T/e2e-run"
chmod +x "$T/e2e-run"
acme_config "e2e.run = \"$T/e2e-run --project=chromium {spec}\""
mkdir -p "$ACME/e2e"
(cd "$ACME/e2e" && $K e2e -e E=1 'flows/sign in.spec.ts' >/dev/null 2>&1) || fail "e2e runs e2e.run" "$(cat "$T/e2e-ran" 2>/dev/null)"
eq "e2e runs e2e.run from the tree's top, the spec filled in as one word, with the -e values" \
  "$(printf '%s\n' "$ACME" 2 "[--project=chromium]" "[flows/sign in.spec.ts]" "E=1")" "$(cat "$T/e2e-ran")"
(cd "$ACME" && $K e2e >/dev/null 2>&1) || fail "e2e runs e2e.run with no spec"
eq "with no spec, {spec} is empty" "$(printf '%s\n' "$ACME" 1 "[--project=chromium]" "E=")" "$(cat "$T/e2e-ran")"
eq "e2e exits as e2e.run does" "exit 3" "$(cd "$ACME" && E2E_EXIT=3 $K e2e >/dev/null 2>&1; echo "exit $?")"
if err=$(cd "$ACME" && STACK_NO_PORTS=1 $K e2e 2>&1); then fail "e2e.run still needs a stack that names its ports"; else pass "e2e.run still needs a stack that names its ports"; fi
check "and says why" grep -q "named no ports" <<<"$err"
acme_config "e2e.run = \"$T/e2e-run\""
if err=$(cd "$ACME" && $K e2e one.spec.ts 2>&1); then fail "a spec for an e2e.run with no {spec} fails"; else pass "a spec for an e2e.run with no {spec} fails"; fi
check "and says why" grep -qF "e2e.run has no {spec} to fill" <<<"$err"
acme_config "e2e.run = \"$T/e2e-run {spec}\"" 'e2e.bogus = "x"'
rm -f "$T/e2e-ran"
if err=$(cd "$ACME" && $K e2e 2>&1); then fail "a config keel cannot read fails e2e"; else pass "a config keel cannot read fails e2e"; fi
check "with its message, running nothing" bash -c '[[ ! -e "$1" ]] && grep -qF "acme.toml: e2e.bogus: unknown key" <<<"$2"' _ "$T/e2e-ran" "$err"
acme_config
rmdir "$ACME/e2e"

section "git guard"
# A clone of its own, so moving HEAD between branches leaves ACME alone.
G="$T/work/acme/guard"
git clone -q "$T/remotes/acme/app" "$G"
git -C "$G" branch -q feature/g
acme_config 'branches.protected = ["release"]'
guard() { # guard <cwd> <command> -> deny, or nothing when the hook lets it through
  jq -n --arg c "$2" --arg d "$1" '{tool_input: {command: $c}, cwd: $d}' |
    $K hook git-guard | jq -r '.hookSpecificOutput.permissionDecision // empty'
}
on() { git -C "$G" symbolic-ref HEAD "refs/heads/$1"; }

on main
eq "merge into the default branch is refused" "deny" "$(guard "$G" "git merge feature/g")"
eq "a commit message naming merge is not a merge" "" "$(guard "$G" 'git commit -m "$(printf "merge it")"')"
eq "nor is merge-base" "" "$(guard "$G" "git merge-base main feature/g")"
eq "aborting is allowed anywhere" "" "$(guard "$G" "git merge --abort")"
eq "rebasing a named feature branch from the base is allowed" "" "$(guard "$G" "git rebase main feature/g")"
on develop
eq "cherry-pick onto the base is refused" "deny" "$(guard "$G" "git cherry-pick HEAD")"
eq "through a cd" "deny" "$(guard "$T" "cd $G && git revert HEAD")"
eq "through git -C" "deny" "$(guard "$T" "git -C $G merge feature/g")"
eq "a subshell's cd ends with it" "" "$(guard "$T" "(cd $G && git status); git merge feature/g")"
on release
eq "rebase on a listed release branch is refused" "deny" "$(guard "$G" "git status && git rebase main")"
# harness's pack protects feature/g and keel's config does not, so these show
# the guard never reads a pack.
on feature/g
eq "merge into a feature branch is allowed" "" "$(guard "$G" "git merge develop")"
eq "rebase of a feature branch is allowed" "" "$(guard "$G" "git rebase -x 'make test' develop")"
eq "rebase naming a protected branch is refused" "deny" "$(guard "$G" "git rebase --onto main feature/g develop")"
eq "--update-refs is refused" "deny" "$(guard "$G" "git rebase --update-refs develop")"
eq "a cd it cannot follow is refused" "deny" "$(guard "$G" 'cd $SOMEWHERE && git merge x')"
eq "a wrapper is refused" "deny" "$(guard "$G" "bash -c 'git merge develop'")"
eq "an alias set on the command line is refused" "deny" "$(guard "$G" "git -c alias.m=merge m develop")"
eq "an unparseable command that merges is refused" "deny" "$(guard "$G" "$(printf "cat <<EOF\ndon't\nEOF\ngit merge develop")")"
eq "a command naming none of the verbs is let through" "" "$(guard "$G" "ls")"
# When keel cannot say which branches are protected, the guard refuses the
# merge it let through above rather than fail open.
echo 'match = [' >"$REPOS/broken.toml"
eq "with a broken repo config, a merge onto a feature branch is refused" "deny" "$(guard "$G" "git merge develop")"
check "saying why, naming the file" grep -qF "git-guard cannot tell which branches are protected here, so it refuses this command: $REPOS/broken.toml: not valid TOML" \
  <<<"$(jq -n --arg d "$G" '{tool_input: {command: "git merge develop"}, cwd: $d}' | $K hook git-guard | jq -r .hookSpecificOutput.permissionDecisionReason)"
rm "$REPOS/broken.toml"
acme_config

section "help"
# --help on a command, or a command that needs a verb called bare, prints that
# command's usage from keel's header and exits 0, doing nothing else.
# e2e and sweep would otherwise run a container or a sweep, and merge a merge.
for c in "config --help" "stack --help" "linear" "ship -h" "run" "issue --help" "reflect" "merge" "queue --help" "pr" "e2e --help" "sweep --help"; do
  # shellcheck disable=SC2086 # each case is its own words
  res=$(cd "$T" && "$K" $c 2>&1; echo "exit $?")
  word=${c%% *}
  eq "\`keel $c\` prints only that command's usage and exits 0" "exit 0|keel $word|" \
    "$(tail -1 <<<"$res")|$(head -1 <<<"$res" | awk '{print $1, $2}')|$(awk -v w="$word" '/^  keel / && $2 != w' <<<"$res")"
done
check "and the linear help lists its verbs" grep -q 'comment <ID> --body <file>' <<<"$("$K" linear --help)"
eq "a help call is logged with exit 0" '["stack --help",0]' "$("$K" stack --help >/dev/null; tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .exit]')"
refute "a verb still has to be a real one" "$K" stack bogus

section "linear"
# A stub Linear on a local port, which logs each request body and answers only
# the stub key. ACME's config names its team and key; OTHER gets them from one of its own.
STUB_KEY="lin_api_STUBKEYa1b2c3d4e5f6"
python3 -I "$ROOT/tests/linear-stub.py" "$T/linear.port" "$T/linear.log" "$STUB_KEY" &
LINEAR_STUB=$!
trap 'kill "$LINEAR_STUB" 2>/dev/null; rm -rf "$T"' EXIT
for _ in {1..50}; do [[ -s "$T/linear.port" ]] && break; sleep 0.1; done
KEEL_LINEAR_URL="http://127.0.0.1:$(cat "$T/linear.port")/graphql"
export KEEL_LINEAR_URL
export LINEAR_KEY_ACME="$STUB_KEY" LINEAR_KEY_OTHER="$STUB_KEY"
OUT="$T/linear-out" # every keel linear output and error, searched for the key at the end
# curl, wrapped to log its arguments, so the key can be shown never to reach a
# command line.
cat >"$T/stubs/curl" <<SH
#!/bin/sh
printf '%s\n' "\$*" >>"$T/curl-args"
exec $(command -v curl) "\$@"
SH
chmod +x "$T/stubs/curl"
lin() { # lin <dir> <args...> -> stdout; stdout and stderr are also kept in $OUT
  local dir="$1" out err code=0
  shift
  out=$(cd "$dir" && $K linear "$@" 2>"$T/linear-err") || code=$?
  err=$(cat "$T/linear-err")
  printf '%s\n%s\n' "$out" "$err" >>"$OUT"
  echo "$out"
  [[ -z "$err" ]] || echo "$err" >&2
  return "$code"
}
last() { tail -1 "$T/linear.log"; } # the last request body the stub saw
sent() { grep -c "${1:-.}" "$T/linear.log"; } # sent [pattern] -> how many requests the stub saw
printf 'A body with "quotes", `ticks` and $dollars.\n\nSecond paragraph.\n' >"$T/body.md"

eq "the repo config's [linear] names the team" "ANB" "$(lin "$ACME" team)"
err=$(lin "$OTHER" team 2>&1 >/dev/null)
refute "a repository no config gives a Linear team fails" lin "$OTHER" team
check "and says to add [linear] to a file in ~/.keel/you/repos" grep -qF "add [linear] with team and key, the API key's env var, to a file in ~/.keel/you/repos" <<<"$err"
printf '%s\n' 'match = ["*/remotes/other/*"]' '[linear]' 'team = "OTH"' >"$REPOS/other.toml"
refute "a team with no key fails too" lin "$OTHER" team
echo 'key = "LINEAR_KEY_OTHER"' >>"$REPOS/other.toml"
eq "another config names another team" "OTH" "$(lin "$OTHER" team)"
echo 'match = [' >"$REPOS/broken.toml"
err=$(lin "$ACME" team 2>&1 >/dev/null)
eq "a broken config fails with its error, not as a missing team" "keel: $REPOS/broken.toml: not valid TOML" "$(cut -d: -f1-3 <<<"$err")"
rm "$REPOS/broken.toml"
err=$(LINEAR_KEY_ACME="" lin "$ACME" get ANB-31 2>&1 >/dev/null)
check "an unset key fails naming the variable" grep -qx "keel: LINEAR_KEY_ACME is not set" <<<"$err"
err=$(LINEAR_KEY_ACME="lin_api_WRONG" lin "$ACME" get ANB-31 2>&1 >/dev/null)
check "a key Linear refuses fails with Linear's reason" grep -q "Authentication required" <<<"$err"
check "and never prints the key it sent" test -z "$(grep -F lin_api_WRONG <<<"$err")"

out=$(lin "$ACME" get ANB-31)
eq "get prints the issue as JSON" "keel ANB-32" "$(jq -r '"\(.project.name) \(.relations.nodes[0].relatedIssue.identifier)"' <<<"$out")"
eq "get asks for the issue by its ID" "ANB-31" "$(last | jq -r .variables.id)"
eq "with its assignee" "Pat Lee" "$(jq -r .assignee.name <<<"$out")"
check "with its relations and comments" grep -q "inverseRelations.*comments" <<<"$(last | jq -r .query | tr -d '\n')"
refute "get on an issue Linear cannot find fails" lin "$ACME" get ANB-404
eq "search lists matching open issues" "ANB-31" "$(lin "$ACME" search keel skeleton | cut -f1)"
eq "in the repository's team, by the whole text" "ANB|keel skeleton" "$(last | jq -r '"\(.variables.team)|\(.variables.text)"')"

out=$(lin "$ACME" create --title "A title" --body "$T/body.md" --project keel --blocked-by ANB-31 --blocked-by ANB-32)
eq "create prints the ID, URL, team and workspace" "ANB-99 https://linear.test/ANB-99 (team ANB, workspace Stub Org)" "$out"
create_req=$(grep issueCreate "$T/linear.log" | tail -1)
eq "create files in the repository's team" "team-ANB" "$(jq -r .variables.teamId <<<"$create_req")"
eq "under the named project" "project-keel" "$(jq -r .variables.projectId <<<"$create_req")"
check "with the body file sent byte for byte" cmp -s "$T/body.md" <(jq -j .variables.description <<<"$create_req")
eq "and relates each --blocked-by as blocking it" "$(printf 'uuid-ANB-31 uuid-ANB-99 blocks\nuuid-ANB-32 uuid-ANB-99 blocks')" \
  "$(grep issueRelationCreate "$T/linear.log" | tail -2 | jq -r '"\(.variables.a) \(.variables.b) \(.query | capture("type: (?<t>[a-z]+)").t)"')"
creates=$(sent issueCreate)
refute "create refuses a missing body file" lin "$ACME" create --title t --body "$T/nope.md"
refute "create refuses a project Linear does not have" lin "$ACME" create --title t --body "$T/body.md" --project nope
eq "and files no issue for either" "$creates" "$(sent issueCreate)"

eq "update sets a state by its name" "ANB-99 Canceled" "$(lin "$ACME" update ANB-99 --state Canceled)"
eq "sending the state's ID" "state-canceled" "$(last | jq -r .variables.stateId)"
check "and leaves the description alone" test "$(last | jq -r '.variables | has("description")')" == false
lin "$ACME" update ANB-99 --body "$T/body.md" >/dev/null
eq "update --body replaces the description" "$(cat "$T/body.md")" "$(last | jq -r .variables.description)"
check "and leaves the state alone" test "$(last | jq -r '.variables | has("stateId")')" == false
updates=$(sent issueUpdate)
refute "update refuses a state the team does not have" lin "$ACME" update ANB-99 --state Nope
eq "and sends no update" "$updates" "$(sent issueUpdate)"

# What the last create or update set, besides what every create sends.
set_fields() { grep 'issueCreate\|issueUpdate' "$T/linear.log" | tail -1 | jq -cS '.variables | del(.id, .teamId, .title, .description)'; }
eq "create names whom it assigned, found by part of a name" \
  "ANB-99 https://linear.test/ANB-99 (team ANB, workspace Stub Org, assigned to Sam Birch)" \
  "$(lin "$ACME" create --title t --body "$T/body.md" --assignee Birch --priority high --parent ANB-31)"
eq "and sets the assignee, priority and parent" '{"assigneeId":"user-sam-b","parentId":"uuid-ANB-31","priority":2}' "$(set_fields)"
lin "$ACME" create --title t --body "$T/body.md" >/dev/null
eq "and sends none of them unasked" '{}' "$(set_fields)"
eq "update sets them too, and prints what Linear now holds" "ANB-99 Canceled, assigned to Pat Lee, priority Urgent, under ANB-31" \
  "$(lin "$ACME" update ANB-99 --assignee PAT@stub.test --priority Urgent --parent ANB-31)"
eq "leaving the state alone" '{"assigneeId":"user-pat","parentId":"uuid-ANB-31","priority":1}' "$(set_fields)"
lin "$ACME" update ANB-99 --assignee Pat >/dev/null
eq "an exact display name wins over a name it is part of" '{"assigneeId":"user-pat"}' "$(set_fields)"
lin "$ACME" update ANB-99 --assignee ME >/dev/null
eq "--assignee me is the key's owner, in any case" '{"assigneeId":"user-me"}' "$(set_fields)"
eq "none clears the assignee and the priority" "ANB-99 Canceled, unassigned, no priority" \
  "$(lin "$ACME" update ANB-99 --assignee none --priority none)"
eq "sending Linear's empty values" '{"assigneeId":null,"priority":0}' "$(set_fields)"
writes=$(sent 'issueCreate\|issueUpdate')
err=$(lin "$ACME" update ANB-99 --assignee Sam 2>&1 >/dev/null)
eq "a name two people share fails naming both" "keel: Sam matches more than one person: Sam Ash <sam.ash@stub.test>, Sam Birch <sam.birch@stub.test>" "$err"
err=$(lin "$ACME" create --title t --body "$T/body.md" --assignee Nobody 2>&1 >/dev/null)
eq "a name nobody has says so" "keel: no active person in this workspace matches Nobody" "$err"
err=$(lin "$ACME" update ANB-99 --priority soon 2>&1 >/dev/null)
eq "an unknown priority fails naming the ones there are" "keel: no priority named soon: use urgent, high, medium, low or none" "$err"
err=$(lin "$ACME" update ANB-99 --state Todo --assignee "" 2>&1 >/dev/null)
eq "an empty value is refused rather than dropped" "keel: --assignee needs a value" "$err"
err=$(lin "$ACME" update ANB-99 --parent ANB-404 2>&1 >/dev/null)
check "a parent Linear cannot find fails with Linear's reason" grep -q "Entity not found" <<<"$err"
err=$(lin "$ACME" update ANB-99 --state Todo --only-from Backlog --priority low 2>&1 >/dev/null)
eq "--only-from refuses a field it could drop unsaid" "keel: --only-from needs --state, and no other field" "$err"
eq "and none of these writes anything" "$writes" "$(sent 'issueCreate\|issueUpdate')"

eq "comment prints the comment's URL" "https://linear.test/comment/1" "$(lin "$ACME" comment ANB-31 --body "$T/body.md")"
eq "and posts the body file on the issue" "uuid-ANB-31|$(cat "$T/body.md")" "$(last | jq -r '"\(.variables.issueId)|\(.variables.body)"')"
eq "relate links A as blocking B" "uuid-ANB-31 uuid-ANB-32" "$(lin "$ACME" relate ANB-31 blocks ANB-32 >/dev/null && last | jq -r '"\(.variables.a) \(.variables.b)"')"

lin "$ACME" project create keel --summary "Short." --body "$T/body.md" >/dev/null
eq "project create puts the summary in description" "Short. team-ANB" "$(last | jq -r '"\(.variables.description) \(.variables.teamId)"')"
eq "and the body file in content" "$(cat "$T/body.md")" "$(last | jq -r .variables.content)"
lin "$ACME" project update keel --body "$T/body.md" >/dev/null
eq "project update sends only what it was given" "project-keel content" "$(last | jq -r '"\(.variables.id) \(.variables | del(.id) | keys | join(","))"')"
eq "project get prints the project" "keel" "$(lin "$ACME" project get keel | jq -r .name)"
eq "project order lists blockers first, then the lowest number, ignoring other relations and a blocker outside it" \
  "ANB-9 ANB-12 ANB-10 ANB-11" "$(lin "$ACME" project order keel | cut -f1 | paste -sd' ')"
eq "with each issue's state and title" "$(printf 'ANB-9\tTodo\ttANB-9')" "$(lin "$ACME" project order keel | head -1)"
eq "and the same number in two teams by team key" "ANB-5 OTH-5" "$(lin "$ACME" project order teams | cut -f1 | paste -sd' ')"
err=$(lin "$ACME" project order nope 2>&1 >/dev/null)
eq "project order on a project Linear lacks says only that" "keel: no project named nope" "$err"
eq "project order takes the project's code too, printing the same lines" "$(lin "$ACME" project order keel)" "$(lin "$ACME" project order P-ANB-12)"
eq "a code Linear does not know fails in one line naming it" "keel: no project named or coded P-ANB-999" "$(lin "$ACME" project get P-ANB-999 2>&1 >/dev/null)"
lin "$ACME" project update P-ANB-12 --body "$T/body.md" >/dev/null
eq "and project update finds the project by its code" "project-keel" "$(last | jq -r .variables.id)"
eq "a project named like another's code is found by its name" "P-ANB-7" "$(lin "$ACME" project get P-ANB-7 | jq -r .name)"
err=$(lin "$ACME" project order loop 2>&1 >/dev/null)
refute "project order fails on issues that block each other" lin "$ACME" project order loop
check "naming them" grep -q "these issues block each other: ANB-1 ANB-2" <<<"$err"
long=$(printf 'x%.0s' {1..255})
lin "$ACME" project update keel --summary "$long" >/dev/null
eq "a summary of Linear's 255 characters is sent" "$long" "$(last | jq -r .variables.description)"
requests=$(sent)
err=$(lin "$ACME" project update keel --summary "${long}x" 2>&1 >/dev/null)
check "one over is refused" grep -q "Linear allows 255" <<<"$err"
eq "before anything is sent" "$requests" "$(sent)"

# keel issue begin, from a branch named for ANB-12 in a project build whose
# branch already holds a commit headed ANB-62.
IB="$T/work/acme/begin"
git clone -q "$T/remotes/acme/app" "$IB"
git -C "$IB" switch -q -c x/anb-12-foo
git -C "$IB" commit -q --allow-empty -m "ANB-62 Build the blocker"
begin() { (cd "$IB" && "$K" issue begin "$@"; echo "exit $?"); }
said() { sed '$d' <<<"$1" | jq -r "$2"; }
res=$(begin)
eq "with no ID it takes the branch name's, and goes on from Backlog past a blocker that is done" \
  "exit 0|go|ANB-12|x/anb-12-foo|Backlog" "$(tail -1 <<<"$res")|$(said "$res" '[.result, .id, .branchName, .state] | join("|")')"
eq "it names a feature's branch feature/ and Linear's branch name without its user prefix, though the description mentions the bug template's heading" \
  "feature/anb-12-foo" "$(said "$res" .branch)"
res=$(begin ANB-60)
eq "an issue In Review exits 2 with stop" "exit 2|stop|ANB-60 is In Review" "$(tail -1 <<<"$res")|$(said "$res" '[.result, .reason] | join("|")')"
res=$(begin ANB-61)
eq "an open blocker from another project exits 2 with ask, naming it" "exit 2|ask|ANB-61 is blocked by ANB-62, still open" \
  "$(tail -1 <<<"$res")|$(said "$res" '[.result, .reason] | join("|")')"
res=$(begin ANB-63)
eq "from In Progress, one from the same project with a commit on this branch counts as cleared" "exit 0|go|In Progress|true" \
  "$(tail -1 <<<"$res")|$(said "$res" '[.result, .state, (.blockers[0].cleared | tostring)] | join("|")')"
eq "an issue filed from the bug template, with a Symptom heading, is built on fix/" "fix/anb-63-foo" "$(said "$res" .branch)"
eq "and the call is logged" '["issue begin",["begin","ANB-63"],0]' "$(tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .args, .exit]')"
res=$(begin ANB-65)
eq "but one from the same project with no commit on this branch is still open" "exit 2|ask|ANB-65 is blocked by ANB-66, still open" \
  "$(tail -1 <<<"$res")|$(said "$res" '[.result, .reason] | join("|")')"
eq "one labelled Chore among others is built on chore/" "chore/anb-65-foo" "$(said "$res" .branch)"
res=$(begin ANB-64)
eq "a state that is neither go nor stop exits 2 with ask" "exit 2|ask" "$(tail -1 <<<"$res")|$(said "$res" .result)"
git -C "$IB" switch -q -c no-issue-here
asked=$(sent IssueBegin)
res=$(begin)
eq "with neither an ID nor one in the branch name it exits 2 asking for the ID" "exit 2|ask" "$(tail -1 <<<"$res")|$(said "$res" .result)"
eq "and sends nothing to Linear" "$asked" "$(sent IssueBegin)"
eq "Linear without the issue exits 1" "exit 1" "$(begin ANB-404 2>/dev/null | tail -1)"
updates=$(sent issueUpdate)
eq "update --only-from on an issue in another state changes nothing and says so" \
  "ANB-70 In Progress (unchanged: only from Backlog, Todo)|$updates" \
  "$(lin "$ACME" update ANB-70 --state "In Progress" --only-from Backlog,Todo)|$(sent issueUpdate)"
lin "$ACME" update ANB-71 --state "In Progress" --only-from Backlog,Todo >/dev/null
eq "and moves one in a state it names" "state-in-progress" "$(last | jq -r .variables.stateId)"
refute "an empty --only-from is refused rather than moving the issue from any state" \
  lin "$ACME" update ANB-70 --state "In Progress" --only-from ""
refute "--only-from with --body is refused, since the body would be dropped with the move" \
  lin "$ACME" update ANB-70 --state "In Progress" --only-from Backlog,Todo --body "$T/body.md"
eq "an ID given in lowercase is looked up uppercased" "ANB-60" "$(begin anb-60 >/dev/null; grep IssueBegin "$T/linear.log" | tail -1 | jq -r .variables.id)"

# Every script a step calls logs each call; an unwritable log changes nothing.
EVL="$HOME/.local/state/keel/events.jsonl"
logged_calls() { # each read-only logged call's output and exit, from $ACME
  local c
  for c in "linear get ANB-31" "verdict" "stack status"; do
    # shellcheck disable=SC2086 # each call is split into its words on purpose
    (cd "$ACME" && $K $c 2>&1; echo "exit $?")
  done
}
ev_before=$(logged_calls)
eq "linear, verdict and stack each log their command, arguments and exit" \
  '[["linear get",["get","ANB-31"],0],["verdict",[],1],["stack status",["status"],1]]' \
  "$(tail -3 "$EVL" | jq -sc 'map([.cmd, .args, .exit])')"
mv "$EVL" "$T/events.saved" && mkdir "$EVL"
eq "with events.jsonl unwritable, each call's output and exit are as they were" "$ev_before" "$(logged_calls)"
rmdir "$EVL" && mv "$T/events.saved" "$EVL"

check "every request went through curl's argument log" test "$(grep -c . "$T/curl-args")" -eq "$(sent)"
check "the key never appears in any output, error, request body or curl command line" \
  test -z "$(grep -F "$STUB_KEY" "$OUT" "$T/linear.log" "$T/curl-args")"
rm "$T/stubs/curl"
kill "$LINEAR_STUB"
wait "$LINEAR_STUB" 2>/dev/null
trap 'rm -rf "$T"' EXIT
unset KEEL_LINEAR_URL LINEAR_KEY_ACME LINEAR_KEY_OTHER
rm "$REPOS/other.toml"

section "runs"
RUNS="$HOME/.local/state/keel/runs"
printf '1. Reproduce it.\n2. Narrow the cause.\n\n- Fix it at the root.\n' >"$T/steps.md"
create R1 "$ACME" feature/run-1
in_r1() { (cd "$R1" && "$K" "$@"); }
st() { (cd "$R1" && "$K" status --json .) | jq -rc "$1"; } # st <jq filter on the array>
eq "a tree with no run has an empty status" "[]" "$(in_r1 status --json .)"
in_r1 run start --playbook bug-fix --goal "The cart survives being empty." --steps "$T/steps.md" >/dev/null
eq "start records the run under the tree's key" "$R1" "$(jq -r .tree "$RUNS/${R1//[\/.]/-}/status.json")"
eq "status lists it with its playbook, goal, branch and state" '["bug-fix","The cart survives being empty.","feature/run-1","active"]' \
  "$(st '.[0] | [.playbook, .goal, .branch, .state]')"
eq "with the steps from the file, numbering and bullets dropped" '["Reproduce it.","Narrow the cause.","Fix it at the root."]' "$(st '[.[0].steps[].title]')"
# The schema in docs/status.md: every field present, with its type. A missing
# key reads as null in jq, so presence is checked by name.
eq "status follows docs/status.md version 1" "true" "$(st '.[0] | (["version","tree","branch","playbook","playbook_hash","goal","issues","state",
    "steps","current","started_at","updated_at","stale","attention","done_check","verifier","gate"] - keys) == []
  and .version == 1
  and (.tree|type) == "string" and (.branch|type) == "string" and (.playbook|type) == "string"
  and (.goal|type) == "string" and .issues == [] and (.state|IN("active","paused","done","stopped","failed"))
  and (.steps|type) == "array" and all(.steps[]; (.title|type) == "string" and (.state|IN("pending","doing","done","skipped")) and has("reason") and has("skip_code") and .skip_code == null and (.attempts|type) == "array")
  and (.current == null or (.current|type) == "number")
  and all(.started_at, .updated_at; test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")) and (.stale|type) == "boolean"
  and .attention == 0 and .done_check == null and .contract_hash == null and .verifier == null and .gate == null')"
eq "start opens step 1 as current, with one open attempt and none on the other steps" '[1,"doing",[null],[0,0]]' \
  "$(st '.[0] | [.current, .steps[0].state, [.steps[0].attempts[].ended_at], [.steps[1:][].attempts | length]]')"
refute "a second run in the same tree is refused" in_r1 run start --playbook issue --goal g --steps "$T/steps.md"
in_r1 run step 1 doing
eq "a step being worked on is the current one" "1 doing" "$(st '.[0] | "\(.current) \(.steps[0].state)"')"
in_r1 run step 1 "done"
eq "finishing it moves current to the next open step" "2" "$(st '.[0].current')"
refute "a skip needs its code" in_r1 run step 2 skip
check "a skip without one of the four codes is refused, naming them" grep -qF "not-applicable, already-done, user-said, blocked" <<<"$(in_r1 run step 2 skip no ui 2>&1)"
refute "and so is a note left unquoted" in_r1 run step 2 skip not-applicable no ui change
refute "and so are two codes given as one" in_r1 run step 2 skip "already-done user-said"
refute "and so is a code with a second line" in_r1 run step 2 skip $'blocked\nx'
refute "doing and done take no code or note" in_r1 run step 2 "done" "" "a note"
eq "leaving the step as it was" "pending" "$(st '.[0].steps[1].state')"
refute "a step past the last is refused" in_r1 run step 9 doing
in_r1 run step 2 skip already-done "the repro already names the cause"
eq "a skipped step keeps its code and its note" '["skipped","already-done","the repro already names the cause"]' "$(st '.[0].steps[1] | [.state, .skip_code, .reason]')"
eq "and current moves past it" "3" "$(st '.[0].current')"
eq "a step's attempt records when it started, when it ended and how" "1 done true" \
  "$(st '.[0].steps[0].attempts | "\(length) \(.[0].state) \(all(.[]; (.started_at|test("Z$")) and (.ended_at|test("Z$"))))"')"
eq "a run records the hash of the playbook file it followed" "$(sha256sum "$ROOT/method/playbooks/bug-fix.md" | cut -d' ' -f1)" "$(st '.[0].playbook_hash')"
in_r1 run step 1 doing
eq "going back to a finished step opens a second attempt" "done doing" "$(st '[.[0].steps[0].attempts[].state] | join(" ")')"
in_r1 run step 3 doing
in_r1 run step 3 doing
eq "starting another step closes the open attempt as left" "left" "$(st '.[0].steps[0].attempts[-1].state')"
eq "and setting a step to doing twice keeps one attempt open" "1" "$(st '.[0].steps[2].attempts | length')"
in_r1 run step 1 "done"
eq "status for a path inside the tree finds its run" "bug-fix" "$(mkdir -p "$R1/src" && cd "$R1/src" && "$K" status --json . | jq -r '.[0].playbook')"
eq "status for another tree lists nothing" "[]" "$("$K" status --json "$OTHER")"
eq "status with no path lists every run" "1" "$("$K" status --json | jq length)"

eq "a skipped step is flagged for attention in the log" "1|skipped step 2|already-done: the repro already names the cause" \
  "$(st '.[0].attention')|$(cut -f3,4 --output-delimiter='|' "$(in_r1 run dir)/decisions.tsv")"

section "runs keep their trees"
listed=$(cd "$ACME" && $K sweep 2>&1)
check "a dry sweep names the run holding the tree" grep -qxF "kept $R1: run bug-fix active at step 3, stale" <<<"$listed"
swept=$(cd "$ACME" && $K sweep --apply 2>&1)
eq "sweep keeps a clean tree whose run is active" "leased" "$(lease_status "$ACME" "$R1")"
check "and says which run holds it" grep -qF "kept $R1: run bug-fix active at step 3" <<<"$swept"
eq "and marks the run stale, since nothing runs in its tree" "true" "$(st '.[0].stale')"
jq -n --arg p "$R1" '{hook_event_name:"WorktreeRemove",worktree_path:$p}' | $K hook worktree-remove >/dev/null 2>&1
eq "WorktreeRemove keeps a tree whose run is active" "leased" "$(lease_status "$ACME" "$R1")"
create A2 "$ACME" agent-fff666
(cd "$A2" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null)
stop "$A2" fff666
eq "SubagentStop keeps its tree while the run is active" "leased" "$(lease_status "$ACME" "$A2")"
(cd "$A2" && "$K" run stop "done" >/dev/null)
stop "$A2" fff666
eq "and returns it once the run has ended" "available" "$(lease_status "$ACME" "$A2")"

printf 'Goal: the cart.\nNext: write the regression test.\n' | in_r1 run pause >/dev/null
eq "pause sets the run to paused" "paused" "$(st '.[0].state')"
eq "and closes the open attempt as paused" "paused" "$(st '.[0].steps[2].attempts[-1].state')"
eq "with the resume note in its folder" "Next: write the regression test." "$(tail -1 "$(in_r1 run dir)/resume.md")"
eq "a paused run is not stale" "false" "$(st '.[0].stale')"
(cd "$ACME" && $K sweep --apply >/dev/null 2>&1)
eq "sweep keeps a tree whose run is paused" "leased" "$(lease_status "$ACME" "$R1")"
in_r1 run step 3 doing
eq "moving a step resumes a paused run" "active" "$(st '.[0].state')"

in_r1 run start --playbook issue --goal "Another goal." --steps "$T/steps.md" --replace >/dev/null
eq "--replace starts the new run" "issue" "$(st '.[0].playbook')"
eq "and archives the old one as stopped" "stopped replaced by a new run" \
  "$(jq -r 'select(.note == "replaced by a new run") | "\(.state) \(.note)"' "$RUNS"/archive/*/*/status.json)"
eq "closing its open attempt as ended" "ended" \
  "$(jq -r 'select(.note == "replaced by a new run") | .steps[2].attempts[-1].state' "$RUNS"/archive/*/*/status.json)"
(cd "$ACME" && "$K" run stop stopped --tree "$R1" --note "cleared by hand" >/dev/null)
eq "stop --tree ends a run from outside its tree" "[]" "$(in_r1 status --json .)"
eq "and archives it with its state and note" "stopped" "$(jq -r 'select(.note == "cleared by hand") | .state' "$RUNS"/archive/*/*/status.json)"
(cd "$ACME" && $K sweep --apply >/dev/null 2>&1)
eq "with the run ended, sweep returns the clean tree" "available" "$(lease_status "$ACME" "$R1")"

(cd "$ACME" && "$K" run start --playbook investigation --goal g --steps "$T/steps.md" >/dev/null)
eq "a run starts in a repository's main checkout too" "$ACME" "$("$K" status --json "$ACME" | jq -r '.[0].tree')"
# An archive already holding a run that started in the same second.
key=${ACME//[\/.]/-}
mkdir -p "$RUNS/archive/$key/$(jq -r .started_at "$RUNS/$key/status.json")"
(cd "$ACME" && "$K" run stop "done" >/dev/null)
eq "ending it never overwrites a run archived in the same second" "2" "$(find "$RUNS/archive/$key" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')"

section "runs are written whole"
create R2 "$ACME" feature/run-2
(cd "$R2" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null)
f="$RUNS/${R2//[\/.]/-}/status.json"
# A run recorded before attempts existed has no attempts key on its steps, and
# one from before issues no issues key.
jq 'del(.playbook_hash, .steps[].attempts, .issues)' "$f" >"$T/old-run.json" && mv "$T/old-run.json" "$f"
eq "status lists no issues for a run recorded before issues" "[]" "$("$K" status --json "$R2" | jq -c '.[0].issues')"
(cd "$R2" && "$K" run step 1 doing)
out=$(cd "$R2" && "$K" run issue add ANB-7 2>&1)
eq "a run recorded before attempts starts recording them" "1" "$(jq '.steps[0].attempts | length' "$f")"
eq "and one recorded before issues takes an issue, with no error" '|["ANB-7"]' "$out|$(jq -c .issues "$f")"
(for _ in {1..60}; do (cd "$R2" && "$K" run step 1 doing && "$K" run step 1 "done") >/dev/null; done) &
writer=$!
torn=0
while kill -0 "$writer" 2>/dev/null; do jq -e .steps "$f" >/dev/null 2>&1 || torn=$((torn + 1)); done
wait "$writer"
eq "a reader polling during writes never sees a partial file" "0" "$torn"
# A step whose attempts jq can read but the step filter cannot index.
jq '.steps[0].attempts = "x"' "$f" >"$T/bad-run.json" && mv "$T/bad-run.json" "$f"
cp "$f" "$T/before.json"
beside=$(ls -A "$(dirname "$f")")
out=$(cd "$R2" && "$K" run step 1 doing 2>&1) && rc=0 || rc=$?
check "a step whose update fails in jq exits non-zero" test "$rc" -ne 0
check "with jq's error" grep -qF "jq: error" <<<"$out"
check "and leaves status.json as it was" cmp -s "$T/before.json" "$f"
eq "with nothing left beside it" "$beside" "$(ls -A "$(dirname "$f")")"
jq '.steps[0].attempts = []' "$f" >"$T/bad-run.json" && mv "$T/bad-run.json" "$f"
(cd "$R2" && "$K" run step 2 doing && "$K" run step 2 skip already-done "covered by step 1") >/dev/null
eq "skipping a step being worked on closes its attempt as skipped" "skipped" "$(jq -r '.steps[1].attempts[-1].state' "$f")"
(cd "$R2" && "$K" run step 3 skip blocked >/dev/null)
eq "a skip with a code and no note has a null reason" '["blocked",null]' "$(jq -c '.steps[2] | [.skip_code, .reason]' "$f")"
(cd "$R2" && "$K" run stop "done" >/dev/null)
(cd "$R2" && "$K" run start --playbook no-such-playbook --goal g --steps "$T/steps.md" >/dev/null)
eq "a run for a playbook with no file records a null hash" "null" "$(jq -r .playbook_hash "$f")"
(cd "$R2" && "$K" run stop stopped >/dev/null)

# A branch holding the team's id inside a longer word, another team's id, and
# two of the team's ids in mixed case: the run lists only the first whole one.
git -C "$R2" switch -q -c fix/xanb-9-abc-7-Anb-140-anb-141
in_r2() { (cd "$R2" && "$K" "$@"); }
in_r2 run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null
eq "a run starts with the first whole id of the repository's team in its branch, in capitals" '["ANB-140"]' "$(jq -c .issues "$f")"
in_r2 run issue add abc-7
eq "issue add takes any team's id, in capitals, after those listed" '["ANB-140","ABC-7"]' "$(jq -c .issues "$f")"
inode=$(stat -c %i "$f")
eq "adding a listed id again exits 0 and leaves status.json untouched" "0 $inode" "$(in_r2 run issue add Abc-7 && echo "$? $(stat -c %i "$f")")"
out=$(in_r2 run issue add ANB140 2>&1) && rc=0 || rc=$?
eq "a malformed id is refused, changing nothing" '1|keel: ANB140 is not an issue id, such as ABC-123|["ANB-140","ABC-7"]' "$rc|$out|$(jq -c .issues "$f")"
in_r2 run pause </dev/null >/dev/null
in_r2 run issue add ANB-150
eq "a paused run takes an id and stays paused" '["ANB-140","ABC-7","ANB-150"] paused' "$(jq -c .issues "$f") $(jq -r .state "$f")"
in_r2 run stop stopped >/dev/null

# Steps from the playbook itself, and --next, in a tree of their own.
create RN "$ACME" feature/run-next
in_rn() { (cd "$RN" && "$K" "$@"); }
stn() { (cd "$RN" && "$K" status --json .) | jq -rc "$1"; }
in_rn run start --playbook issue --goal g >/dev/null
eq "without --steps a run records its playbook's numbered steps word for word" \
  "$(sed -nE 's/^[0-9]+\.[[:space:]]+//p' "$ROOT/method/playbooks/issue.md" | jq -Rsc 'split("\n")[:-1]')" "$(stn '[.[0].steps[].title]')"
in_rn run step 3 doing
in_rn run step 3 "done" --next
eq "done --next closes the step and starts the next in one call" '[3,"done","doing",4]' \
  "$(stn '.[0] | [3, .steps[2].state, .steps[3].state, .current]')"
in_rn run step 4 skip blocked 'no "browser"; here' --next
eq "and so does a skip, keeping its code and note" '["skipped","blocked","no \"browser\"; here","doing",5]' \
  "$(stn '.[0] | [.steps[3].state, .steps[3].skip_code, .steps[3].reason, .steps[4].state, .current]')"
last_step=$(stn '.[0].steps | length')
st_before=$(cat "$(in_rn run dir)/status.json")
err=$(in_rn run step "$last_step" "done" --next 2>&1)
check "--next on the last step is refused with why" grep -q "is the last, so there is no step for --next to start" <<<"$err"
eq "changing nothing" "$st_before" "$(cat "$(in_rn run dir)/status.json")"
check "--next after doing is refused, by its own check" grep -qF "follows done or skip, not doing" <<<"$(in_rn run step 6 doing --next 2>&1)"
: >"$T/empty-steps.md"
check "a playbook with no file needs --steps" grep -q "no playbook named no-such: give its steps with --steps" <<<"$(in_rn run start --playbook no-such --goal g --replace 2>&1)"
refute "a replacing run with no steps is refused" in_rn run start --playbook bug-fix --goal g --steps "$T/empty-steps.md" --replace
eq "before the run it would replace is archived" "issue active" "$(stn '.[0] | "\(.playbook) \(.state)"')"
in_rn run stop stopped >/dev/null

# ANB-158: a run's stage is its current step's, from the stage heading above
# that step in the playbook, so a person reads where a run is at a glance.
in_rn run start --playbook bug-fix --goal g >/dev/null
eq "a bug-fix run on its reproduce step is understanding" "understanding" "$(stn '.[0].stage')"
for n in 1 2 3; do in_rn run step "$n" "done" --next >/dev/null; done
eq "and on its step that runs the repro again, checking" "checking" "$(stn '.[0].stage')"
in_rn run start --playbook bug-fix --goal g --steps "$T/steps.md" --replace >/dev/null
eq "a run from a steps file has a null stage, on the run and every step, though its playbook has them" '[null,[[true,null]]]' \
  "$(stn '.[0] | [.stage, (.steps | map([has("stage"), .stage]) | unique)]')"
# A playbook edit that drops or misspells a heading, or moves a step under the
# wrong one, would leave a run with no stage or one that goes backwards.
for f in "$ROOT"/method/playbooks/*.md; do
  p=$(basename "$f" .md)
  [[ "$p" == README ]] && continue
  in_rn run start --playbook "$p" --goal g --replace >/dev/null
  # The playbook's name is checked too, so a start that failed cannot pass on
  # the run before it.
  eq "every $p step has a stage, and its stages run in order" "$p true" \
    "$(stn '["understanding","building","checking","shipping"] as $o
      | .[0] | "\(.playbook) \([.steps[].stage as $s | $o | index($s)] | (all(. != null) and . == sort))"')"
done
in_rn run stop stopped >/dev/null

section "contracts"
create R3 "$ACME" feature/run-3
in_r3() { (cd "$R3" && "$K" "$@"); }
st3() { (cd "$R3" && "$K" status --json .) | jq -rc "$1"; }
hook_stop() { jq -n --arg c "$R3" '{hook_event_name:"Stop",cwd:$c,stop_hook_active:false}' | $K hook stop; }
last_row() { tail -1 "$(in_r3 run dir)/decisions.tsv" | cut -f"$1" --output-delimiter='|'; }
contract() { # contract <done command> [budget] -> a contract file
  {
    printf 'goal: done.txt exists\ndone: %s\ngive-up: never\n' "$1"
    [[ -z "${2:-}" ]] || printf 'budget: %s\n' "$2"
    printf 'grants: commit\n\nNotes.\n'
  } >"$T/contract.md"
  echo "$T/contract.md"
}
printf 'goal: g\n\ndone: true\n' >"$T/no-done.md"
err=$(in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/no-done.md" 2>&1)
check "a contract with no done: line in its header is refused" grep -q "no done: line" <<<"$err"
err=$(in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract "test -f done.txt" 2x)" 2>&1)
check "a budget that is not a duration is refused" grep -q "not a duration" <<<"$err"
printf 'done: false\ngrants: deploy\n' >"$T/bad-grant.md"
err=$(in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/bad-grant.md" 2>&1)
check "a grant keel does not know is refused, naming the ones it knows" grep -qF "grants: deploy is not none, or one of commit, push, draft-pr, pr, queue, merge" <<<"$err"
err=$(in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract true)" 2>&1)
check "a done check that already passes is refused" grep -q "already passes" <<<"$err"
eq "and starts no run" "[]" "$(in_r3 status --json .)"
in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract true)" --allow-passing >/dev/null
check "unless --allow-passing" test "$(st3 '.[0].contract_hash')" != null
in_r3 run stop stopped >/dev/null

in_r3 run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null
eq "a run with no contract is never held" "" "$(hook_stop)"
in_r3 run stop "done" >/dev/null
in_r3 run start --playbook issue --goal "done.txt exists" --steps "$T/steps.md" --contract "$(contract 'test -f done.txt && echo checked || { echo "no done.txt yet"; exit 3; }' 1h)" >/dev/null
eq "start records the contract's hash" "$(sha256sum "$T/contract.md" | cut -d' ' -f1)" "$(st3 '.[0].contract_hash')"
cp "$T/contract.md" "$T/approved.md"
refute "a second contracted run in a held tree is refused" in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract "touch $T/ran; false")"
check "before its done command ever runs" test ! -e "$T/ran"
cp "$T/approved.md" "$T/contract.md"
out=$(hook_stop)
eq "a failing done check blocks the turn" "block" "$(jq -r .decision <<<"$out")"
check "quoting the failure" grep -qF "no done.txt yet" <<<"$(jq -r .reason <<<"$out")"
check "and naming the give-up file" grep -qF "$(in_r3 run dir)/giveup.md" <<<"$(jq -r .reason <<<"$out")"
check "and the done command, so a check that fails silently still says what to fix" grep -qF 'test -f done.txt' <<<"$(jq -r .reason <<<"$out")"
eq "the check is recorded in status, at HEAD" "3 false $(git -C "$R3" rev-parse HEAD)" "$(st3 '.[0].done_check | "\(.exit) \(.passed) \(.head)"')"
eq "logged and flagged for attention" "done check|fail, exit 3|yes" "$(last_row 3,6,7)"
eq "and counted" "1" "$(st3 '.[0].attention')"
in_r3 run decide "kept the old parser" --why "the new one drops comments" --evidence src/parse.ts:12 --attention
eq "decide adds the agent's own row" "kept the old parser|the new one drops comments|src/parse.ts:12" "$(last_row 3,4,5)"
eq "and --attention counts it" "2" "$(st3 '.[0].attention')"
refute "a decision needs its evidence" in_r3 run decide "x" --why y
touch "$R3/done.txt"
eq "a passing done check lets the turn end" "" "$(hook_stop)"
eq "and records the pass" "0 true checked" "$(st3 '.[0].done_check | "\(.exit) \(.passed) \(.tail)"')"
eq "logged without a flag" "pass|" "$(last_row 6,7)"
eq "and not counted" "2" "$(st3 '.[0].attention')"
eq "a pass does not end the run on its own" "active" "$(st3 '.[0].state')"
git -C "$R3" commit -q --allow-empty -m "after the check"
rm "$R3/done.txt"
# ANB-176: with no pass recorded at HEAD, keel run stop done runs the check
# itself, so the agent still cannot declare the run done.
err=$(in_r3 run stop "done" 2>&1)
eq "a contracted run is not done while its check fails at HEAD, which stop runs itself" "1|active" "$?|$(st3 '.[0].state')"
check "saying so, with the check's output" grep -qF "no done.txt yet" <<<"$err"
eq "and records the fail at HEAD, flagged" "3 false $(git -C "$R3" rev-parse HEAD)|done check|fail, exit 3|yes" \
  "$(st3 '.[0].done_check | "\(.exit) \(.passed) \(.head)"')|$(last_row 3,6,7)"
sed -i 's/^done: .*/done: touch done.txt/' "$(in_r3 run dir)/contract.md"
out=$(hook_stop)
eq "a contract changed mid-run blocks the turn" "block" "$(jq -r .decision <<<"$out")"
eq "and is flagged" "contract changed mid-run|yes" "$(last_row 3,7)"
check "and its changed command never runs" test ! -f "$R3/done.txt"
err=$(in_r3 run stop "done" 2>&1)
eq "nor does stopping as done run it, refusing and naming the change" "1|active" "$?|$(st3 '.[0].state')"
check "saying so" grep -qF "contract changed after it started, so its done check was not run" <<<"$err"
check "and the changed command still never ran" test ! -f "$R3/done.txt"
cp "$T/contract.md" "$(in_r3 run dir)/contract.md"
in_r3 run step 1 doing
echo "the parser cannot be fixed without the vendor" >"$(in_r3 run dir)/giveup.md"
eq "a written give-up lets the failing turn end" "" "$(hook_stop)"
eq "and stops the run with the reason" "stopped gave up" "$(st3 '.[0] | "\(.state) \(.reason)"')"
eq "closing the open attempt as ended" "ended" "$(st3 '.[0].steps[0].attempts[-1].state')"
eq "flagged for attention" "gave up|yes" "$(last_row 3,7)"
eq "a run that gave up stays listed for its attention" "1" "$(in_r3 status --json . | jq length)"
eq "but no longer holds the tree" "" "$(cd "$ACME" && $K sweep 2>&1 | grep -F "kept $R3: run")"
rm "$(in_r3 run dir)/giveup.md"
eq "a stopped run is never held again" "" "$(hook_stop)"
# ANB-176: a run whose check has not passed at HEAD, as one landing a PR has
# not until the merge, ends done the moment the check keel runs passes.
in_r3 run start --playbook issue --goal "stops on its own check" --steps "$T/steps.md" --contract "$(contract 'test -f done.txt && echo landed || exit 3')" >/dev/null
touch "$R3/done.txt"
eq "stopping as done with no pass recorded runs the check, and a pass archives the run done" "run done; archived|[]" \
  "$(in_r3 run stop "done" 2>&1)|$(in_r3 status --json .)"
landed=$(jq -c 'select(.goal == "stops on its own check")' "$RUNS"/archive/*/*/status.json)
eq "recording the pass at HEAD" "done 0 true landed $(git -C "$R3" rev-parse HEAD)" \
  "$(jq -r '"\(.state) \(.done_check.exit) \(.done_check.passed) \(.done_check.tail) \(.done_check.head)"' <<<"$landed")"
eq "and logging it unflagged" "done check|pass|" \
  "$(tail -1 "$(dirname "$(grep -l '"stops on its own check"' "$RUNS"/archive/*/*/status.json)")/decisions.tsv" | cut -f3,6,7 --output-delimiter='|')"
rm "$R3/done.txt"
# A done check that measures a PR landing says so with lands: true.
printf 'done: false\nlands: yes\n' >"$T/bad-lands.md"
err=$(in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/bad-lands.md" 2>&1)
check "a lands: line other than true is refused" grep -qF "lands: yes is not true" <<<"$err"
printf 'goal: g\ndone: echo not merged; exit 3\nlands: true\nbudget: 1h\ngrants: commit\n\nNotes.\n' >"$T/lands.md"
in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/lands.md" >/dev/null
out=$(hook_stop | jq -r .reason)
check "a landing run's failing check still blocks the turn, telling it to wait with keel pr wait" grep -qF 'Wait for it with `keel pr wait`' <<<"$out"
refute "and never to write a give-up file" grep -q "giveup.md" <<<"$out"
in_r3 run stop stopped >/dev/null
in_r3 run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract "test -f done.txt" 1h30m)" >/dev/null
eq "a new run archives the one that gave up" "stopped" "$(jq -r 'select(.reason == "gave up") | .state' "$RUNS"/archive/*/*/status.json)"
eq "a budget not yet spent still holds the turn" "block" "$(hook_stop | jq -r .decision)"
in_r3 run step 1 doing
# Started two hours ago, past its budget of an hour and a half.
jq --arg t "$(date -u -d '2 hours ago' +%Y-%m-%dT%H:%M:%SZ)" '.started_at = $t' "$(in_r3 run dir)/status.json" >"$T/backdated.json"
mv "$T/backdated.json" "$(in_r3 run dir)/status.json"
out=$(hook_stop)
eq "a spent budget lets the failing turn end" "null" "$(jq -r .decision <<<"$out")"
check "asking for a give-up write-up" grep -q "giveup.md" <<<"$(jq -r .systemMessage <<<"$out")"
eq "and fails the run for its budget" "failed budget" "$(st3 '.[0] | "\(.state) \(.reason)"')"
eq "closing the open attempt as ended" "ended" "$(st3 '.[0].steps[0].attempts[-1].state')"

section "runs a tree's last lease left"
# ANB-155: returning a tree does not end its run, so keel provision, which
# treehouse runs on every new lease, archives the run the last lease left.
leftover() { jq -r 'select(.note == "tree leased again") | "\(.state) \(.reason)"' "$RUNS/archive/${R3//[\/.]/-}"/*/status.json; }
$K provision "$R3"
eq "provision archives a run that ended on its own, keeping its state" "[]|failed budget" "$(in_r3 status --json .)|$(leftover)"
in_r3 run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null
in_r3 run pause </dev/null >/dev/null
$K provision "$R3"
eq "and a paused one as stopped" "[]|failed budget stopped null" "$(in_r3 status --json .)|$(leftover | paste -sd' ')"
in_r3 run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null
# A run whose status update fails in jq, so it cannot be archived.
f3="$(in_r3 run dir)/status.json"
jq '.steps[0].attempts = "x"' "$f3" >"$T/bad-run.json" && mv "$T/bad-run.json" "$f3"
acme_config 'provision.run = "pwd >>.provisioned"'
res=$($K provision "$R3" 2>&1 >/dev/null; echo "exit $?")
eq "a run it cannot archive is named in one keel: line, and provisioning goes on" \
  "keel: could not end the run left in $R3: jq: error|exit 0|$R3" \
  "$(sed '$d' <<<"$res" | cut -c1-$((${#R3} + 47)) | paste -sd'#')|$(tail -1 <<<"$res")|$(cat "$R3/.provisioned" 2>/dev/null)"
eq "leaving the run listed as it was, never archived still active" "active|failed budget stopped null" \
  "$(st3 '.[0].state')|$(leftover | paste -sd' ')"
jq '.steps[0].attempts = []' "$f3" >"$T/bad-run.json" && mv "$T/bad-run.json" "$f3"
in_r3 run stop stopped >/dev/null
acme_config
rm "$R3/.provisioned"

section "grants"
# A clone of its own, and a contract per case. guard_why prints the reason git-guard gives, if any, and
# "hook failed" when the hook errors, since Claude Code then blocks the command:
# an empty reason alone would read an erroring guard as one that lets it through.
GR="$T/work/acme/granted"
git clone -q "$T/remotes/acme/app" "$GR"
git -C "$GR" switch -q -c feature/granted origin/develop
guard_why() { # guard_why <command> [cwd] -> deny reason, nothing, or "hook failed"
  local out
  out=$(jq -n --arg c "$1" --arg d "${2:-$GR}" '{tool_input: {command: $c}, cwd: $d}' | $K hook git-guard) || {
    echo "hook failed"
    return
  }
  jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out"
}
granted() { # granted <grants> -> starts a contracted run in GR
  (cd "$GR" && "$K" run stop stopped >/dev/null 2>&1)
  printf 'goal: g\ndone: test -f never\nbudget: 4h\ngrants: %s\n' "$1" >"$T/grant-contract.md"
  (cd "$GR" && "$K" run start --playbook autonomous-run --goal g --steps "$T/steps.md" --contract "$T/grant-contract.md" >/dev/null)
}
# Each call is a fresh verifier, with its own agent id, unless one is given.
VERIFIERS=0
verifier_says() { # verifier_says <last message> [agent id]
  VERIFIERS=$((VERIFIERS + 1))
  jq -n --arg c "$GR" --arg m "$1" --arg a "${2:-v$VERIFIERS}" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:$a,agent_type:"keel-verifier",last_assistant_message:$m}' |
    $K hook subagent-stop
}
gst() { (cd "$GR" && "$K" status --json .) | jq -rc "$1"; }
PUSH_ARGS="push -u origin HEAD:feature/granted"
PUSH="git $PUSH_ARGS"

eq "outside a run a commit is let through" "" "$(guard_why "git commit -m x")"
eq "and so is keel merge, which /keel-merge runs on the user's ask" "" "$(guard_why "keel merge squash 12")"
eq "and so is a push" "" "$(guard_why "$PUSH")"
granted commit
eq "granted commit, a commit on the run's branch goes through" "" "$(guard_why "git commit -m 'fix the parser'")"
eq "and so does the commit plumbing on its branch" "" "$(guard_why "git update-ref refs/heads/feature/granted abc123 def456")"
check "a push names the missing push grant" grep -qF 'does not grant `push`' <<<"$(guard_why "$PUSH")"
check "and is logged for attention" grep -q "refused .git push.*yes$" "$(cd "$GR" && "$K" run dir)/decisions.tsv"
check "a draft PR names the missing draft-pr grant" grep -qF 'does not grant `draft-pr`' <<<"$(guard_why "gh pr create --draft --base develop --title t")"
check "--amend is refused" grep -q "never amends" <<<"$(guard_why "git commit --amend -m x")"
check "moving another branch with update-ref is refused" grep -q "only its own branch" <<<"$(guard_why "git update-ref refs/heads/main abc123")"
git -C "$GR" switch -q -c elsewhere
check "a commit on another branch is refused" grep -q "only on its branch" <<<"$(guard_why "git commit -m x")"
git -C "$GR" switch -q feature/granted
check "through git -C as well" grep -qF 'does not grant `push`' <<<"$(guard_why "git -C $GR $PUSH_ARGS" "$T")"
check "a wrapper it cannot see into is refused" grep -q "cannot see inside" <<<"$(guard_why "bash -c '$PUSH'")"
granted none
check "without the commit grant a commit is refused" grep -qF 'does not grant `commit`' <<<"$(guard_why "git commit -m x")"

granted "commit, push, draft-pr"
check "granted push, a push before /keel-verify names the missing verdict" grep -q "a passing verifier" <<<"$(guard_why "$PUSH")"
check "and so does a draft PR" grep -q "a passing verifier" <<<"$(guard_why "gh pr create --draft --base develop --title t")"
(cd "$GR" && "$K" run step 2 doing)
verifier_says $'Ran the tests.\nVERDICT: pass'
eq "the verifier's pass is recorded against the tree" "pass $(git -C "$GR" rev-parse 'HEAD^{tree}')" "$(gst '.[0].verifier | "\(.verdict) \(.tree)"')"
VH="$HOME/.local/state/keel/verdicts.jsonl"
eq "and kept in the verdict history with the run's playbook and step" "pass autonomous-run 2 $(gst '.[0].started_at')" \
  "$(jq -sr --arg p "$GR" '[.[] | select(.path == $p)] | last | "\(.verdict) \(.playbook) \(.step) \(.run_started_at)"' "$VH")"
eq "with the verifier passing on this tree, the push goes through, with no gate" "" "$(guard_why "$PUSH")"
# Ways round the grants, each refused even with every grant and a passing verifier.
denied() { # denied <name> <command> [cwd]: the guard refuses it, and does not crash
  local why
  why=$(guard_why "$2" "${3:-$GR}")
  if [[ -n "$why" && "$why" != "hook failed" ]]; then pass "$1"; else fail "$1" "let through: $2"; fi
}
denied "quotes do not hide a force-push" "git pu''sh -u origin HEAD:main --force"
denied "nor an amend" "git com''mit --amend -m x"
denied "nor a quoted gh" "'gh' pr ready 12"
denied "nor a tab before pr" "$(printf 'gh\tpr ready 12')"
denied "a second -C aimed back at the run's tree is followed" "cd /tmp && git -C $GR -C . push --force origin HEAD:main" /tmp
denied "GIT_DIR aimed at the run is refused" "GIT_DIR=$GR/.git git push --force origin HEAD:main"
denied "and so is --git-dir" "git --git-dir=$GR/.git push --force origin HEAD:main"
denied "a push chained after a new commit is refused, since the verdicts are read first" "git commit --allow-empty -m bad && $PUSH"
denied "and after a branch switch" "git switch -q elsewhere && $PUSH"
denied "a commit chained after a switch to another branch is refused" "git switch -q main && git commit --allow-empty -m x"
denied "a flag before the pr subcommand does not hide a merge" "gh pr --repo o/r merge 12"
denied "nor -R" "gh pr -R o/r merge 12"
denied "a gh alias is refused" "gh m 12"
denied "send-pack is refused" "git send-pack origin HEAD:refs/heads/main"
denied "a keel merge inside a wrapper is refused" "bash -c 'keel merge squash 12'"
denied "and so is a keel queue" "bash -c 'keel queue 12'"
denied "update-ref -m does not pass another ref as the run's" "git update-ref -m refs/heads/feature/granted refs/heads/main HEAD"
denied "moving a branch with branch -f is refused" "git branch -f main HEAD"
denied "renaming one with -M is refused" "git branch -M main"
denied "retargeting with -Bmain is refused" "gh pr edit 12 -Bmain"
denied "a PR from another head is refused" "gh pr create --draft --base develop --head main --title t"
denied "a PR into another repository is refused" "gh pr create --draft --base develop -R someone/else --title t"
denied "approving a PR is refused" "gh pr review 12 --approve"
eq "a push on its own is still let through" "" "$(guard_why "$PUSH")"
eq "and so is reading a PR" "" "$(guard_why "gh pr view 12")"
eq "and so does a draft PR into the base" "" "$(guard_why "gh pr create --draft --base develop --title t --body b")"
check "a PR that is not a draft is refused" grep -q "only draft PRs" <<<"$(guard_why "gh pr create --base develop --title t")"
check "a PR into another base is refused" grep -q "pass --base develop" <<<"$(guard_why "gh pr create --draft --base main --title t")"
echo 'match = [' >"$REPOS/broken.toml"
check "with a broken repo config, a draft PR is refused, saying why" \
  grep -qF "keel cannot tell the base here: $REPOS/broken.toml: not valid TOML" <<<"$(guard_why "gh pr create --draft --base develop --title t --body b")"
rm "$REPOS/broken.toml"
for c in "gh pr merge 12 --squash" "gh pr ready 12" "gh pr close 12" "keel review post 12 --event COMMENT --body b --head x"; do
  check "\`$c\` is refused in a run whatever the grants" grep -q "never done inside a run" <<<"$(guard_why "$c")"
done
for c in "keel merge squash 12" "$K merge commit 12"; do
  check "\`$c\` is refused in a run whose contract does not grant merge" grep -qF 'does not grant `merge`' <<<"$(guard_why "$c")"
done
check "a force-push is refused" grep -q "never force-pushes" <<<"$(guard_why "git push --force -u origin HEAD:feature/granted")"
check "a push to another refspec is refused" grep -q "only its own branch" <<<"$(guard_why "git push -u origin HEAD:main")"
check "deleting a branch is refused" grep -q "or deletes a branch" <<<"$(guard_why "git branch -D elsewhere")"
check "retargeting a PR is refused" grep -q "never retargets" <<<"$(guard_why "gh pr edit 12 --base main")"

git -C "$GR" commit -q --allow-empty -m "same code, new commit"
eq "a new commit that leaves the tree unchanged keeps the verdict" "" "$(guard_why "$PUSH")"
echo change >"$GR/changed" && git -C "$GR" add changed && git -C "$GR" commit -q -m "new code"
check "a change to the code needs the verifier again" grep -q "a passing verifier on this code" <<<"$(guard_why "$PUSH")"
verifier_says "Looked at it, seems fine."
eq "a verifier that ends without a VERDICT line records fail" "fail" "$(gst '.[0].verifier.verdict')"
check "with the reason" grep -q "without a VERDICT line" <<<"$(gst '.[0].verifier.findings')"
verifier_says $'VERDICT: fail\nnpm test fails: parse.test.ts expected 3, got 2'
eq "a failing verdict keeps its findings" "npm test fails: parse.test.ts expected 3, got 2" "$(gst '.[0].verifier.findings')"
check "and is flagged for attention" grep -q "verifier: fail.*yes$" "$(cd "$GR" && "$K" run dir)/decisions.tsv"
jq -n --arg c "$GR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"x",agent_type:"keel-agent",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
eq "only a keel-verifier's verdict is recorded" "fail" "$(gst '.[0].verifier.verdict')"
granted "commit, push, pr"
check "granted pr, a PR that is not a draft still needs the verifier" grep -q "a passing verifier" <<<"$(guard_why "gh pr create --base develop --title t")"
verifier_says $'Ran the tests.\nVERDICT: pass'
eq "and with its pass, the PR goes through" "" "$(guard_why "gh pr create --base develop --title t --body b")"
eq "and so does a draft" "" "$(guard_why "gh pr create --draft --base develop --title t --body b")"
# A contract edited mid-run grants nothing, even what it granted before the edit.
granted "commit, push, draft-pr"
verifier_says $'Ran the tests.\nVERDICT: pass'
sed -i 's/^grants: .*/grants: commit, push, pr/' "$(cd "$GR" && "$K" run dir)/contract.md"
check "a contract edited to add pr does not let a PR that is not a draft through, naming the change" \
  grep -qF "the run's contract changed after it started, so none of its grants hold: put it back as approved, or stop the run" <<<"$(guard_why "gh pr create --base develop --title t --body b")"
check "and the refusal is flagged for attention" grep -q "refused .gh pr create --base develop.*contract changed.*yes$" "$(cd "$GR" && "$K" run dir)/decisions.tsv"
check "nor a commit it granted before" grep -qF "contract changed after it started" <<<"$(guard_why "git commit -m x")"
eq "a command that needs no grant still goes through" "" "$(guard_why "gh pr view 12")"
granted "commit, merge"
eq "granted merge, keel merge goes through, since it checks the verdict at the PR's head itself" "" "$(guard_why "keel merge squash 12")"
check "while gh pr merge is still refused" grep -q "never done inside a run" <<<"$(guard_why "gh pr merge 12 --squash")"
sed -i 's/^grants: .*/grants: commit, push, merge/' "$(cd "$GR" && "$K" run dir)/contract.md"
check "once the contract is edited, keel merge is refused, naming the change" grep -qF "contract changed after it started" <<<"$(guard_why "keel merge squash 12")"
(cd "$GR" && "$K" run stop stopped >/dev/null)
eq "once the run ends, a push behaves as outside a run" "" "$(guard_why "$PUSH")"

# Outside a run the verdict is still recorded by the hook, so /keel-ship reads it
# from `keel verdict` rather than from the session that did the work.
vd() { (cd "$GR" && "$K" verdict 2>&1); }
verifier_says $'Ran the tests.\nVERDICT: pass'
eq "outside a run, keel verdict passes on the code the verifier passed" "pass" "$(vd | head -1)"
check "and exits 0" bash -c "cd '$GR' && '$K' verdict >/dev/null"
eq "with --json it prints the record" "pass $(git -C "$GR" rev-parse 'HEAD^{tree}')" "$(cd "$GR" && "$K" verdict --json | jq -r '"\(.verdict) \(.tree)"')"
echo again >"$GR/changed" && git -C "$GR" commit -q -am "newer code"
check "a change to the code fails it" bash -c "! (cd '$GR' && '$K' verdict >/dev/null 2>&1)"
check "and says to verify again" grep -q "/keel-verify again" <<<"$(vd)"
verifier_says $'VERDICT: fail\nthe parser drops the last row'
check "a failing verdict fails it" bash -c "! (cd '$GR' && '$K' verdict >/dev/null 2>&1)"
eq "the history keeps the pass before it, with no run fields outside a run" "pass null null null|fail null null null" \
  "$(jq -sr --arg p "$GR" '[.[] | select(.path == $p)][-2:] | map("\(.verdict) \(.run_started_at) \(.playbook) \(.step)") | join("|")' "$VH")"
check "and shows the findings" grep -q "the parser drops the last row" <<<"$(vd)"
# Failed rounds are counted per branch since its last pass, so /keel-verify knows when to stop.
eq "each verdict records the branch its tree was on" "$(git -C "$GR" branch --show-current)" "$(jq -sr --arg p "$GR" '[.[] | select(.path == $p)] | last | .branch' "$VH")"
verifier_says $'Ran the tests.\nVERDICT: pass'
verifier_says $'VERDICT: fail\nCATEGORY: behaviour\nfirst'
check "a fail after a pass is the branch's first failed round" grep -q "failed round 1 of 3" <<<"$(vd)"
verifier_says $'VERDICT: fail\nCATEGORY: behaviour\nsecond'
echo '{"path": "cut off' >>"$VH"
check "a history line that does not parse leaves the count alone" grep -q "failed round 2 of 3" <<<"$(vd)"
sed -i '$d' "$VH"
verifier_says $'VERDICT: fail\nCATEGORY: behaviour\nthird'
check "the third says to stop and put the findings to the user" grep -q "failed round 3 of 3 on .*: stop and put the open findings to the user" <<<"$(vd)"
check "and keel verdict still fails it" bash -c "! (cd '$GR' && '$K' verdict >/dev/null 2>&1)"
verifier_says $'Ran the tests.\nVERDICT: pass'
verifier_says $'VERDICT: fail\nCATEGORY: suite\nagain'
check "a pass starts the count again" grep -q "failed round 1 of 3" <<<"$(vd)"
# A verifier ends a turn each time it waits on background work, and SubagentStop
# fires each time; it counts once, by what it states.
rows_of() { jq -s --arg a "$1" '[.[] | select(.agent_id == $a)] | length' "$VH"; }
verifier_says $'VERDICT: pass' p1
verifier_says "Waiting for the e2e run to finish." p2
verifier_says "The e2e run is still going; I'll pick up when it reports." p2
eq "a verifier's pauses before its verdict write one provisional fail between them" "1" "$(rows_of p2)"
verifier_says $'Ran the e2e.\nVERDICT: pass' p2
eq "and the pass it then states stands, with no failed round" "pass" "$(vd | head -1)"
verifier_says "These two notifications are only my own wait tasks finishing." p2
eq "a message after its verdict changes nothing and writes no row" "pass|2" "$(vd | head -1)|$(rows_of p2)"
for _ in 1 2 3; do verifier_says "Waiting for the e2e run." p3; done
verifier_says $'VERDICT: fail\nCATEGORY: behaviour\nthe total is wrong' p3
check "one verifier that pauses three times and then fails is one failed round" grep -q "failed round 1 of 3" <<<"$(vd)"
# Two rows, so counting all rows without an agent id as one verifier shows.
legacy=$(jq -cn --arg p "$GR" --arg b "$(git -C "$GR" branch --show-current)" '{at: "2026-11-20T00:00:00Z", verdict: "fail", category: "behaviour", tree: "x", path: $p, branch: $b}')
printf '%s\n' "$legacy" "$legacy" >>"$VH"
check "rows from before agent ids each count as their own round" grep -q "failed round 3 of 3" <<<"$(vd)"
sed -i '$d' "$VH" && sed -i '$d' "$VH"
verifier_says "Waiting for the e2e run." p4
check "a verifier that never states a verdict still counts as a fail" grep -q "failed round 2 of 3" <<<"$(vd)"
jq -n --arg c "$GR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"x",agent_type:"keel-agent",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
check "outside a run too, only a keel-verifier's verdict is recorded" bash -c "! (cd '$GR' && '$K' verdict >/dev/null 2>&1)"
NV="$T/work/acme/never-verified"
git clone -q "$T/remotes/acme/app" "$NV"
check "a tree no verifier has judged fails it" grep -q "no verifier has judged" <<<"$(cd "$NV" && "$K" verdict 2>&1)"
# A verifier can return its report through a SubagentHandback tool call, which
# leaves its last assistant message with no text. Claude Code fires PostToolUse
# on the handback, then SubagentStop before the handback reaches the verifier's
# transcript, so these are the events in that order with the transcript as it
# stands when SubagentStop fires: written, but without the handback.
handback() { # handback <agent type> <report>
  VERIFIERS=$((VERIFIERS + 1))
  jq -nc '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"Bash",input:{command:"npm test"}}]}}' >"$T/handback.jsonl"
  jq -n --arg c "$GR" --arg a "$1" --arg m "$2" --arg id "h$VERIFIERS" '{hook_event_name:"PostToolUse",cwd:$c,agent_id:$id,agent_type:$a,tool_name:"SubagentHandback",tool_input:{message:$m}}' |
    $K hook handback
  jq -n --arg c "$GR" --arg a "$1" --arg t "$T/handback.jsonl" --arg id "h$VERIFIERS" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:$id,agent_type:$a,agent_transcript_path:$t,last_assistant_message:""}' |
    $K hook subagent-stop
}
handback keel-verifier $'Ran the tests.\nVERDICT: pass'
eq "a verifier that hands its report back has its pass recorded" "pass" "$(vd | head -1)"
handback keel-verifier "Looked at it, seems fine."
eq "and a handback with no VERDICT line records fail" "fail" "$(vd | head -1)"
handback keel-agent $'VERDICT: pass'
eq "only a keel-verifier's handback is recorded" "fail" "$(vd | head -1)"
category() { jq -sr --arg p "$GR" '[.[] | select(.path == $p)] | last | .category' "$VH"; }
verifier_says $'VERDICT: fail\nCATEGORY: behaviour\nthe parser drops the last row'
eq "a fail records the category its verifier named in the history, not in the findings" "behaviour|the parser drops the last row" \
  "$(category)|$(cd "$GR" && "$K" verdict --json | jq -r .findings)"
verifier_says $'VERDICT: fail\nCATEGORY: vibes\nit felt off'
eq "a category it does not know records unknown" "unknown" "$(category)"
verifier_says $'VERDICT: fail\nthe parser drops the last row'
eq "and so does a fail that names none" "unknown" "$(category)"
verifier_says $'VERDICT: pass\nCATEGORY: lint'
eq "a pass records no category, and is still a pass" "null pass" "$(category) $(vd | head -1)"
verifier_says $'VERDICT: pass'
verifier_says ""
eq "a verifier that ends with no text and hands nothing back records fail" "fail" "$(vd | head -1)"
verifier_says $'VERDICT: passed with caveats'
eq "a VERDICT line that is not exactly pass or fail records fail" "fail" "$(vd | head -1)"

section "verify-brief"
# A tree one commit ahead of the config's base, with a fast check that counts
# its own runs.
create RB "$ACME" feature/brief
echo brief >"$RB/brief.txt" && git -C "$RB" add brief.txt && git -C "$RB" commit -q -m "add the brief file"
acme_config "checks.fast = \"echo ran >>$T/brief-runs; echo all good; exit 3\""
vb() { (cd "$RB" && "$K" verify-brief); }
out=$(vb)
eq "it prints the base, the commits on top of it and their diff stat" \
  "$(printf 'base: develop\ncommits (origin/develop..HEAD):\n  add the brief file\n  brief.txt')" \
  "$(grep -E '^base:|^commits|add the brief file$|brief\.txt' <<<"$out" | sed -E 's/^  [0-9a-f]{7,} /  /; s/^ +(brief\.txt).*/  \1/')"
eq "and the config's checks.fast, its command, exit and output" "$(printf 'checks.fast: echo ran >>%s; echo all good; exit 3\n  exit 3, ran now\n  all good' "$T/brief-runs")" \
  "$(sed -n '/^checks.fast: /,/^checks.select: /p' <<<"$out" | sed '$d')"
eq "with no run, it says there is no done check" "done check: none" "$(grep '^done check' <<<"$out")"
eq "and logs its call" '["verify-brief",0]' "$(tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .exit]')"
out=$(vb)
eq "a second call on the same code reuses the result and says so, running nothing" "1 1" \
  "$(grep -c 'cached from .* on this code' <<<"$out") $(wc -l <"$T/brief-runs")"
check "with the same output" grep -qx '  all good' <<<"$out"
echo wip >"$RB/wip.txt"
out=$(vb)
check "uncommitted files are listed" grep -qx '  ?? wip.txt' <<<"$out"
eq "and with them nothing is cached, since the code key does not cover them" "0 2" \
  "$(grep -c 'cached from' <<<"$out") $(wc -l <"$T/brief-runs")"
rm "$RB/wip.txt"
echo more >>"$RB/brief.txt" && git -C "$RB" commit -q -am "change the brief file"
out=$(vb)
eq "a new commit is new code, so the check runs again" "0 3" \
  "$(grep -c 'cached from' <<<"$out") $(wc -l <"$T/brief-runs")"
# checks.select echoes what it was given, and checks.gate would log a run.
acme_config "checks.fast = \"echo ran >>$T/brief-runs; echo all good; exit 3\"" \
  "checks.select = \"echo ran >>$T/select-runs; echo picked {base} \$KEEL_BASE \$KEEL_MERGE_BASE\"" \
  "checks.gate = \"echo ran >>$T/gate-runs; npm run gate -- {base}\""
out=$(vb)
mb=$(git -C "$RB" merge-base HEAD origin/develop)
eq "it names the merge base the checks get" "merge base: ${mb:0:12}, of HEAD and origin/develop" "$(grep '^merge base' <<<"$out")"
eq "checks.select runs with {base} filled in and KEEL_BASE and KEEL_MERGE_BASE set" \
  "$(printf 'checks.select: echo ran >>%s; echo picked develop $KEEL_BASE $KEEL_MERGE_BASE\n  exit 0, ran now\n  picked develop develop %s' "$T/select-runs" "$mb")" \
  "$(sed -n '/^checks.select: /,/^checks.gate: /p' <<<"$out" | sed '$d')"
eq "checks.gate is named with {base} filled in, and not run" \
  "$(printf 'checks.gate: echo ran >>%s; npm run gate -- develop\n  not run here, since it starts a stack: the verifier runs it once the change is visible|no run' "$T/gate-runs")" \
  "$(sed -n '/^checks.gate: /,/^checks run/p' <<<"$out" | sed '$d')|$([[ -e "$T/gate-runs" ]] && echo ran || echo no run)"
eq "it ends with which checks ran, their exits and which were cached" \
  "$(printf 'checks run:\n  checks.fast: exit 3, cached\n  checks.select: exit 0, ran now')" "$(sed -n '/^checks run:/,$p' <<<"$out")"
out=$(vb)
eq "a second call on the same code reruns neither checks.fast nor checks.select" "3 1|0|2" \
  "$(wc -l <"$T/brief-runs") $(wc -l <"$T/select-runs")|$(grep -c 'ran now' <<<"$out")|$(grep -c ', cached$' <<<"$out")"
# The same code and command against another base: develop2 starts at develop,
# so only KEEL_BASE differs, then moves to HEAD~1, so only KEEL_MERGE_BASE does.
# checks.select reads them from the environment, so its command never changes.
rebase_brief() { # rebase_brief <base>: the config with branches.base swapped
  acme_config "checks.select = \"echo ran >>$T/rebase-runs; echo picked \$KEEL_BASE \$KEEL_MERGE_BASE\""
  sed -i "s/^branches.base = .*/branches.base = \"$1\"/" "$REPOS/acme.toml"
}
rebase_brief develop
vb >/dev/null
git -C "$T/remotes/acme/app" branch develop2 develop && git -C "$RB" fetch -q origin
rebase_brief develop2
out=$(vb)
eq "the same code against another base reruns checks.select, given the new base" "2|  picked develop2 $mb" \
  "$(wc -l <"$T/rebase-runs")|$(grep '^  picked' <<<"$out")"
# develop2 moves to a commit on HEAD~1 that HEAD lacks, so the merge base is
# HEAD~1 and not develop2's tip, and the runs are counted afresh.
git -C "$RB" push -q origin "$(git -C "$RB" commit-tree -p HEAD~1 -m "only on develop2" 'HEAD~1^{tree}')":refs/heads/develop2
: >"$T/rebase-runs"
out=$(vb)
eq "and the same base with a new merge base reruns it too, given the new merge base" "1|  picked develop2 $(git -C "$RB" rev-parse HEAD~1)" \
  "$(wc -l <"$T/rebase-runs")|$(grep '^  picked' <<<"$out")"
# A branch name may hold shell syntax, and git allows this one: unquoted, the
# filled-in {base} would end the echo and run a second command.
git -C "$T/remotes/acme/app" branch 'x;echo${IFS}injected' develop && git -C "$RB" fetch -q origin
acme_config 'checks.select = "echo picked {base}"'
sed -i 's/^branches.base = .*/branches.base = "x;echo${IFS}injected"/' "$REPOS/acme.toml"
eq "a base with shell syntax in its name reaches checks.select as one literal word" \
  "$(printf '  exit 0, ran now\n  picked x;echo${IFS}injected')" \
  "$(vb | sed -n '/^checks.select: /,/^checks.gate: /p' | sed '1d;$d')"
git -C "$T/remotes/acme/app" branch -q -D develop2 'x;echo${IFS}injected' && git -C "$RB" fetch -q --prune origin
acme_config 'checks.select = "echo started; sleep 30"'
vbt() { (cd "$RB" && KEEL_BRIEF_TIMEOUT=1 "$K" verify-brief); }
out=$(vbt)
eq "a check that runs past its time reports exit 124 and that the verifier runs it itself" \
  "$(printf 'checks.select: echo started; sleep 30\n  exit 124, timed out after 1s, so the verifier runs it itself\n  started\n  checks.select: exit 124, timed out')" \
  "$(sed -n '/^checks.select: /,/^checks.gate: /p' <<<"$out" | sed '$d')"$'\n'"$(grep '^  checks.select' <<<"$out")"
eq "and it is not cached, so the next brief tries it again" "0" "$(vbt | grep -c cached)"
acme_config
eq "with no checks it says so" \
  "$(printf 'checks.fast: none; the repo config sets none\nchecks.select: none; the repo config sets none\nchecks.gate: none; the repo config sets none\nchecks run: none')" \
  "$(vb | grep '^checks')"
echo 'match = [' >"$REPOS/broken.toml"
res=$(vb 2>&1; echo "exit $?")
eq "with a broken config it fails before printing a brief" "exit 1|keel: $REPOS/broken.toml: not valid TOML" "$(tail -1 <<<"$res")|$(head -1 <<<"$res" | cut -d: -f1-3)"
rm "$REPOS/broken.toml"
(cd "$RB" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract 'echo not yet; exit 4')" >/dev/null)
eq "in a contracted run it runs the done check" "$(printf 'done check: echo not yet; exit 4\n  exit 4, ran now\n  not yet')" \
  "$(vb | sed -n '/^done check: /,/^checks/p' | sed '$d')"
(cd "$RB" && "$K" run stop stopped >/dev/null)
refute "it takes no arguments" bash -c "cd '$RB' && '$K' verify-brief extra"
git -C "$RB" switch -q --orphan lone && echo lone >"$RB/lone.txt" && git -C "$RB" add lone.txt && git -C "$RB" commit -q -m lone
res=$(cd "$RB" && "$K" verify-brief 2>&1; echo "exit $?")
eq "a branch sharing no history with the base still gets the whole brief, saying there is no merge base" "exit 0|1|1|1" \
  "$(tail -1 <<<"$res")|$(grep -c 'no history shared with origin/develop' <<<"$res")|$(grep -c '^done check: none' <<<"$res")|$(grep -c '^merge base: none' <<<"$res")"
git -C "$RB" switch -q feature/brief

section "merge"
# keel merge against a gh stub that answers from files under $T/gh, each case
# starting from a PR that is ready and a repository that allows both methods.
MR="$T/work/acme/merge"
git clone -q "$T/remotes/acme/app" "$MR"
mkdir -p "$T/gh"
cat >"$T/stubs/gh" <<'STUB'
#!/usr/bin/env bash
G="$T/gh"
q=""
args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
  -q) q="$2"; shift 2 ;;
  *) args+=("$1"); shift ;;
  esac
done
set -- "${args[@]}"
out() { if [[ -n "$q" ]]; then jq -r "$q" "$1"; else cat "$1"; fi; }
case "$1 $2" in
"pr view")
  # With no number, gh finds the current branch's PR, or fails.
  [[ "$3" == --json && -f "$G/nopr" ]] && { echo "no pull requests found for branch" >&2; exit 1; }
  [[ "$3" == --json ]] && echo "current" >>"$G/views"
  if [[ -f "$G/merged" ]]; then out "$G/after.json"
  elif [[ -n "$q" && -f "$G/moved" ]]; then cat "$G/moved"
  else out "$G/pr.json"; fi ;;
"pr checks") cat "$G/checks.json" ;;
"repo view") cat "$G/repo.json" ;;
"pr list") cat "$G/paired.json" ;;
"pr merge")
  echo "$*" >>"$G/merge-calls"
  [[ -f "$G/refuse" ]] && { echo "GraphQL: Head branch was modified" >&2; exit 1; }
  touch "$G/merged" ;;
"api "*)
  case "$2" in
  */protection)
    # GitHub's error bodies carry a status, and gh exits 1 on them.
    [[ -f "$G/protection.json" ]] || echo '{"message":"Branch not protected","status":"404"}' >"$G/protection.json"
    cat "$G/protection.json"
    ! jq -e 'has("status")' "$G/protection.json" >/dev/null ;;
  */rules/branches/*) cat "$G/rules.json" ;;
  esac ;;
*) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
chmod +x "$T/stubs/gh"
gset() { # gset <file> <jq filter>: changes one of the stub's answers
  jq -c "$2" "$T/gh/$1.json" >"$T/gh/$1.tmp" && mv "$T/gh/$1.tmp" "$T/gh/$1.json"
}
mreset() { # a ready PR #12 from feat/x into develop
  rm -rf "$T/gh" && mkdir -p "$T/gh"
  echo '{"number":12,"title":"t","url":"u","state":"OPEN","isDraft":false,"baseRefName":"develop","headRefName":"feat/x","headRefOid":"aaa","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","reviewDecision":""}' >"$T/gh/pr.json"
  echo '[{"name":"test","bucket":"pass","link":"https://ci/1"}]' >"$T/gh/checks.json"
  echo '{"squashMergeAllowed":true,"mergeCommitAllowed":true,"deleteBranchOnMerge":false}' >"$T/gh/repo.json"
  echo '[]' >"$T/gh/rules.json"
  echo '[]' >"$T/gh/paired.json"
  echo '{"state":"MERGED","mergeCommit":{"oid":"mmm"}}' >"$T/gh/after.json"
}
km() { # km [args] -> keel merge's output, then its exit code on the last line
  local out code
  out=$(cd "$MR" && "$K" merge "${@:-squash}" 2>&1)
  code=$?
  printf '%s\n%s\n' "$out" "$code"
}
asks() { # asks <name> <reason text> [args]: exit 2 with that reason, and no merge
  local name="$1" reason="$2" res
  shift 2
  res=$(km "$@")
  eq "$name" "2 $reason" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .reason 2>/dev/null)"
  check "and merges nothing" test ! -e "$T/gh/merge-calls"
}

mreset
res=$(km squash 12)
eq "a ready PR merges with the method named, exiting 0" "0 merged mmm develop" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r '"\(.result) \(.merge_commit) \(.pr.target)"')"
eq "pinned to the head it checked" "pr merge 12 --squash --match-head-commit aaa" "$(cat "$T/gh/merge-calls")"
mreset
km commit 12 >/dev/null
eq "commit merges with a merge commit" "pr merge 12 --merge --match-head-commit aaa" "$(cat "$T/gh/merge-calls")"
mreset
km squash >/dev/null
eq "with no number it takes the current branch's PR" "current pr merge 12 --squash --match-head-commit aaa" "$(cat "$T/gh/views") $(cat "$T/gh/merge-calls")"
mreset
touch "$T/gh/nopr"
asks "with no number and no PR for the branch, it asks" "no PR for the current branch: name one" squash
for bad in "rebase 12" "12" "squash x" "squash 12 13"; do
  mreset
  # shellcheck disable=SC2086 # each case is its own words
  eq "\`keel merge $bad\` is a usage error, merging nothing" "1" "$(cd "$MR" && "$K" merge $bad >/dev/null 2>&1; echo $?)$(test -e "$T/gh/merge-calls" && echo " merged")"
done

# The repo config's branches.merge names the method a target takes.
acme_config 'branches.merge.develop = "commit"' 'branches.merge.staging = "squash"'
mreset
asks "a squash into a base the config says takes a merge commit asks, naming it" "develop takes a merge commit: keel merge commit" squash 12
mreset
res=$(km commit 12)
eq "the method the config names for the base merges" "0 merged" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .result)"
acme_config 'branches.merge.staging = "commit"'
mreset
res=$(km squash 12)
eq "a base the config names no method for takes either" "0 merged" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .result)"
echo 'match = [' >"$REPOS/broken.toml"
mreset
res=$(cd "$MR" && "$K" merge squash 12 2>/dev/null; echo "exit $?")
eq "with a broken repo config it asks rather than merge with either method" "exit 2|keel cannot tell which method develop takes: \`keel config\` says why|" \
  "$(tail -1 <<<"$res")|$(sed '$d' <<<"$res" | jq -r .reason)|$(cat "$T/gh/merge-calls" 2>/dev/null)"
rm "$REPOS/broken.toml"
acme_config

mreset
gset repo '.squashMergeAllowed = false'
asks "a method the repository's settings disallow asks" "the repository's settings do not allow a squash"
mreset
echo '[{"type":"pull_request","parameters":{"allowed_merge_methods":["merge"]}}]' >"$T/gh/rules.json"
asks "a method a ruleset disallows asks" "a ruleset on develop does not allow a squash"
mreset
echo '[{"type":"required_linear_history"}]' >"$T/gh/rules.json"
asks "a merge commit where a ruleset requires linear history asks" "develop requires linear history, which rules out a merge commit" commit 12
mreset
echo '{"required_linear_history":{"enabled":true}}' >"$T/gh/protection.json"
asks "and so does one where branch protection requires it" "develop requires linear history, which rules out a merge commit" commit 12
mreset
echo '{"message":"Must have admin rights to Repository.","status":"403"}' >"$T/gh/protection.json"
asks "branch protection it cannot read asks, rather than reading it as none" "could not read branch protection for develop"
mreset
echo '[{"number":11,"baseRefName":"staging","state":"OPEN","url":"u11"}]' >"$T/gh/paired.json"
asks "a head branch with a PR into another branch asks" "the head branch feat/x also has a PR into another branch"
eq "handing back the facts it gathered" "develop squash u11" "$(km | sed '$d' | jq -r '"\(.pr.target) \(.method) \(.paired[0].url)"')"

for c in 'pr|.isDraft = true|the PR is a draft' \
  'pr|.state = "CLOSED"|the PR is not open' \
  'checks|[]|no checks reported on the PR' \
  'checks|.[0].bucket = "pending"|a check is still pending' \
  'checks|.[0].bucket = "fail"|a check did not pass' \
  'pr|.mergeStateStatus = "BEHIND"|the branch is behind develop and must catch up first' \
  'pr|.mergeStateStatus = "DIRTY"|the PR has conflicts with develop' \
  'pr|.mergeStateStatus = "BLOCKED"|GitHub blocks the merge: something it requires, such as a review, is missing' \
  'pr|.mergeStateStatus = "UNKNOWN"|the merge state is UNKNOWN' \
  'pr|.mergeable = "CONFLICTING"|the PR has conflicts with develop' \
  'pr|.reviewDecision = "CHANGES_REQUESTED"|a reviewer requested changes'; do
  IFS='|' read -r file filter reason <<<"$c"
  mreset
  gset "$file" "$filter"
  asks "not ready: $reason" "$reason"
done
# A skipped check counts as passed, as GitHub counts a skipped required check,
# such as a job whose if: runs it only for PRs into main.
mreset
echo '[{"name":"test","bucket":"pass","link":"https://ci/1"},{"name":"smoke","bucket":"skipping","link":"https://ci/2"}]' >"$T/gh/checks.json"
res=$(km squash 12)
eq "a skipped check merges" "0 merged" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .result)"
mreset
echo '[{"name":"test","bucket":"fail","link":"https://ci/1"},{"name":"smoke","bucket":"skipping","link":"https://ci/2"}]' >"$T/gh/checks.json"
asks "but a failed check beside it still asks" "a check did not pass"

mreset
echo bbb >"$T/gh/moved"
asks "a head that moved while it was checked asks" "the head moved while it was being checked" squash 12

mreset
touch "$T/gh/refuse"
res=$(km squash 12)
eq "a merge GitHub refuses exits 1 with its reason" "1" "$(tail -1 <<<"$res")"
check "quoting it" grep -q "Head branch was modified" <<<"$res"
mreset
echo '[{"type":"merge_queue"}]' >"$T/gh/rules.json"
echo '{"state":"OPEN","mergeCommit":null}' >"$T/gh/after.json"
res=$(km squash 12)
eq "behind a merge queue it reports the PR queued, exiting 0" "0 queued" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .result)"
mreset
echo '{"state":"OPEN","mergeCommit":null}' >"$T/gh/after.json"
eq "a PR still open after the merge, with no queue, exits 1 rather than report a merge" "1" "$(km squash 12 | tail -1)"

# Each call logs what it settled or handed back, for keel stats to count.
EV="$HOME/.local/state/keel/events.jsonl"
ev() { tail -1 "$EV" | jq -c "$1"; }
mreset
km squash 12 >/dev/null
eq "a merged PR logs its call with exit 0, no reason and how long it took, outside a run" '["merge",["squash","12"],0,null,true,null]' \
  "$(ev '[.cmd, .args, .exit, .reason, (.ms | type == "number" and . >= 0), .playbook]')"
mreset
gset checks '.[0].bucket = "pending"'
km squash 12 >/dev/null
eq "a PR handed back logs exit 2 with the reason keel merge printed" '[2,"a check is still pending"]' "$(ev '[.exit, .reason]')"
mreset
touch "$T/gh/refuse"
km squash 12 >/dev/null
eq "a merge that broke logs exit 1 with its error" '[1,true]' "$(ev '[.exit, (.reason | startswith("gh refused the merge"))]')"
mreset
(cd "$MR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null && "$K" run step 2 doing)
eq "keel run logs each call with its arguments, flags included, and the run's step after it" \
  '[["run start",["start","--playbook","issue","--goal","g","--steps","'"$T"'/steps.md"],0,"issue",1],["run step",["step","2","doing"],0,"issue",2]]' \
  "$(tail -2 "$EV" | jq -sc 'map([.cmd, .args, .exit, .playbook, .step])')"
km squash 12 >/dev/null
eq "inside a run it records the run's playbook and step" '["issue",2]' "$(ev '[.playbook, .step]')"
(cd "$MR" && "$K" run stop stopped >/dev/null)
mreset
gset checks '.[0].bucket = "pending"'
mv "$EV" "$T/events.saved" && mkdir "$EV"
res=$(km squash 12)
eq "a line it cannot write leaves keel merge's exit and output as they were" "2 a check is still pending" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .reason)"
rmdir "$EV" && mv "$T/events.saved" "$EV"
# In a contracted run keel merge needs the merge grant and, with it, a passing
# verdict at the PR's head, which local HEAD must be.
git -C "$MR" switch -q -c feat/m
printf 'goal: g\ndone: false\ngrants: commit\n\nNotes.\n' >"$T/merge-contract.md"
(cd "$MR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/merge-contract.md" >/dev/null)
# With no PR for gh to read, an exit 2 on the grant shows it asked GitHub nothing.
mreset
rm "$T/gh/pr.json"
asks "in a run without the merge grant, keel merge exits 2 before asking GitHub anything" "the run's contract does not grant \`merge\`" squash 12
sed -i 's/^grants: .*/grants: commit, merge/' "$(cd "$MR" && "$K" run dir)/contract.md"
asks "once the contract is edited to grant merge, it exits 2 saying it changed" "the run's contract changed after it started, so none of its grants hold: put it back as approved, or stop the run" squash 12
(cd "$MR" && "$K" run stop stopped >/dev/null)
# CI ignores SIGPIPE, so a reader closing early makes a writer print an error rather than die quietly.
printf 'goal: g\ndone: for i in $(seq 40); do printf %%010000d 0; echo; done; exit 1\ngrants: commit\n\nNotes.\n' >"$T/loud-contract.md"
err=$(cd "$MR" && bash -c 'trap "" PIPE; exec "$@"' _ "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/loud-contract.md" 2>&1 >/dev/null)
eq "a done check with long output starts a run with nothing on stderr, SIGPIPE ignored" "0|" "$?|$err"
(cd "$MR" && "$K" run stop stopped >/dev/null)
printf 'goal: g\ndone: false\ngrants: commit, merge\n\nNotes.\n' >"$T/merge-contract.md"
err=$(cd "$MR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/merge-contract.md" 2>&1 >/dev/null)
eq "a contract granting merge starts a run" "0|" "$?|$err"
mreset
gset pr ".headRefOid = \"$(git -C "$MR" rev-parse HEAD)\""
asks "granted merge, with no verdict at the PR's head it exits 2" "no passing verdict at the PR's head: run /keel-verify, then keel merge squash again" squash 12
jq -n --arg c "$MR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"m1",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
mreset
asks "and with a pass but local HEAD not the PR's head, it exits 2" "local HEAD is not the PR's head, aaa: check it out, then /keel-verify" squash 12
gset pr ".headRefOid = \"$(git -C "$MR" rev-parse HEAD)\""
res=$(km squash 12)
eq "verified at the PR's head, it merges" "0 merged" "$(tail -1 <<<"$res") $(sed '$d' <<<"$res" | jq -r .result)"
(cd "$MR" && "$K" run stop stopped >/dev/null)
rm -f "$T/stubs/gh"

section "queue"
# keel queue against a gh stub that answers from files under $T/gq, logs every
# call to calls and every comment to comments, starting from an open PR #12
# into develop whose head is the clone's HEAD.
QR="$T/work/acme/queue"
git clone -q "$T/remotes/acme/app" "$QR"
git -C "$QR" switch -q -c feat/q origin/develop
cat >"$T/stubs/gh" <<'STUB'
#!/usr/bin/env bash
G="$T/gq"
echo "$*" >>"$G/calls"
case "$1 $2" in
"pr view")
  [[ "$3" == --json && -f "$G/nopr" ]] && { echo "no pull requests found for branch" >&2; exit 1; }
  [[ "$3" == --json ]] && echo "current" >>"$G/views"
  if [[ "$*" == *" -q "* ]]; then
    if [[ -f "$G/moved" ]]; then cat "$G/moved"; else jq -r .headRefOid "$G/pr.json"; fi
  else cat "$G/pr.json"; fi ;;
"pr checks") cat "$G/checks.json" ;;
"pr comment")
  echo "$*" >>"$G/comments"
  [[ -f "$G/refuse" ]] && { echo "GraphQL: Resource not accessible by integration" >&2; exit 1; }
  echo "https://github.test/acme/app/pull/$3#issuecomment-1" ;;
*) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
chmod +x "$T/stubs/gh"
qset() { jq -c "$1" "$T/gq/pr.json" >"$T/gq/pr.tmp" && mv "$T/gq/pr.tmp" "$T/gq/pr.json"; }
qreset() {
  rm -rf "$T/gq" && mkdir -p "$T/gq"
  jq -cn --arg o "$(git -C "$QR" rev-parse HEAD)" \
    '{number: 12, title: "t", url: "u", state: "OPEN", isDraft: false, baseRefName: "develop", headRefName: "feat/q", headRefOid: $o}' >"$T/gq/pr.json"
  echo '[{"name":"Queue: Embarked in merge queue","bucket":"pending","link":"https://ci/q"}]' >"$T/gq/checks.json"
}
kq() { # kq [args] -> keel queue's output, then its exit code on the last line
  local out code
  out=$(cd "$QR" && "$K" queue "$@" 2>&1)
  code=$?
  printf '%s\n%s\n' "$out" "$code"
}
queued() { sed '$d' <<<"$1" | jq -r "$2"; }
qasks() { # qasks <name> <reason> [args]: exit 2 with that reason, and nothing posted
  local name="$1" reason="$2" res
  shift 2
  res=$(kq "$@")
  eq "$name" "2|$reason|" "$(tail -1 <<<"$res")|$(queued "$res" .reason 2>/dev/null)|$(cat "$T/gq/comments" 2>/dev/null)"
}
qverified() { # a keel-verifier's pass on the clone's code as it is now
  jq -n --arg c "$QR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"q\(now)",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
}
QUEUE_POST="gh pr comment 12 --body '@mergifyio queue'"

qreset
res=$(kq 12)
eq "with no merge.queue it exits 2 saying the repository names none, before asking GitHub anything" \
  "2|the repository names no merge queue: set merge.queue in its repo config|" \
  "$(tail -1 <<<"$res")|$(queued "$res" .reason)|$(cat "$T/gq/calls" 2>/dev/null)"
eq "and with none, git-guard lets a comment to the bot through" "" "$(guard_why "$QUEUE_POST" "$QR")"
acme_config "merge.queue = \"gh pr comment {pr} --body '@mergifyio queue'\""
qreset
qasks "with no verdict at the PR's head it exits 2" "no passing verdict at the PR's head: run /keel-verify, then keel queue again" 12
qverified
qreset
res=$(kq 12)
eq "verified at its head, it posts the queue command and exits 0 with the PR, the command and its output" \
  "0|requested|12|gh pr comment 12 --body '@mergifyio queue'|0|https://github.test/acme/app/pull/12#issuecomment-1" \
  "$(tail -1 <<<"$res")|$(queued "$res" '.result, .pr.number, .command, .exit, .output' | paste -sd'|')"
eq "posting it once" "pr comment 12 --body @mergifyio queue" "$(cat "$T/gq/comments")"
eq "with the queue's checks in the facts, not waited on" "pending" "$(queued "$res" '.checks[0].bucket')"
eq "logging its call" '["queue",["12"],0]' "$(tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .args, .exit]')"
qreset
res=$(kq)
eq "with no number it takes the current branch's PR" "0|current|pr comment 12 --body @mergifyio queue" \
  "$(tail -1 <<<"$res")|$(cat "$T/gq/views")|$(cat "$T/gq/comments")"
qreset
touch "$T/gq/nopr"
qasks "with no number and no PR for the branch, it asks" "no PR for the current branch: name one"
for c in '.isDraft = true|the PR is a draft' \
  '.state = "CLOSED"|the PR is not open' \
  '.baseRefName = "main"|the PR goes into main, not the base, develop' \
  '.headRefOid = "bbbbbbbbbbbbbbbb"|local HEAD is not the PR'"'"'s head, bbbbbbbbbbbb: check it out, then /keel-verify'; do
  IFS='|' read -r filter reason <<<"$c"
  qreset
  qset "$filter"
  qasks "not ready: $reason" "$reason" 12
done
qreset
echo bbb >"$T/gq/moved"
qasks "a head that moved while it was checked asks" "the head moved while it was being checked" 12
qreset
touch "$T/gq/refuse"
res=$(kq 12)
eq "a queue command that fails exits 1 with its output, posted once and not retried" \
  "1|failed|the queue command exited 1|true|1|1" \
  "$(tail -1 <<<"$res")|$(queued "$res" '[.result, .reason, (.output | contains("Resource not accessible")), .exit] | map(tostring) | join("|")')|$(wc -l <"$T/gq/comments")"
echo more >"$QR/more.txt" && git -C "$QR" add more.txt && git -C "$QR" commit -q -m "more code"
qreset
qasks "new code at the head needs the verifier again" "no passing verdict at the PR's head: run /keel-verify, then keel queue again" 12
qverified
for bad in "x" "12 13"; do
  qreset
  # shellcheck disable=SC2086 # each case is its own words
  eq "\`keel queue $bad\` is a usage error, asking GitHub nothing" "1|" "$(cd "$QR" && "$K" queue $bad >/dev/null 2>&1; echo "$?")|$(cat "$T/gq/calls" 2>/dev/null)"
done

# git-guard refuses any other way to post to the queue's bot, run or not.
# Each refusal must come from the rule its case names, so a body file read from
# the wrong directory cannot pass as one that names the bot: the reason has to
# hold the fragment given, by default that the call posts to the bot.
qrefused() { # qrefused <name> <command> [reason fragment]: git-guard refuses it for that reason, pointing to keel queue
  local why
  why=$(guard_why "$2" "$QR")
  if [[ "$why" == *'`keel queue`'* && "$why" == *"${3:-posts to @mergifyio}"* ]]; then pass "$1"; else fail "$1" "got: ${why:-let through}"; fi
}
qrefused "outside a run git-guard refuses a raw queue comment, pointing to keel queue" "$QUEUE_POST"
for repo in "-R o/r" "--repo o/r" "--repo=o/r" "-Ro/r"; do
  qrefused "with $repo before the subcommand" "gh $repo pr comment 12 --body '@mergifyio queue'"
done
qrefused "or as an alias that posts it" "gh alias set q 'pr comment 12 --body \"@mergifyio queue\"'" "an alias"
printf 'q: pr comment 12 --body "@mergifyio queue"\n' >"$QR/queue-aliases.yml"
qrefused "or an alias imported from a file naming it" "gh alias import queue-aliases.yml" "an alias"
qrefused "or an alias set from stdin, which git-guard cannot read" "gh alias set q - < queue-aliases.yml" "stdin"
qrefused "or imported from stdin" "gh alias import - < queue-aliases.yml" "stdin"
qrefused "or imported with no file named" "gh alias import < queue-aliases.yml" "stdin"
qrefused "whatever the case of the bot's name" "gh pr comment 12 --body '@Mergifyio queue'"
qrefused "and its shorter handle" "gh pr comment 12 --body '@Mergify queue'"
qrefused "with -b" "gh pr comment 12 -b 'please @mergifyio queue'"
qrefused "with --body=" "gh pr comment 12 '--body=@mergifyio queue'"
qrefused "as a review" "gh pr review 12 --comment --body '@mergifyio queue'"
qrefused "as an issue comment" "gh issue comment 12 --body '@mergifyio queue'"
qrefused "through gh api" "gh api repos/acme/app/issues/12/comments -f 'body=@mergifyio queue'"
printf 'Ready.\n\n@mergifyio queue\n' >"$QR/queue-body.md"
printf 'Looks good.\n' >"$QR/plain-body.md"
qrefused "from a body file, read from the command's directory" "gh pr comment 12 --body-file queue-body.md"
qrefused "and with -F" "gh pr comment 12 -F queue-body.md"
for run_gh in "command gh" "env gh" "env -i GH_REPO=o/r gh" "exec gh" "/usr/bin/gh" "command /usr/local/bin/gh"; do
  qrefused "and when gh runs as \`$run_gh\`" "$run_gh pr comment 12 --body-file queue-body.md"
done
qrefused "and from a gh api field read from a file" "gh api repos/acme/app/issues/12/comments -F body=@queue-body.md"
qrefused "a body from stdin, which it cannot see" "gh pr comment 12 --body-file -" "from stdin"
qrefused "a body file that does not exist yet" "gh pr comment 12 --body-file later.md" "does not exist yet"
qrefused "a body file the same call could rewrite first" "echo '@mergifyio queue' >plain-body.md && gh pr comment 12 --body-file plain-body.md" "of its own"
qrefused "a body holding a substitution" "gh pr comment 12 --body \"\$(cat queue-body.md)\"" "expands only when it runs"
qrefused "or a backtick" "gh pr comment 12 --body \"\`cat queue-body.md\`\"" "expands only when it runs"
qrefused "or a variable" "gh pr comment 12 --body \"\$MSG\"" "expands only when it runs"
qrefused "and that holds with --edit-last" "gh pr comment 12 --edit-last --body \"\$(cat queue-body.md)\"" "expands only when it runs"
qrefused "a wrapper that runs gh and names the bot" "bash -c \"gh pr comment 12 --body '@mergifyio queue'\"" "inside this wrapper"
qrefused "a command it cannot parse that comments" "gh pr comment 12 --body \"it's" "could not parse"
eq "a review bot's after-command, such as endo's after.push, still goes through" "" "$(guard_why "gh pr comment 12 --body '@coderabbitai review'" "$QR")"
eq "and so does a comment from a body file that names no bot" "" "$(guard_why "gh pr comment 12 --body-file plain-body.md" "$QR")"
eq "and one with a literal dollar amount" "" "$(guard_why "gh pr comment 12 --body 'costs \$5'" "$QR")"
eq "and reading the PR" "" "$(guard_why "gh pr view 12" "$QR")"
for m in "@me thanks" "@merge this"; do
  eq "a mention that is only a short prefix of the bot's handle, such as \`$m\`, goes through" "" "$(guard_why "gh pr comment 12 --body '$m'" "$QR")"
done
eq "a review comment with -R before the subcommand still goes through" "" "$(guard_why "gh -R o/r pr comment 12 --body '@coderabbitai review'" "$QR")"
eq "and so does an alias that never names the bot" "" "$(guard_why "gh alias set co 'pr checkout \$1'" "$QR")"
printf 'co: pr checkout $1\n' >"$QR/plain-aliases.yml"
eq "and an import from a file naming no bot" "" "$(guard_why "gh alias import plain-aliases.yml" "$QR")"

# In a contracted run, keel queue needs the queue grant.
printf 'goal: g\ndone: false\ngrants: commit\n\nNotes.\n' >"$T/queue-contract.md"
(cd "$QR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/queue-contract.md" >/dev/null)
qverified
qreset
qasks "in a run without the queue grant, keel queue exits 2" "the run's contract does not grant \`queue\`" 12
check "and git-guard refuses it" grep -qF 'does not grant `queue`' <<<"$(guard_why "keel queue 12" "$QR")"
qrefused "in a run git-guard refuses a raw queue comment" "$QUEUE_POST"
check "and logs the refusal for attention" grep -q "refused .gh pr comment 12 --body @mergifyio queue.*yes$" "$(cd "$QR" && "$K" run dir)/decisions.tsv"
sed -i 's/^grants: .*/grants: commit, queue/' "$(cd "$QR" && "$K" run dir)/contract.md"
qasks "once the contract is edited to grant queue, keel queue exits 2 saying it changed" "the run's contract changed after it started, so none of its grants hold: put it back as approved, or stop the run" 12
check "and git-guard refuses it, saying the same" grep -qF "contract changed after it started" <<<"$(guard_why "keel queue 12" "$QR")"
(cd "$QR" && "$K" run stop stopped >/dev/null)
printf 'goal: g\ndone: false\ngrants: commit, queue\n\nNotes.\n' >"$T/queue-contract.md"
err=$(cd "$QR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/queue-contract.md" 2>&1 >/dev/null)
eq "a contract granting queue starts a run" "0|" "$?|$err"
qverified
qreset
eq "git-guard lets keel queue through in a run granting queue" "" "$(guard_why "keel queue 12" "$QR")"
res=$(kq 12)
eq "and keel queue posts the queue command" "0|requested|pr comment 12 --body @mergifyio queue" \
  "$(tail -1 <<<"$res")|$(queued "$res" .result)|$(cat "$T/gq/comments")"
out=$(jq -n --arg c "gh pr merge 12 --squash" --arg d "$QR" '{tool_input: {command: $c}, cwd: $d, keel_origin: "queue"}' | $K hook git-guard)
check "keel queue's mark lets a command past the queue rule alone, never the run's others" grep -q "never done inside a run" <<<"$out"
(cd "$QR" && "$K" run stop stopped >/dev/null)
acme_config
rm -f "$T/stubs/gh"

section "pr"
# keel pr against a gh stub that answers from files under $T/gp and logs every
# call: pr.json is PR #12 with its comments, and a view at or past the count in
# merge-at sees it merged, so a merge lands mid-wait. GraphQL pages come from
# threads-<cursor>.json and reviews.json.
PRR="$T/work/acme/pr"
git clone -q "$T/remotes/acme/app" "$PRR"
cat >"$T/stubs/gh" <<'STUB'
#!/usr/bin/env bash
G="$T/gp"
echo "$*" >>"$G/calls"
case "$1 $2" in
"pr view")
  [[ "$3" == --json && -f "$G/nopr" ]] && { echo "no pull requests found for branch" >&2; exit 1; }
  echo "$3" >>"$G/views"
  pr=$(cat "$G/pr.json")
  [[ -f "$G/merge-at" && $(wc -l <"$G/views") -ge $(cat "$G/merge-at") ]] && pr=$(jq '.state = "MERGED"' <<<"$pr")
  if [[ "$*" == *" -q "* ]]; then jq -r .number <<<"$pr"; else echo "$pr"; fi ;;
"pr checks")
  # gh exits 8 while a check is pending and 1 when one failed, JSON or not.
  [[ -f "$G/checks.json" ]] || { echo "no checks reported on the 'feat' branch" >&2; exit 1; }
  cat "$G/checks.json"
  if jq -e 'any(.[]; .bucket == "pending")' "$G/checks.json" >/dev/null; then exit 8; fi
  if jq -e 'any(.[]; .bucket == "fail")' "$G/checks.json" >/dev/null; then exit 1; fi ;;
"api graphql")
  if [[ "$*" == *reviewThreads* ]]; then
    c=$(grep -o 'after=[a-z0-9]*' <<<"$*" | cut -d= -f2)
    # A page asked for twice means the cursor was dropped: fail, never loop.
    grep -qxF "${c:-first}" "$G/pages" 2>/dev/null && { echo "gh stub: page ${c:-first} asked for twice" >&2; exit 9; }
    echo "${c:-first}" >>"$G/pages"
    cat "$G/threads-${c:-first}.json"
  else cat "$G/reviews.json"; fi ;;
*) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
chmod +x "$T/stubs/gh"
mpayload() { # mpayload <created at> <payload JSON>: a Mergify status comment holding the payload, as Mergify writes it
  jq -nc --arg c "$1" --arg p "$2" \
    '{author: {login: "mergify"}, createdAt: $c, body: ("<!---\nDO NOT EDIT\n-*- Mergify Payload -*-\n" + $p + "\n-*- Mergify Payload End -*-\n-->\n\n### Left the queue")}'
}
said() { # said <author> <created at> <body>: a plain comment
  jq -nc --arg a "$1" --arg c "$2" --arg b "$3" '{author: {login: $a}, createdAt: $c, body: $b}'
}
preset() { # preset <state> <comment JSON>...: PR #12 in that state with those comments
  rm -rf "$T/gp" && mkdir -p "$T/gp"
  local state="$1"
  shift
  printf '%s\n' "$@" | jq -sc --arg s "$state" '{number: 12, url: "https://github.test/acme/app/pull/12", state: $s, comments: .}' >"$T/gp/pr.json"
}
kp() { # kp [args] -> keel pr's output, then its exit code and the seconds it took on the last line
  local out code t0=$SECONDS
  out=$(cd "$PRR" && "$K" pr "$@" 2>&1)
  code=$?
  printf '%s\n%s %s\n' "$out" "$code" "$((SECONDS - t0))"
}
said_out() { sed '$d' <<<"$1" | jq -r "$2"; }
exit_of() { tail -1 <<<"$1" | cut -d' ' -f1; }
took() { tail -1 <<<"$1" | cut -d' ' -f2; }
quick() { # quick <kp output>: "quick" when it returned well inside the 10s it was given
  if (($(took "$1") < 5)); then echo quick; else echo "took $(took "$1")s"; fi
}
DEQUEUED='{"version": 1, "state": "dequeued", "queue_rule_name": "development", "queued_at": "2026-12-10T16:51:13.056208+00:00", "required_conditions": [], "left_at": "2026-12-10T17:07:20.150762+00:00", "dequeue_reason": {"code": "CHECKS_FAILED", "label": "checks failed", "message": "The merge conditions cannot be satisfied due to failing checks", "checks": ["Edge integration"], "checks_count": 1}}'
QUEUED='{"version": 1, "state": "queued", "queue_rule_name": "development", "queued_at": "2026-12-10T17:21:00.5+00:00", "required_conditions": ["check-success = CI gate"], "left_at": null}'
ASKED=$(said dev 2026-12-10T16:50:47Z '@mergifyio queue')
LEFT=$(mpayload 2026-12-10T16:51:14Z "$DEQUEUED")
AGAIN=$(said dev 2026-12-10T17:20:12Z '@Mergifyio requeue')

preset MERGED "$ASKED"
res=$(kp wait 12 --for 0)
eq "a merged PR exits 0" "0|merged|12" "$(exit_of "$res")|$(said_out "$res" '.result, .pr.number' | paste -sd'|')"
preset CLOSED "$ASKED"
res=$(kp wait 12 --for 10s)
eq "a PR closed unmerged exits 1 at once" "1|closed|quick" "$(exit_of "$res")|$(said_out "$res" .result)|$(quick "$res")"
preset OPEN "$ASKED" "$LEFT"
res=$(kp wait 12 --for 10s)
eq "a dequeue after the last ask to queue exits 1 at once, with Mergify's reason" \
  "1|quick|Mergify took the PR out of the queue: The merge conditions cannot be satisfied due to failing checks" \
  "$(exit_of "$res")|$(quick "$res")|$(said_out "$res" .reason)"
eq "printing Mergify's state, whole dequeue reason and times" \
  "$(jq -c '{state, dequeue_reason, queued_at, left_at}' <<<"$DEQUEUED")" "$(sed '$d' <<<"$res" | jq -c '{state, dequeue_reason, queued_at, left_at}')"
for odd in '"checks failed"|checks failed' '42|it gave no reason'; do
  preset OPEN "$ASKED" "$(mpayload 2026-12-10T16:51:14Z "$(jq -c --argjson r "${odd%%|*}" '.dequeue_reason = $r' <<<"$DEQUEUED")")"
  res=$(kp wait 12 --for 0)
  eq "a dequeue reason given as ${odd%%|*} still reads as a dequeue" \
    "1|Mergify took the PR out of the queue: ${odd#*|}" "$(exit_of "$res")|$(said_out "$res" .reason)"
done
preset OPEN "$ASKED" "$LEFT" "$AGAIN"
res=$(kp wait 12 --for 0)
eq "a dequeue from before a requeue is an earlier attempt's, so it waits" \
  "3|timeout|a queue was asked for and Mergify has not reported on it yet" "$(exit_of "$res")|$(said_out "$res" '.result, .reason' | paste -sd'|')"
preset OPEN "$ASKED" "$LEFT" "$AGAIN" "$(mpayload 2026-12-10T17:20:49Z "$QUEUED")"
res=$(kp wait 12 --for 0)
eq "--for 0 on a queued PR exits 3 at once, with the queue's state and required conditions" \
  '3|quick|the PR is still in the queue|queued|["check-success = CI gate"]' \
  "$(exit_of "$res")|$(quick "$res")|$(said_out "$res" '.reason, .state, (.required_conditions | tojson)' | paste -sd'|')"
acme_config "merge.queue = \"gh pr comment {pr} --body '/queue now'\""
preset OPEN "$ASKED" "$LEFT" "$(said dev 2026-12-10T17:20:12Z '/queue now')"
eq "a requeue in the body merge.queue posts counts as an ask too" "3" "$(exit_of "$(kp wait 12 --for 0)")"
acme_config
preset OPEN "$(mpayload 2026-12-10T17:30:00Z '{"state": "teleported", "left_at": "2026-12-10T17:32:00Z"}')" \
  "$(mpayload 2026-12-10T17:31:00Z '{"state": "dequeued", "left_at": ')" "$(said dev 2026-12-10T17:32:00Z "$(jq -r .body <<<"$LEFT")")"
res=$(kp wait 12 --for 0)
eq "a payload not from mergify, one that does not parse and an unknown state all mean keep waiting" \
  "3|the PR is still in the queue|teleported" "$(exit_of "$res")|$(said_out "$res" '.reason, .state' | paste -sd'|')"
preset OPEN
res=$(kp wait 12 --for 1s --every 1s)
eq "an open PR in no queue waits the full time, then exits 3 saying so" "3|the PR is open but not in a queue|1" \
  "$(exit_of "$res")|$(said_out "$res" .reason)|$(said_out "$res" .waited)"
check "having taken that time" test "$(took "$res")" -ge 1
check "and looked again before giving up" test "$(wc -l <"$T/gp/views")" -ge 2
preset OPEN "$ASKED" "$(mpayload 2026-12-10T16:51:14Z "$QUEUED")"
echo 2 >"$T/gp/merge-at"
res=$(kp wait --for 30s --every 1s)
eq "a merge during the wait exits 0 within one poll, on the current branch's PR" "0|merged|2" \
  "$(exit_of "$res")|$(said_out "$res" .result)|$(wc -l <"$T/gp/views")"
check "polling that PR by its number" grep -q '^pr view 12 --json' "$T/gp/calls"
check "well before the time runs out" test "$(took "$res")" -lt 10
eq "logging its call" '["pr wait",["wait","--for","30s","--every","1s"],0]' "$(tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .args, .exit]')"
preset OPEN
touch "$T/gp/nopr"
res=$(kp wait)
eq "with no number and no PR for the branch, it exits 2 at once with why" "2|no PR for the current branch: name one" "$(exit_of "$res")|$(said_out "$res" .reason)"
res=$(kp wait 12 --for 11m)
eq "a --for longer than the done check's timeout is refused" "1|keel: --for 660s is longer than the done check's 600s timeout" "$(exit_of "$res")|$(sed '$d' <<<"$res")"
acme_config 'merge.queue_kind = "graphite"'
preset OPEN
res=$(kp wait 12 --for 10s)
eq "a queue kind keel has no reader for exits 2 at once, naming it, before asking GitHub anything" \
  "2|quick|keel cannot read a graphite queue yet: merge.queue_kind names one keel has no reader for|" \
  "$(exit_of "$res")|$(quick "$res")|$(said_out "$res" .reason)|$(cat "$T/gp/calls" 2>/dev/null)"
acme_config "merge.queue = \"gh pr comment {pr} --body '@mergifyio queue'\"" 'merge.queue_kind = "mergify"'
preset OPEN "$ASKED" "$LEFT"
eq "and mergify, the one it reads, reads a dequeue as before" "1|dequeued" "$(r=$(kp wait 12 --for 0); echo "$(exit_of "$r")|$(said_out "$r" .result)")"
acme_config

# --until ready: open, not a draft, and its checks passed, those merge.admit
# names, else all of them.
gpchecks() { # gpchecks <name:bucket>...: the PR's checks as gh pr checks --json reports them
  printf '%s\n' "$@" | jq -Rsc 'split("\n") | map(select(. != "") | split(":") | {name: .[0], bucket: .[1], link: "https://ci/x"})' >"$T/gp/checks.json"
}
preset OPEN
gpchecks "Quick gate:pass" "lint:skipping"
res=$(kp wait 12 --for 0 --until ready)
eq "with no merge.admit, every check passed or skipped is ready, exiting 0" "0|ready" "$(exit_of "$res")|$(said_out "$res" .result)"
check "reading the PR's checks" grep -q '^pr checks 12 --json name,bucket,link' "$T/gp/calls"
preset OPEN
gpchecks "Quick gate:pass" "Edge integration:pending"
res=$(kp wait 12 --for 0 --until ready)
eq "one still pending is not ready: exit 3 naming it" '3|timeout|checks not passed yet: Edge integration|["Edge integration"]' \
  "$(exit_of "$res")|$(said_out "$res" '.result, .reason, ([.pending[].name] | tojson)' | paste -sd'|')"
preset OPEN
gpchecks "Quick gate:pass" "Edge integration:fail" "Deploy preview:cancel"
res=$(kp wait 12 --for 10s --until ready)
eq "a failed or cancelled check exits 1 at once, naming each, so it is fixed rather than waited on" \
  "1|quick|failing|a check did not pass: Edge integration, Deploy preview" \
  "$(exit_of "$res")|$(quick "$res")|$(said_out "$res" '.result, .reason' | paste -sd'|')"
preset OPEN
rm -f "$T/gp/checks.json"
res=$(kp wait 12 --for 0 --until ready)
eq "with no checks reported yet it is not ready" "3|no checks reported on the PR yet" "$(exit_of "$res")|$(said_out "$res" .reason)"
preset OPEN
jq -c '.isDraft = true' "$T/gp/pr.json" >"$T/gp/pr.tmp" && mv "$T/gp/pr.tmp" "$T/gp/pr.json"
gpchecks "Quick gate:pass"
res=$(kp wait 12 --for 0 --until ready)
eq "a draft is not ready, whatever its checks" "3|the PR is a draft" "$(exit_of "$res")|$(said_out "$res" .reason)"
preset CLOSED
gpchecks "Quick gate:pass"
eq "a PR closed unmerged exits 1" "1|closed" "$(r=$(kp wait 12 --for 0 --until ready); echo "$(exit_of "$r")|$(said_out "$r" .result)")"
# A hold run whose PR the user merged meanwhile still ends done.
preset MERGED
eq "a merged PR counts as ready, even with no checks reported" "0|merged" "$(r=$(kp wait 12 --for 0 --until ready); echo "$(exit_of "$r")|$(said_out "$r" .result)")"
acme_config 'merge.admit = ["Quick gate", "Code / docs / Linear linkage"]'
preset OPEN
gpchecks "Quick gate:pass" "Code / docs / Linear linkage:pass" "Edge integration:fail" "Migration safety scan:pending"
res=$(kp wait 12 --for 0 --until ready)
eq "with merge.admit, the checks it names passing is ready, whatever the others say" "0|ready|Quick gate,Code / docs / Linear linkage" \
  "$(exit_of "$res")|$(said_out "$res" '.result, ([.checks[].name] | join(","))' | paste -sd'|')"
preset OPEN
gpchecks "Quick gate:pass" "Edge integration:pass"
res=$(kp wait 12 --for 0 --until ready)
eq "a check it names that has not reported is not ready, listed as missing" '3|["Code / docs / Linear linkage"]' \
  "$(exit_of "$res")|$(said_out "$res" '.missing | tojson')"
preset OPEN
gpchecks "Quick gate:fail" "Code / docs / Linear linkage:pass"
eq "and one it names failing exits 1" "1|failing" "$(r=$(kp wait 12 --for 0 --until ready); echo "$(exit_of "$r")|$(said_out "$r" .result)")"
acme_config
preset OPEN
res=$(kp wait 12 --for 0 --until queued)
eq "--until takes only merged or ready" "1" "$(exit_of "$res")"
check "saying how" grep -qF -- "[--until <merged|ready>]" <<<"$res"
rm -f "$T/gp/checks.json"

# Threads over two pages: page one holds a resolved thread and an open one,
# page two an outdated thread and an open file-level one.
# CodeRabbit has an older review with a body and a newer empty one.
thread() { # thread <id> <resolved> <outdated> <path> <line or null> <author> <body> <review commit>
  jq -nc --arg id "$1" --argjson r "$2" --argjson o "$3" --arg p "$4" --argjson l "$5" --arg a "$6" --arg b "$7" --arg c "$8" \
    '{id: $id, isResolved: $r, isOutdated: $o, path: $p, line: $l, comments: {nodes: [{author: {login: $a}, body: $b, url: ("https://github.test/c/" + $id), pullRequestReview: {commit: {oid: $c}}}]}}'
}
page() { # page <next cursor or ""> <thread JSON>...
  local next="$1"
  shift
  printf '%s\n' "$@" | jq -sc --arg n "$next" '{data: {repository: {pullRequest: {reviewThreads: {pageInfo: {hasNextPage: ($n != ""), endCursor: (if $n == "" then null else $n end)}, nodes: .}}}}}'
}
preset OPEN
page c1 "$(thread T1 true false lib/a.sh 3 coderabbitai "fixed" c0)" "$(thread T2 false false lib/cart.sh 12 coderabbitai "This caps at 20 cents." c1)" >"$T/gp/threads-first.json"
page "" "$(thread T3 false true lib/old.sh 5 coderabbitai "moved" c0)" "$(thread T4 false false README.md null dev2 "Say why." c2)" >"$T/gp/threads-c1.json"
jq -nc '{data: {repository: {pullRequest: {reviews: {pageInfo: {hasPreviousPage: false, startCursor: "r0"}, nodes: [
  {author: {login: "coderabbitai"}, body: "Actionable comments posted: 4", state: "COMMENTED", submittedAt: "2026-12-10T09:00:00Z", url: "https://github.test/r/0", commit: {oid: "c0"}},
  {author: {login: "coderabbitai"}, body: "Actionable comments posted: 1", state: "COMMENTED", submittedAt: "2026-12-10T10:00:00Z", url: "https://github.test/r/1", commit: {oid: "c1"}},
  {author: {login: "dev2"}, body: "Needs a test.", state: "CHANGES_REQUESTED", submittedAt: "2026-12-10T10:30:00Z", url: "https://github.test/r/2", commit: {oid: "c2"}},
  {author: {login: "coderabbitai"}, body: "", state: "COMMENTED", submittedAt: "2026-12-10T11:00:00Z", url: "https://github.test/r/3", commit: {oid: "c3"}}]}}}}}' >"$T/gp/reviews.json"
res=$(kp threads 12)
eq "threads prints only the open threads that are not outdated, from every page, with path, line and the review's commit" \
  "0|T2 coderabbitai lib/cart.sh:12 c1 This caps at 20 cents.|T4 dev2 README.md:null c2 Say why." \
  "$(exit_of "$res")|$(said_out "$res" '.threads[] | "\(.id) \(.author) \(.path):\(.line) \(.commit) \(.body)"' | paste -sd'|')"
eq "and each reviewer's latest review with a body, raw, skipping an empty one" \
  "coderabbitai COMMENTED c1 Actionable comments posted: 1|dev2 CHANGES_REQUESTED c2 Needs a test." \
  "$(said_out "$res" '.reviews[] | "\(.author) \(.state) \(.commit) \(.body)"' | paste -sd'|')"
echo '{"data": {"repository": {"pullRequest": null}}}' >"$T/gp/threads-first.json"
rm "$T/gp/pages"
res=$(kp threads)
eq "an answer with no page of threads fails loudly rather than print none" "1" "$(exit_of "$res")"
check "saying so" grep -q "holds no page of them" <<<"$res"

# ANB-176: /keel-babysit's fixed contract starts a run with no PR yet, since
# its done check fails until the PR merges, and the run ends done only once
# GitHub says it merged.
BABYSIT="$ROOT/method/skills/keel-babysit/contract.md"
preset OPEN
touch "$T/gp/nopr"
err=$(cd "$PRR" && "$K" run start --playbook babysit-pr --goal "this branch's PR is merged into the base" --contract "$BABYSIT" 2>&1 >/dev/null)
eq "/keel-babysit's contract starts a run, its done check failing with no PR" "0|" "$?|$err"
eq "granting commit, push, pr, queue and merge, with a 6h budget" "commit, push, pr, queue, merge|6h|true" \
  "$(for k in grants budget lands; do sed -n "s/^$k: //p" "$(cd "$PRR" && "$K" run dir)/contract.md"; done | paste -sd'|')"
# One brief, the first at this HEAD, so a check it ran could not hide behind a
# cached result.
: >"$T/gp/calls"
brief=$(cd "$PRR" && "$K" verify-brief)
eq "verify-brief names its done check without running it, as one that lands a PR" \
  "$(printf 'done check: keel pr wait --for 0\n  not run: the contract says lands: true, so this check reads the PR on GitHub, passing only once the PR merges, or is ready when the check waits for that, and fails until then by design.\n  Its failing is not a finding: judge the change against the issue'"'"'s acceptance.')" \
  "$(sed -n '/^done check: /,/^checks/p' <<<"$brief" | sed '$d')"
eq "never asking GitHub" "" "$(cat "$T/gp/calls")"
# Open and unmerged, so only the PR's state differs from the stop that passes.
rm "$T/gp/nopr"
err=$(cd "$PRR" && "$K" run stop "done" 2>&1)
eq "stopping it as done while the PR is open is refused" "1|active" "$?|$(cd "$PRR" && "$K" status --json . | jq -r '.[0].state')"
preset MERGED "$ASKED"
eq "and once the PR merges, stopping it as done runs the check and archives it" "run done; archived" "$(cd "$PRR" && "$K" run stop "done" 2>&1)"
# /keel-babysit hold's fixed contract grants no queue or merge, and its run
# ends done once the PR is ready.
HOLD="$ROOT/method/skills/keel-babysit/contract-hold.md"
preset OPEN
touch "$T/gp/nopr"
err=$(cd "$PRR" && "$K" run start --playbook babysit-pr --goal "this branch's PR is ready to land into the base" --contract "$HOLD" 2>&1 >/dev/null)
eq "/keel-babysit hold's contract starts a run, its done check failing with no PR" "0|" "$?|$err"
eq "granting commit, push and pr, with a 6h budget, waiting until ready" "commit, push, pr|6h|true|keel pr wait --for 0 --until ready" \
  "$(for k in grants budget lands "done"; do sed -n "s/^$k: //p" "$(cd "$PRR" && "$K" run dir)/contract.md"; done | paste -sd'|')"
rm "$T/gp/nopr"
gpchecks "Quick gate:pending"
err=$(cd "$PRR" && "$K" run stop "done" 2>&1)
eq "stopping it as done while a check is pending is refused" "1|active" "$?|$(cd "$PRR" && "$K" status --json . | jq -r '.[0].state')"
gpchecks "Quick gate:pass"
eq "and once the PR is ready, stopping it as done archives it" "run done; archived" "$(cd "$PRR" && "$K" run stop "done" 2>&1)"
rm -f "$T/stubs/gh"

section "ship"
# keel ship against a clone of acme's remote and a gh stub that lists the PRs
# in $T/ship-prs.json, logs each pr create and keeps the body it reads on stdin,
# and answers pr view from $T/ship-pr-view.json, failing when it is absent.
SR="$T/work/acme/ship"
git clone -q "$T/remotes/acme/app" "$SR"
cat >"$T/stubs/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
"pr list") cat "$T/ship-prs.json" ;;
"pr create") printf '%s\n' "$*" >>"$T/ship-creates"; cat >"$T/ship-pr-body"; echo "https://github.test/acme/app/pull/7" ;;
"pr view") cat "$T/ship-pr-view.json" 2>/dev/null || exit 1 ;;
*) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
chmod +x "$T/stubs/gh"
echo '[]' >"$T/ship-prs.json"
ks_() { (cd "$SR" && "$K" ship "$@"; echo "exit $?"); }
shipped() { sed '$d' <<<"$1" | jq -r "$2"; }
printf 'Add a\n\nWhy a.\n' >"$T/ship-msg"
echo a >"$SR/a.txt" && echo b >"$SR/b.txt"
git -C "$SR" switch -q develop
ship_head=$(git -C "$SR" rev-parse HEAD)
res=$(ks_ commit --files a.txt --message "$T/ship-msg")
eq "on a protected branch it exits 2 and changes nothing" "exit 2|develop is protected: nothing ships from it|$ship_head|" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" rev-parse HEAD)|$(git -C "$SR" diff --cached --name-only)"
git -C "$SR" switch -q -c feature/ship
echo 'match = [' >"$REPOS/broken.toml"
res=$(ks_ commit --files a.txt --message "$T/ship-msg" 2>/dev/null)
eq "with a broken repo config it exits 2, not knowing what is protected, and commits nothing" \
  "exit 2|keel cannot tell which branches are protected here: \`keel config\` says why|$ship_head" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" rev-parse HEAD)"
rm "$REPOS/broken.toml"
# after.push and after.pr log what they ran to $T/after-log, and after.push
# prints a line for the facts; an argument replaces after.push.
ship_after_config() {
  local push="echo push {pr} >>$T/after-log; echo pushed {pr}"
  acme_config "after.push = \"${1:-$push}\"" "after.pr = \"echo pr {pr} >>$T/after-log\""
}
afters() { shipped "$1" '[.after[]? | "\(.on) \(.pr) \(.exit // .skipped // .refused) \(.output // "")"] | join(",")'; }
ship_after_config
res=$(ks_ commit --files a.txt --message "$T/ship-msg")
eq "commit commits exactly the named files with the message" "exit 0|committed|a.txt|Add a|?? b.txt" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(git -C "$SR" show --name-only --format= HEAD)|$(git -C "$SR" log -1 --format=%s)|$(git -C "$SR" status --short)"
echo a2 >"$SR/a.txt" && git -C "$SR" add b.txt
res=$(ks_ commit --files a.txt --message "$T/ship-msg")
eq "a file staged outside --files stops it before anything is committed" "exit 2|files outside --files are already staged: b.txt|Add a|A  b.txt" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" log -1 --format=%s)|$(git -C "$SR" status --short | grep b.txt)"
git -C "$SR" restore --staged b.txt
printf 'Add a2\n\nWhy.\n\nCo-authored-by: Someone <s@example.com>\n' >"$T/ship-coauthor"
res=$(ks_ commit --files a.txt --message "$T/ship-coauthor")
eq "a message with a co-author line exits 2, committing nothing" \
  "exit 2|the message has a co-author line, which the git rules forbid|Add a" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" log -1 --format=%s)"
res=$(ks_ push --files a.txt --message "$T/ship-msg")
eq "push commits, then exits 2 without a passing verdict, naming what it committed and pushing nothing" \
  "exit 2|committed $(git -C "$SR" rev-parse HEAD); no passing verdict for this code: run /keel-verify, then keel ship push again|" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" ls-remote origin feature/ship)"
# A failed verdict for this code, which keel verdict reports over several lines.
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s0",agent_type:"keel-verifier",last_assistant_message:"VERDICT: fail\nthe total is wrong"}' | $K hook subagent-stop
res=$(ks_ push)
eq "after a failed verdict it exits 2 with the reason and the verdict's findings" "exit 2|no passing verdict for this code: run /keel-verify, then keel ship push again|true" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(shipped "$res" '.verdict | contains("the total is wrong")')"
res=$(ks_ push --skip-verify "docs only")
eq "--skip-verify pushes and names the skip" "exit 0|pushed|skipped: docs only|$(git -C "$SR" rev-parse HEAD)" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(shipped "$res" .verify)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)"
eq "a push to a branch with no PR runs no after-command" "|" "$(cat "$T/after-log" 2>/dev/null)|$(afters "$res")"
res=$(ks_ push --skip-verify again)
eq "with nothing new, push exits 2" "exit 2|nothing to push: origin/feature/ship is already at HEAD" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)"
echo c >"$SR/c.txt"
printf 'Add c\n\nWhy c.\n' >"$T/ship-msg-c"
ks_ commit --files c.txt --message "$T/ship-msg-c" >/dev/null
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s1",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
printf 'The body.\n' >"$T/ship-body"
res=$(ks_ pr --title "Ship things" --body "$T/ship-body")
eq "pr, with a pass for this code, pushes and opens the PR into the base" \
  "exit 0|opened|pass|https://github.test/acme/app/pull/7|$(git -C "$SR" rev-parse HEAD)|pr create --base develop --title Ship things --body-file -|The body." \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(shipped "$res" .verify)|$(shipped "$res" .pr)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)|$(cat "$T/ship-creates")|$(cat "$T/ship-pr-body")"
eq "the new PR runs after.pr once, with {pr} filled in, and not after.push" "pr 7|pr 7 0 |echo pr 7 >>$T/after-log" \
  "$(cat "$T/after-log")|$(afters "$res")|$(shipped "$res" '.after[0].command')"
rm "$T/after-log"
echo '[{"number":7,"state":"OPEN","url":"https://github.test/acme/app/pull/7","baseRefName":"develop"}]' >"$T/ship-prs.json"
echo c2 >"$SR/c.txt"
res=$(ks_ pr --files c.txt --message "$T/ship-msg-c" --skip-verify "trial")
eq "with a PR already open it pushes, prints its URL and opens no other" \
  "exit 0|pushed|https://github.test/acme/app/pull/7|1|$(git -C "$SR" rev-parse HEAD)" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(shipped "$res" .pr)|$(wc -l <"$T/ship-creates")|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)"
eq "and counts as a push, running after.push for it" "push 7|push 7 0 pushed 7" "$(cat "$T/after-log")|$(afters "$res")"
rm "$T/after-log"
echo c2b >"$SR/c.txt"
res=$(ks_ push --files c.txt --message "$T/ship-msg-c" --skip-verify "trial")
eq "a push to a branch with an open PR runs after.push for it" "exit 0|pushed|push 7|push 7 0 pushed 7" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(cat "$T/after-log")|$(afters "$res")"
rm "$T/after-log"
ship_after_config 'echo broke; exit 3'
res=$(ks_ pr --skip-verify "trial")
eq "a failing after-command is reported, and the push still succeeds" "exit 0|pushed|push 7 3 broke" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(afters "$res")"
ship_after_config "cd \$SOMEWHERE && git merge x; echo ran >>$T/after-log"
res=$(ks_ pr --skip-verify "trial")
eq "an after-command git-guard refuses is reported and not run" "exit 0|pushed|true||null" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(shipped "$res" '.after[0].refused | test("cannot tell which branch")')|$(cat "$T/after-log" 2>/dev/null)|$(shipped "$res" '.after[0].exit')"
ship_after_config
echo '[{"number":6,"state":"MERGED","url":"https://github.test/acme/app/pull/6","baseRefName":"develop"}]' >"$T/ship-prs.json"
echo c3 >"$SR/c.txt"
ship_head=$(git -C "$SR" rev-parse HEAD)
res=$(ks_ pr --files c.txt --message "$T/ship-msg-c" --skip-verify "trial" --title t --body "$T/ship-body")
eq "pr refuses a branch whose PR is closed or merged before committing or pushing anything" \
  "exit 2|feature/ship already has a closed, merged or differently based PR|$ship_head|$ship_head" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" rev-parse HEAD)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)"
echo '[]' >"$T/ship-prs.json"
res=$(ks_ pr --files c.txt --message "$T/ship-msg-c" --skip-verify "trial" 2>&1)
eq "pr with no PR open and no --title or --body exits 1 before committing or pushing anything" \
  "exit 1|$ship_head|$ship_head" \
  "$(tail -1 <<<"$res")|$(git -C "$SR" rev-parse HEAD)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)"
git -C "$SR" checkout -q -- c.txt
(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$(contract false)" >/dev/null)
eq "in a contracted run --skip-verify exits 2" "a contracted run cannot skip verifying" "$(ks_ push --skip-verify x | sed '$d' | jq -r .reason)"
echo d >"$SR/d.txt"
printf 'Add d\n\nWhy d.\n' >"$T/ship-msg-d"
eq "the run's grants let a commit through" "committed" "$(ks_ commit --files d.txt --message "$T/ship-msg-d" | sed '$d' | jq -r .result)"
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s2",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
check "but git-guard refuses what they leave out, here a push" \
  grep -q '^git-guard refused `git push -u origin HEAD:feature/ship`: .*grant' <<<"$(ks_ push | sed '$d' | jq -r .reason)"
eq "it logs each call by its verb" '["ship push",2]' "$(tail -1 "$HOME/.local/state/keel/events.jsonl" | jq -c '[.cmd, .exit]')"
(cd "$SR" && "$K" run stop stopped >/dev/null)
# A run granting a draft PR: the PR opens as a draft, with no --head, which git-guard refuses in a run.
echo '[]' >"$T/ship-prs.json"
printf 'goal: g\ndone: false\ngrants: commit, push, draft-pr\n\nNotes.\n' >"$T/ship-pr-contract.md"
(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/ship-pr-contract.md" >/dev/null)
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s3",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
res=$(ks_ pr --title "Ship things" --body "$T/ship-body")
eq "in a run granting it, pr opens a draft PR that git-guard lets through" \
  "exit 0|opened|pr create --draft --base develop --title Ship things --body-file -" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(tail -1 "$T/ship-creates")"
eq "and in a run without the pr grant after.pr is reported as skipped, not run" "|pr 7 a contracted run that does not grant \`pr\`, which alone covers an after-command " \
  "$(cat "$T/after-log" 2>/dev/null)|$(afters "$res")"
sed -i 's/^grants: .*/grants: commit, push, pr/' "$(cd "$SR" && "$K" run dir)/contract.md"
echo h >"$SR/h.txt"
ship_head=$(git -C "$SR" rev-parse HEAD)
res=$(ks_ pr --files h.txt --message "$T/ship-msg" --title "Ship things" --body "$T/ship-body")
eq "once the contract is edited to add pr, pr exits 2 saying it changed, committing and pushing nothing" \
  "exit 2|the run's contract changed after it started, so none of its grants hold: put it back as approved, or stop the run|$ship_head|$ship_head|" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" rev-parse HEAD)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)|$(git -C "$SR" diff --cached --name-only)"
rm "$SR/h.txt"
(cd "$SR" && "$K" run stop stopped >/dev/null)
# A run granting pr: the PR opens ready, and the after-commands run as they do outside a run.
printf 'goal: g\ndone: false\ngrants: commit, push, pr\n\nNotes.\n' >"$T/ship-ready-contract.md"
err=$(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/ship-ready-contract.md" 2>&1 >/dev/null)
eq "a contract granting pr starts a run" "0|" "$?|$err"
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s4",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
res=$(ks_ pr --title "Ship things" --body "$T/ship-body")
eq "in a run granting pr, pr opens a PR that is not a draft" \
  "exit 0|opened|pr create --base develop --title Ship things --body-file -" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(tail -1 "$T/ship-creates")"
eq "and runs after.pr, reporting its exit" "pr 7|pr 7 0 " "$(cat "$T/after-log" 2>/dev/null)|$(afters "$res")"
rm -f "$T/after-log"
echo '[{"number":7,"state":"OPEN","url":"https://github.test/acme/app/pull/7","baseRefName":"develop","isDraft":false}]' >"$T/ship-prs.json"
echo ready >"$SR/ready.txt"
ks_ commit --files ready.txt --message "$T/ship-msg" >/dev/null
jq -n --arg c "$SR" '{hook_event_name:"SubagentStop",cwd:$c,agent_id:"s5",agent_type:"keel-verifier",last_assistant_message:"VERDICT: pass"}' | $K hook subagent-stop
res=$(ks_ push)
eq "a later push in the run runs after.push for its open PR" "exit 0|pushed|push 7|push 7 0 pushed 7" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(cat "$T/after-log" 2>/dev/null)|$(afters "$res")"
rm -f "$T/after-log"
echo '[{"number":7,"state":"OPEN","url":"https://github.test/acme/app/pull/7","baseRefName":"develop","isDraft":true}]' >"$T/ship-prs.json"
echo i >"$SR/i.txt"
ship_head=$(git -C "$SR" rev-parse HEAD)
for v in pr push; do
  res=$(ks_ "$v" --files i.txt --message "$T/ship-msg")
  eq "with a draft PR open into the base, $v exits 2 before committing or pushing anything" \
    "exit 2|the open PR is a draft and a run cannot mark it ready|$ship_head|$ship_head" \
    "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" rev-parse HEAD)|$(git -C "$SR" ls-remote origin feature/ship | cut -f1)"
done
rm "$SR/i.txt"
echo '[]' >"$T/ship-prs.json"
(cd "$SR" && "$K" run stop stopped >/dev/null)
printf 'goal: g\ndone: false\ngrants: none\n\nNotes.\n' >"$T/ship-none-contract.md"
(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" --contract "$T/ship-none-contract.md" >/dev/null)
echo e >"$SR/e.txt"
res=$(ks_ commit --files e.txt --message "$T/ship-msg")
eq "a commit git-guard refuses exits 2 and leaves nothing staged" "exit 2|true|" \
  "$(tail -1 <<<"$res")|$(shipped "$res" '.reason | startswith("git-guard refused `git commit")')|$(git -C "$SR" diff --cached --name-only)"
(cd "$SR" && "$K" run stop stopped >/dev/null)
mkdir -p "$SR/sub" && echo f >"$SR/sub/f.txt" && printf 'Add f from sub\n\nWhy f.\n' >"$SR/sub/msg"
res=$(cd "$SR/sub" && "$K" ship commit --files f.txt ../e.txt --message msg; echo "exit $?")
eq "from a subdirectory, paths and the message are read from there" "exit 0|Add f from sub|e.txt sub/f.txt" \
  "$(tail -1 <<<"$res")|$(git -C "$SR" log -1 --format=%s)|$(git -C "$SR" show --name-only --format= HEAD | sort | paste -sd' ')"
git -C "$SR" add b.txt && git -C "$SR" commit -q -m "track b" && git -C "$SR" mv b.txt b2.txt
ship_head=$(git -C "$SR" rev-parse HEAD)
eq "a staged rename's deletion counts as staged outside --files" "exit 2|$ship_head" \
  "$(ks_ commit --files b2.txt --message "$T/ship-msg" | tail -1)|$(git -C "$SR" rev-parse HEAD)"
git -C "$SR" mv b2.txt b.txt
echo stray >"$SR/stray.txt"
ship_head=$(git -C "$SR" rev-parse HEAD)
eq "--files takes paths literally, so a pathspec such as :/ commits nothing" "exit 1|$ship_head" \
  "$(ks_ commit --files ':/' --message "$T/ship-msg" 2>/dev/null | tail -1)|$(git -C "$SR" rev-parse HEAD)"
rm "$SR/stray.txt"
mkdir -p "$SR/dir" && echo g >"$SR/dir/g.txt"
res=$(ks_ commit --files dir --message "$T/ship-msg")
eq "a directory in --files exits 2, staging nothing" "exit 2|--files names a directory, dir: name each file this work touched|" \
  "$(tail -1 <<<"$res")|$(shipped "$res" .reason)|$(git -C "$SR" diff --cached --name-only)"
# ANB-156, the journey: a run lists the issues it works on, from its branch,
# from what keel ship commits and from keel run issue add, each once.
git -C "$SR" switch -q -c feature/anb-140-export
(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null)
issues() { "$K" status --json "$SR" | jq -c '.[0].issues'; }
echo h >"$SR/h.txt" && printf 'ANB-143 Fix the export timeout\n\nWhy.\n' >"$T/ship-msg-h"
res=$(ks_ commit --files h.txt --message "$T/ship-msg-h")
eq "a run on an issue's branch lists it, then the issue a ship commit's headline starts with" 'exit 0|["ANB-140","ANB-143"]' \
  "$(tail -1 <<<"$res")|$(issues)"
(cd "$SR" && "$K" run issue add ANB-144 && "$K" run issue add ANB-144 && "$K" run issue add ANB-144)
eq "keel run issue add lists an issue once however often it runs" '["ANB-140","ANB-143","ANB-144"]' "$(issues)"
echo h2 >"$SR/h2.txt" && printf 'ANB-1430x Tidy the export\n\nWhy.\n' >"$T/ship-msg-h2"
res=$(ks_ commit --files h2.txt --message "$T/ship-msg-h2")
eq "a headline whose id runs on into other characters adds no issue" 'exit 0|["ANB-140","ANB-143","ANB-144"]' "$(tail -1 <<<"$res")|$(issues)"
# A run folder ship cannot write to, so recording the issue fails after the commit has landed.
chmod a-w "$(cd "$SR" && "$K" run dir)"
echo i >"$SR/i.txt" && printf 'ANB-145 Fix the import\n\nWhy.\n' >"$T/ship-msg-i"
res=$(ks_ commit --files i.txt --message "$T/ship-msg-i" 2>&1)
chmod u+w "$(cd "$SR" && "$K" run dir)"
eq "a ship commit whose issue cannot be recorded still exits 0 as committed" 'exit 0|committed|ANB-145 Fix the import|["ANB-140","ANB-143","ANB-144"]' \
  "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(git -C "$SR" log -1 --format=%s)|$(issues)"
(cd "$SR" && "$K" run stop "done" >/dev/null)
res=$(cd "$SR" && "$K" run issue add ANB-144 2>&1; echo "exit $?")
eq "outside a run keel run issue add fails with no active run" "exit 1|keel: no active run in $SR" "$(tail -1 <<<"$res")|$(sed '$d' <<<"$res")"
# ANB-157, the journey: keel ship pr ends the body gh reads with one Fixes line
# for each issue of the run, or starting a commit headline on the branch, that
# the body does not link with one of Linear's magic words, so each moves with the PR.
acme_config
git -C "$SR" switch -q -c feature/anb-140-links origin/develop
(cd "$SR" && "$K" run start --playbook issue --goal g --steps "$T/steps.md" >/dev/null && "$K" run issue add ANB-143)
echo j >"$SR/j.txt" && printf 'Add the export\n\nWhy.\n' >"$T/ship-msg-j"
ks_ commit --files j.txt --message "$T/ship-msg-j" >/dev/null
links() { # links <body, printf %b>: the exit, the body gh read as JSON, the fixes fact, and the agent's file as JSON
  printf '%b' "$1" >"$T/ship-links-body"
  res=$(ks_ pr --skip-verify trial --title t --body "$T/ship-links-body")
  echo "$(tail -1 <<<"$res")|$(jq -Rs . "$T/ship-pr-body")|$(shipped "$res" '.fixes // [] | join(",")')|$(jq -Rs . "$T/ship-links-body")"
}
eq "a run with ANB-140 and ANB-143 whose body links only ANB-140 opens a PR ending in Fixes ANB-143, the agent's file as it was" \
  'exit 0|"Export rows.\n\nFixes ANB-140\n\nFixes ANB-143\n"|ANB-143|"Export rows.\n\nFixes ANB-140"' "$(links 'Export rows.\n\nFixes ANB-140')"
eq "a body that only mentions the issues gets Fixes for both, since a bare id links nothing" \
  'exit 0|"See ANB-140 and ANB-143.\n\nFixes ANB-140, ANB-143\n"|ANB-140,ANB-143|"See ANB-140 and ANB-143.\n"' "$(links 'See ANB-140 and ANB-143.\n')"
eq "a body linking both in a lowercase list passes through unchanged" \
  'exit 0|"closes anb-140 and ANB-143\n"||"closes anb-140 and ANB-143\n"' "$(links 'closes anb-140 and ANB-143\n')"
eq "a deliberate Part of counts as linked, so it gets no Fixes" \
  'exit 0|"Part of ANB-140, ANB-143\n"||"Part of ANB-140, ANB-143\n"' "$(links 'Part of ANB-140, ANB-143\n')"
(cd "$SR" && "$K" run issue add ANB-14)
eq "Fixes ANB-140 does not link ANB-14" \
  'exit 0|"Fixes ANB-140, ANB-143\n\nFixes ANB-14\n"|ANB-14|"Fixes ANB-140, ANB-143\n"' "$(links 'Fixes ANB-140, ANB-143\n')"
# Commits made outside keel ship, as an earlier run of a project build leaves
# them: their headlines count only when an id starts them.
git -C "$SR" commit -q --allow-empty -m "ANB-150 Add the import" && git -C "$SR" commit -q --allow-empty -m "Note ANB-151 in the docs"
git -C "$SR" commit -q --allow-empty -m "ANB-150 Test the import"
eq "an id starting earlier commits' headlines on the branch is added once, one mentioned later in a headline is not" \
  'exit 0|"Fixes ANB-140, ANB-143 and ANB-14\n\nFixes ANB-150\n"|ANB-150|"Fixes ANB-140, ANB-143 and ANB-14\n"' "$(links 'Fixes ANB-140, ANB-143 and ANB-14\n')"
# A push to the branch once its PR is open: gh pr view answers with the PR.
echo '[{"number":7,"state":"OPEN","url":"https://github.test/acme/app/pull/7","baseRefName":"develop"}]' >"$T/ship-prs.json"
unlinked() { # unlinked <file>: pushes a change to it, printing the exit, result and unlinked fact
  echo "$1" >"$SR/$1" && printf 'Add %s\n\nWhy.\n' "$1" >"$T/ship-msg-$1"
  res=$(ks_ push --files "$1" --message "$T/ship-msg-$1" --skip-verify trial)
  echo "$(tail -1 <<<"$res")|$(shipped "$res" .result)|$(shipped "$res" '.unlinked // "none" | tostring')"
}
jq -n '{state: "OPEN", baseRefName: "develop", body: "Fixes ANB-140, ANB-14\n\nPart of ANB-150"}' >"$T/ship-pr-view.json"
eq "a push to a branch whose open PR does not link every issue lists the rest under unlinked" \
  'exit 0|pushed|["ANB-143"]' "$(unlinked k.txt)"
jq '.state = "MERGED"' "$T/ship-pr-view.json" >"$T/ship-pr-view.tmp" && mv "$T/ship-pr-view.tmp" "$T/ship-pr-view.json"
eq "but not when the branch's PR is no longer open" 'exit 0|pushed|none' "$(unlinked l.txt)"
rm "$T/ship-pr-view.json"
eq "and a gh that cannot read the PR adds nothing and leaves the push's exit alone" 'exit 0|pushed|none' "$(unlinked m.txt)"
(cd "$SR" && "$K" run stop "done" >/dev/null)
echo '[]' >"$T/ship-prs.json"
eq "outside a run, pr still adds the ids starting the branch's headlines, but not the branch's own" \
  'exit 0|"The body.\n\nFixes ANB-150\n"|ANB-150|"The body.\n"' "$(links 'The body.\n')"
acme_config
rm -f "$T/stubs/gh"

section "review"
# Someone else's PR #7 in acme's origin, at refs/pull/7/head as GitHub keeps
# it, and a gh stub that answers from $T/gh/pr.json and logs every call.
RO="$T/remotes/acme/app"
pr_head() { # pr_head <message>: a new commit at refs/pull/7/head
  local sha
  sha=$(git -C "$RO" commit-tree "$(git -C "$RO" rev-parse 'develop^{tree}')" -p develop -m "$1")
  git -C "$RO" update-ref refs/pull/7/head "$sha"
  echo "$sha"
}
H1=$(pr_head "first push")
rm -rf "$T/gh" && mkdir -p "$T/gh"
jq -n --arg h "$H1" '{number: 7, url: "https://github.example/acme/app/pull/7", state: "OPEN", headRefOid: $h,
  isCrossRepository: false, headRepositoryOwner: {login: "acme"}, headRepository: {name: "app"}}' >"$T/gh/pr.json"
cat >"$T/stubs/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$T/gh/calls"
case "$1 $2" in
"pr view") cat "$T/gh/pr.json" ;;
"api --method") cat >"$T/gh/payload.json"; echo '{"id": 99, "html_url": "https://github.example/acme/app/pull/7#pullrequestreview-99"}' ;;
*) echo "gh stub: unexpected $*" >&2; exit 9 ;;
esac
STUB
chmod +x "$T/stubs/gh"
checkout_was=$(git -C "$ACME" status --porcelain=v2 --branch)
RV=$(cd "$ACME" && "$K" review tree 7 2>/dev/null)
eq "review tree leases a tree on the PR's head" "$H1" "$(git -C "$RV" rev-parse HEAD 2>/dev/null)"
eq "held as keel:review-7, on no branch" "keel:review-7|HEAD" "$(holder "$ACME" "$RV")|$(git -C "$RV" rev-parse --abbrev-ref HEAD)"
eq "and leaves the checkout it ran from as it was" "$checkout_was" "$(git -C "$ACME" status --porcelain=v2 --branch)"
H2=$(pr_head "second push")
jq --arg h "$H2" '.headRefOid = $h' "$T/gh/pr.json" >"$T/gh/pr2.json" && mv "$T/gh/pr2.json" "$T/gh/pr.json"
(cd "$RV" && "$K" run start --playbook review --goal "Review PR 7." --steps "$T/steps.md" >/dev/null)
eq "again, it moves the same tree to the PR's new head" "$RV $H2" "$(cd "$ACME" && "$K" review tree 7 2>/dev/null) $(git -C "$RV" rev-parse HEAD)"
eq "and reprovisions it without ending the review's run in it, as keel provision would" "review active" \
  "$("$K" status --json "$RV" | jq -r '.[0] | "\(.playbook) \(.state)"')"
(cd "$RV" && "$K" run stop stopped >/dev/null)
leased=$( (cd "$ACME" && treehouse status --json) | jq '[.[] | select(.status == "leased")] | length')
jq '.isCrossRepository = true' "$T/gh/pr.json" >"$T/gh/fork.json" && cp "$T/gh/pr.json" "$T/gh/same.json" && cp "$T/gh/fork.json" "$T/gh/pr.json"
res=$(cd "$ACME" && "$K" review tree 7 2>&1 >/dev/null; echo "exit $?")
eq "a fork PR exits 2, leasing nothing" "exit 2 $leased" "$(tail -1 <<<"$res") $( (cd "$ACME" && treehouse status --json) | jq '[.[] | select(.status == "leased")] | length')"
check "and says to review it from the diff" grep -q "from a fork, acme/app.*gh pr diff 7" <<<"$res"
cp "$T/gh/same.json" "$T/gh/pr.json"
(cd "$ACME" && "$K" sweep --apply >/dev/null 2>&1)
eq "sweep returns an idle review tree, its head being on the remote" "available" "$(lease_status "$ACME" "$RV")"

printf 'The cap is off by a factor of 100.\n' >"$T/review.md"
echo '[{"path": "lib/cart.sh", "line": 3, "body": "This caps at 20 cents."}]' >"$T/comments.json"
kr() { # kr [args] -> keel review post's output, then its exit code on the last line
  (cd "$ACME" && "$K" review post 7 "$@"; echo "exit $?")
}
: >"$T/gh/calls"
res=$(kr --event APPROVE --body "$T/review.md" --head "$H2")
eq "APPROVE exits 2 and asks gh nothing" "exit 2|refused|" "$(tail -1 <<<"$res")|$(sed '$d' <<<"$res" | jq -r .result)|$(cat "$T/gh/calls")"
check "saying approving is the user's" grep -q "approving is the user's" <<<"$res"
res=$(kr --event COMMENT --body "$T/review.md" --head "$H1")
eq "a head that moved since the draft exits 2 with the new head, posting nothing" "exit 2|$H2|" \
  "$(tail -1 <<<"$res")|$(sed '$d' <<<"$res" | jq -r .head)|$(grep '^api' "$T/gh/calls")"
res=$(kr --event REQUEST_CHANGES --body "$T/review.md" --comments "$T/comments.json" --head "$H2")
eq "otherwise it posts one review and prints its URL" "exit 0|posted|https://github.example/acme/app/pull/7#pullrequestreview-99" \
  "$(tail -1 <<<"$res")|$(sed '$d' <<<"$res" | jq -r '.result + "|" + .url')"
eq "at the head it was given, with the body and inline comments it was given" \
  "$H2|REQUEST_CHANGES|The cap is off by a factor of 100.|lib/cart.sh:3:RIGHT:This caps at 20 cents." \
  "$(jq -r '[.commit_id, .event, (.body | rtrimstr("\n")), (.comments[] | "\(.path):\(.line):\(.side):\(.body)")] | join("|")' "$T/gh/payload.json")"
check "through the reviews API of PR 7" grep -qx "api --method POST repos/{owner}/{repo}/pulls/7/reviews --input -" "$T/gh/calls"
jq '.state = "MERGED"' "$T/gh/pr.json" >"$T/gh/pr2.json" && mv "$T/gh/pr2.json" "$T/gh/pr.json"
eq "a merged PR exits 2" "exit 2|the PR is merged" "$(kr --event COMMENT --body "$T/review.md" --head "$H2" | { r=$(cat); echo "$(tail -1 <<<"$r")|$(sed '$d' <<<"$r" | jq -r .reason)"; })"
rm -f "$T/stubs/gh"

section "stats"
# A fixture whose numbers were counted by hand: a run start the user denied,
# then one bug-fix run that enters
# step 1, audits in step 5 with a keel-agent and a verifier, waits ten minutes
# on the user, goes back to step 1, and verifies again with a second model.
SD="$T/stats-state"
cp -R "$ROOT/tests/fixtures/stats/state" "$SD"
mkdir -p "$HOME/.keel/claude"
cp -R "$ROOT/tests/fixtures/stats/projects" "$HOME/.keel/claude/projects"
ks() { XDG_STATE_HOME="$SD" "$K" stats "$@"; } # keel stats on the fixture's state, as $SD/keel
mkdir -p "$SD/keel" && mv "$SD"/runs "$SD"/events.jsonl "$SD"/verdicts.jsonl "$SD/keel/"
out=$(ks --json)
skill() { jq -cS --arg n "$1" ".skills[] | select(.name == \$n) | $2" <<<"$out"; }
eq "a verifier's spawns are /keel-verify's runs, with their time, tokens, models and rounds per run" \
  '[116,{"claude-haiku-5-5":3000,"claude-opus-5-5":2000},2,5000,{"2":1}]' \
  "$(skill keel-verify '[.agent_s, .models, .runs, .tokens.subagents, .verify_rounds]')"
eq "a skill's step gets its time, the user's wait and its subagents' tokens" \
  '[150,1,{"session":440,"subagents":1000},{"keel-agent":1},600]' \
  "$(skill keel-audit-code '[.agent_s, .runs, .tokens, .subagents, .wait_s]')"
# Each session message is 3 input, 7 cache write, 90 cache read and 10 output;
# the keel-agent's one message is 100, 200, 300 and 400.
eq "a skill's tokens split by kind across its session and subagents, with a turn per message in each" \
  '[{"cache_read":660,"cache_write":228,"input":112,"output":440},{"session":4,"subagents":1}]' \
  "$(skill keel-audit-code '[.tokens_by_kind, .turns]')"
eq "a verifier's tokens by kind and turns are /keel-verify's, in subagents" \
  '[{"cache_read":0,"cache_write":0,"input":0,"output":5000},{"session":0,"subagents":2}]' \
  "$(skill keel-verify '[.tokens_by_kind, .turns]')"
# The run starts on step 1, so the call between the start and `step 1 doing` is step 1's too.
eq "a step naming no skill counts as the playbook's step, with going back to it a rerun" '[150,5,1,2]' \
  "$(skill "bug-fix step 1" '[.agent_s, .calls, .reruns, .runs]')"
# m2's two lines both fall in step 1, so a lost dedup shows as 660, not 550.
eq "a message split over two lines counts its tokens once" "550" "$(skill "bug-fix step 1" '.tokens.session')"
eq "a run's step carries its own tokens and turns, its subagents' included" \
  '[{"session":440,"subagents":1000},{"cache_read":660,"cache_write":228,"input":112,"output":440},{"session":4,"subagents":1}]' \
  "$(jq -cS '.playbooks[0].steps[4] | [.tokens, .tokens_by_kind, .turns]' <<<"$out")"
eq "a run's steps carry their attempts, attempt time and skip codes" '[2,145,1,{"already-done":1}]' \
  "$(jq -c '.playbooks[0].steps | [.[0].attempts, .[0].attempt_s, .[0].rerun_runs, .[1].skip_codes]' <<<"$out")"
eq "scripts are counted from events.jsonl, with what they handed back" '[2,{"0":1,"2":1},[["a check is still pending",1]]]' \
  "$(jq -c '.scripts[0] | [.calls, .exits, .handed_back]' <<<"$out")"
# verdicts.jsonl holds a behaviour fail in the run, recorded the day after the
# run started, one recorded before fails had a category, and a lint fail outside
# any run that day.
eq "and the verifier's first-pass rate from the decision logs, with fails by category from the history" \
  '{"fail_categories":{"behaviour":1,"lint":1},"first_pass":0,"rounds_to_pass":{"2":1},"verified_runs":1}' "$(jq -cS .verifier <<<"$out")"
# A second run whose one verifier paused, leaving a provisional fail, then passed.
paused="$SD/keel/runs/archive/-work-app/2026-11-10T12:00:00Z"
mkdir -p "$paused"
echo '{"playbook":"bug-fix","tree":"/work/app","state":"done","started_at":"2026-11-10T12:00:00Z","steps":[{"title":"t","state":"done"}]}' >"$paused/status.json"
printf '%s\n' $'2026-11-10T12:01:00Z\t1\tverifier: fail\tstopped without a VERDICT line\tHEAD^{tree} ccc agent v9\tprovisional fail\t' \
  $'2026-11-10T12:02:00Z\t1\tverifier: pass\ta fresh keel-verifier ran the checks\tHEAD^{tree} ccc agent v9\tpass\t' >"$paused/decisions.tsv"
cp "$SD/keel/verdicts.jsonl" "$T/verdicts.before"
printf '%s\n' '{"at":"2026-11-10T12:01:00Z","verdict":"fail","category":"unknown","tree":"ccc","path":"/work/app","agent_id":"v9","provisional":true,"run_started_at":"2026-11-10T12:00:00Z","playbook":"bug-fix","step":1}' \
  '{"at":"2026-11-10T12:02:00Z","verdict":"pass","category":null,"tree":"ccc","path":"/work/app","agent_id":"v9","provisional":false,"run_started_at":"2026-11-10T12:00:00Z","playbook":"bug-fix","step":1}' >>"$SD/keel/verdicts.jsonl"
eq "a verifier's provisional fail and its later pass count as one round, passed first time, with no fail category" \
  '{"fail_categories":{"behaviour":1,"lint":1},"first_pass":1,"rounds_to_pass":{"1":1,"2":1},"verified_runs":2}' "$(ks --json | jq -cS .verifier)"
rm -rf "$paused" && mv "$T/verdicts.before" "$SD/keel/verdicts.jsonl"
eq "a fail in a run is dated by the run's start, as the run is" '{"lint":1}' "$(ks --json --since 2026-11-11 | jq -cS .verifier.fail_categories)"
eq "a line it cannot parse is counted, and the rest of the file still counts" '{"lines":31,"share":0.0323,"unread":1}' "$(jq -cS .unread <<<"$out")"
eq "a run start the user denied counts no run; only the one keel says started does" "1" "$(skill router '.runs')"
check "no message text reaches the output" bash -c "! grep -q 'fix the cart' <<<'$out'"
again=$(ks --json)
eq "a second run reads nothing it has cached" '{"cached":1,"read":0}' "$(jq -cS .transcripts <<<"$again")"
eq "with the same numbers" "$(jq -cS 'del(.transcripts)' <<<"$out")" "$(jq -cS 'del(.transcripts)' <<<"$again")"
touch "$HOME/.keel/claude/projects/-work-app/s1/subagents/agent-v2.jsonl"
eq "a changed subagent file makes its session read again" "1" "$(ks --json | jq .transcripts.read)"
eq "--since leaves out runs and steps from before that day" '[[],[],["2026-11-11"]]' \
  "$(ks --json --since 2026-11-11 | jq -c '[.skills, .playbooks, [.days[].day]]')"
eq "--repo keeps only trees with that name in their path" '[0,4]' \
  "$(jq -cn --argjson a "$(ks --json --repo other)" --argjson b "$(ks --json --repo app)" '[($a.skills | length), ($b.skills | length)]')"
check "without --json it prints a table of skills" grep -qE '^keel-verify +2 ' <<<"$(ks)"
# keel-verify's two runs make turns per run differ from its turns.
check "with each skill's cache-read share and turns per run" bash -c \
  'grep -qE "^keel-audit-code .* 46% +5\.0 " <<<"$1" && grep -qE "^keel-verify +2 .* 0% +1\.0 " <<<"$1"' _ "$(ks)"
# The same session again in another repository, its run started the day
# before, with three lines whose fields cannot be read.
late="$HOME/.keel/claude/projects/-work-late"
mkdir -p "$late"
{
  head -5 "$HOME/.keel/claude/projects/-work-app/s1.jsonl" | sed 's/2026-11-10T10:00:/2026-11-09T23:59:/'
  echo '{"type":"user","timestamp":"not a time","message":{"content":"x"}}'
  echo '{"type":"user","timestamp":"2026-11-10T10:00:12","message":{"content":"x"}}'
  echo '{"type":"assistant","timestamp":"2026-11-10T10:00:13Z","message":{"id":"bad","usage":{"output_tokens":"lots"},"content":[]}}'
  tail -n +6 "$HOME/.keel/claude/projects/-work-app/s1.jsonl"
} | sed 's#/work/app#/work/late#g' >"$late/s2.jsonl"
eq "--since leaves out a run started the day before, with everything it did on later days" "[]" \
  "$(ks --json --since 2026-11-10 --repo late | jq -c .skills)"
eq "a line whose timestamp or token counts cannot be read is counted unread, not fatal" "5" "$(ks --json | jq .unread.unread)"
# Values of the wrong type anywhere it reads, as a damaged or hand-edited file would hold.
{
  python3 -I -c 'print("[" * 200000 + "]" * 200000)'
  printf '%s\n' '{"type":"user","timestamp":12345}' '[1,2]' '{"type":"assistant","timestamp":"2026-11-10T10:00:14Z","message":{"id":"neg","model":["m"],"usage":{"output_tokens":-5},"content":[]}}'
  python3 -I -c 'import json; print(json.dumps({"type": "assistant", "timestamp": "2026-11-10T10:00:15Z", "message": {"id": "big", "content": [{"type": "tool_use", "name": "Bash", "input": {"command": "keel run step " + "9" * 5000 + " doing"}}]}}))'
  python3 -I -c 'import json; print(json.dumps({"type": "assistant", "timestamp": "2026-11-10T10:00:16Z", "message": {"id": "huge", "usage": {"output_tokens": 10 ** 4000}, "content": [{"type": "tool_use", "name": "Bash", "input": {"command": ["keel run step 4 doing"]}}]}}))'
} >>"$late/s2.jsonl"
mkdir -p "$late/s2/subagents"
cp "$HOME/.keel/claude/projects/-work-app/s1/subagents/agent-a1.jsonl" "$late/s2/subagents/agent-x.jsonl"
printf '\xff\xfe not json' >"$late/s2/subagents/agent-x.meta.json"
bad="$SD/keel/runs/archive/-work-late/2026-11-09T23:59:05Z"
mkdir -p "$bad"
echo '{"playbook":null,"playbook_hash":["h"],"tree":"/work/late","state":["x"],"started_at":"2026-11-09T23:59:05Z","ended_at":"garbage","steps":[{"title":["t"],"state":"done","skip_code":7,"attempts":[{"started_at":"x","ended_at":"2026-11-10T00:00:00"}]}]}' >"$bad/status.json"
printf 'x\ty\tverifier: \nnot a time\t1\tverifier: pass\n' >"$bad/decisions.tsv"
echo '{"at":"2026-11-10T12:00:00Z","cmd":"merge","exit":2,"reason":["a"],"ms":"fast","tree":"/work/app"}' >>"$SD/keel/events.jsonl"
python3 -I -c 'import json; print(json.dumps({"at": "2026-11-10T12:01:00Z", "cmd": "merge", "exit": 2.0, "reason": "float exit", "ms": 10 ** 400, "tree": "/work/app"}))' >>"$SD/keel/events.jsonl"
check "it reads past values of the wrong type anywhere, without failing" bash -c "XDG_STATE_HOME='$SD' '$K' stats --json >'$T/stats-bad.json'"
eq "counting the transcript lines it could not read" "10" "$(jq .unread.unread "$T/stats-bad.json")"
eq "an exit code that is not a whole number is neither settled nor handed back" '[{"0":1,"2":2,"unknown":1},[["a check is still pending",1]]]' \
  "$(jq -c '.scripts[0] | [.exits, .handed_back]' "$T/stats-bad.json")"
eq "and passing no wrong-typed value through as text" "[]" \
  "$(jq -c '[.. | strings | select(test("^\\[|^None$|^null$"))]' "$T/stats-bad.json")"
for c in "$SD"/keel/stats-cache/*.json; do jq -c '.session.buckets[0].day = 5 | .session.cwd = ["x"]' "$c" >"$c.x" && mv "$c.x" "$c"; done
eq "a damaged cache entry is read again from its transcript, not trusted" '[0,2]' "$(ks --json --repo app | jq -c '[.transcripts.cached, .transcripts.read]')"
check "leaving no half-written cache file" bash -c "! ls '$SD'/keel/stats-cache/*.tmp 2>/dev/null"
refute "a bad --since is refused" ks --since yesterday

# Skills invoked directly, in a session of their own whose times are set so
# each number can be worked out by hand: you type /keel-pickup, the agent loads it
# and starts an issue run; in step 5 the agent loads /keel-mockup, which that step
# runs; in step 8 it calls a skill keel does not install; in step 9 you type
# /keel-ship and then /login; after the run it calls /keel-spec, and you reply.
inv="$HOME/.keel/claude/projects/-work-inv"
mkdir -p "$inv" "$SD/keel/runs/archive/-work-inv/2026-11-12T12:00:20Z"
echo "{\"playbook\":\"issue\",\"tree\":\"/work/inv\",\"state\":\"done\",\"started_at\":\"2026-11-12T12:00:20Z\",\"steps\":[$(printf '{"title":"t","state":"done"},%.0s' $(seq 8)){\"title\":\"t\",\"state\":\"done\"}]}" \
  >"$SD/keel/runs/archive/-work-inv/2026-11-12T12:00:20Z/status.json"
python3 -I - "$inv/s3.jsonl" <<'EOF'
import json, sys
lines = []
def at(sec):
    return f"2026-11-12T12:{sec // 60:02d}:{sec % 60:02d}Z"
def typed(sec, name):
    lines.append({"type": "user", "timestamp": at(sec), "cwd": "/work/inv", "message": {"content": f"<command-message>{name}</command-message>\n<command-name>/{name}</command-name>"}})
def call(sec, mid, tool, inp):
    lines.append({"type": "assistant", "timestamp": at(sec), "cwd": "/work/inv", "message": {"id": mid, "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "tool_use", "id": mid, "name": tool, "input": inp}]}})
    lines.append({"type": "user", "timestamp": at(sec + 1), "cwd": "/work/inv", "message": {"content": [{"type": "tool_result", "tool_use_id": mid, "content": ""}]}})
typed(0, "keel-pickup")
lines.append({"type": "user", "isMeta": True, "timestamp": at(1), "cwd": "/work/inv", "message": {"content": [{"type": "text", "text": "Base directory for this skill"}]}})
call(5, "m1", "Skill", {"skill": "keel-pickup"})
call(20, "m2", "Bash", {"command": "keel run start --playbook issue --goal g --steps f"})
# Step 5 is entered by a --next whose command then fails in another keel call.
lines.append({"type": "assistant", "timestamp": at(30), "cwd": "/work/inv", "message": {"id": "m3", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "tool_use", "id": "m3", "name": "Bash", "input": {"command": "keel run step 4 done --next && keel verdict"}}]}})
lines.append({"type": "user", "timestamp": at(31), "cwd": "/work/inv", "message": {"content": [{"type": "tool_result", "tool_use_id": "m3", "is_error": True, "content": "Exit code 1\nkeel: no verifier has judged /work/inv: run /keel-verify"}]}})
# A --next keel refused for its bad code enters no step.
lines.append({"type": "assistant", "timestamp": at(35), "cwd": "/work/inv", "message": {"id": "m3b", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "tool_use", "id": "m3b", "name": "Bash", "input": {"command": "keel run step 5 skip bogus --next"}}]}})
lines.append({"type": "user", "timestamp": at(36), "cwd": "/work/inv", "message": {"content": [{"type": "tool_result", "tool_use_id": "m3b", "is_error": True, "content": "Exit code 1\nkeel: a skipped step needs one of these codes"}]}})
call(40, "m4", "Skill", {"skill": "keel-mockup"})
# Step 8 is entered by skipping step 7 with --next, its note quoting a ";",
# and step 9 by finishing step 8 with --next, in a command whose second,
# refused --next enters nothing.
call(50, "m5", "Bash", {"command": "keel run step 7 skip blocked 'no browser; none here' --next"})
call(60, "m6", "Skill", {"skill": "simplify"})
lines.append({"type": "assistant", "timestamp": at(90), "cwd": "/work/inv", "message": {"id": "m7", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "tool_use", "id": "m7", "name": "Bash", "input": {"command": "keel run step 8 done --next && keel run step 9 done --next"}}]}})
lines.append({"type": "user", "timestamp": at(91), "cwd": "/work/inv", "message": {"content": [{"type": "tool_result", "tool_use_id": "m7", "is_error": True, "content": "Exit code 1\nkeel: step 9 is the last, so there is no step for --next to start"}]}})
# A --next on the last step, which keel refuses, enters no step.
lines.append({"type": "assistant", "timestamp": at(100), "cwd": "/work/inv", "message": {"id": "m7b", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "tool_use", "id": "m7b", "name": "Bash", "input": {"command": "keel run step 9 done --next"}}]}})
lines.append({"type": "user", "timestamp": at(101), "cwd": "/work/inv", "message": {"content": [{"type": "tool_result", "tool_use_id": "m7b", "is_error": True, "content": "Exit code 1\nkeel: step 9 is the last, so there is no step for --next to start"}]}})
typed(120, "keel-ship")
lines.append({"type": "assistant", "timestamp": at(125), "cwd": "/work/inv", "message": {"id": "m8", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "text", "text": "shipping"}]}})
typed(130, "login")
call(140, "m9", "Bash", {"command": "keel run stop done"})
call(150, "m10", "Skill", {"skill": "keel-spec"})
lines.append({"type": "user", "timestamp": at(160), "cwd": "/work/inv", "message": {"content": "thanks"}})
lines.append({"type": "assistant", "timestamp": at(170), "cwd": "/work/inv", "message": {"id": "m11", "model": "claude-opus-5-5", "usage": {"output_tokens": 10}, "content": [{"type": "text", "text": "you're welcome"}]}})
with open(sys.argv[1], "w") as f:
    f.writelines(json.dumps(l) + "\n" for l in lines)
EOF
out=$(ks --json --repo inv)
skill() { jq -cS --arg n "$1" ".skills[] | select(.name == \$n) | $2" <<<"$out"; }
# The run starts, then step 4 closes with --next at 30s: the 10s and one turn between are step 1's.
eq "a run's start opens step 1, so its opening work is step 1's and the router counts the run alone" \
  '[["issue step 1",1,10,{"session":1,"subagents":0}],["router",1,0,{"session":0,"subagents":0}]]' \
  "$(jq -c '[.skills[] | select(.name == "router" or .name == "issue step 1") | [.name, .runs, .agent_s, .turns]]' <<<"$out")"
eq "a skill you type is one run, even when the agent then loads it, holding the work until its run starts" \
  '[21,["typed"],{"agent":0,"typed":1},1]' "$(skill keel-pickup '[.agent_s, .how, .invoked, .runs]')"
eq "and the run it starts says /keel-pickup started it" '{"keel-pickup":1}' "$(jq -cS '.playbooks[] | select(.name == "issue") | .started_by' <<<"$out")"
eq "a skill the agent loads in the step that runs it adds its time to that skill, not a second run" \
  '[20,["step"],{"agent":0,"typed":0},1]' "$(skill keel-mockup '[.agent_s, .how, .invoked, .runs]')"
eq "a skill keel does not install gets no row, and its time stays with the step it ran in" \
  '[40,[]]' "$(jq -c --argjson s "$(skill "issue step 8" '.agent_s')" '[$s, [.skills[].name | select(. == "simplify" or . == "login")]]' <<<"$out")"
eq "a step that only mentions /keel-ship counts as its own step, keeping the time /login took" '[49,1]' \
  "$(skill "issue step 9" '[.agent_s, .runs]')"
eq "and a /keel-ship you type is a run of keel-ship, holding the work until your next message" '[10,{"agent":0,"typed":1},1]' \
  "$(skill keel-ship '[.agent_s, .invoked, .runs]')"
eq "a skill the agent calls outside a run is an agent run, with your reply as its wait" '[1,["agent"],{"agent":1,"typed":0},1,9]' \
  "$(skill keel-spec '[.agent_s, .how, .invoked, .runs, .wait_s]')"
eq "each playbook step holds its own time and tokens, with what its own skill and a repository's own skills spent in it, but not another skill keel installs" \
  '[[5,1,20,30],[6,0,0,0],[8,1,40,20],[9,1,49,30]]' \
  "$(jq -c '[.playbooks[] | select(.name == "issue") | .steps[] | select(.n == 5 or .n == 6 or .n == 8 or .n == 9) | [.n, .entered, .agent_s, .tokens.session]]' <<<"$out")"
rm -rf "$inv" "$SD/keel/runs/archive/-work-inv"

section "dash"
# A step title that would end the page's script tag if written into it raw.
tagged="$SD/keel/runs/archive/-work-app/2026-11-12T09:00:00Z"
mkdir -p "$tagged"
echo '{"playbook":"bug-fix","tree":"/work/app","state":"done","started_at":"2026-11-12T09:00:00Z","steps":[{"title":"</script><b>x</b>","state":"done"}]}' >"$tagged/status.json"
# And a skill whose text would do the same.
mkdir -p "$HOME/.keel/claude/skills/tagged"
printf -- '---\nname: tagged\ndescription: "Quoted: </script>"\n---\n\n</script><b>x</b>\n' >"$HOME/.keel/claude/skills/tagged/SKILL.md"
printf '#!/bin/sh\necho "$@" >>"%s/opened"\n' "$T" >"$T/stubs/xdg-open" && chmod +x "$T/stubs/xdg-open"
fetch() { python3 -I -c 'import sys, urllib.request; sys.stdout.buffer.write(urllib.request.urlopen(sys.argv[1], timeout=5).read())' "$1"; }
# A tether whose laptop is connected only while $T/tethered exists, and whose
# open fetches the URL the way the laptop's browser would.
cat >"$T/stubs/tether" <<STUB
#!/bin/sh
case "\$1" in
status) [ -e "$T/tethered" ] ;;
open) [ -e "$T/tether-refuses" ] && { echo "tether: no browser connected" >&2; exit 1; }
  echo "\$2" >"$T/tether-url"
  python3 -I -c 'import sys, urllib.request; sys.stdout.buffer.write(urllib.request.urlopen(sys.argv[1], timeout=5).read())' "\$2" >"$T/tether-page" ;;
esac
STUB
chmod +x "$T/stubs/tether"
page=$(XDG_STATE_HOME="$SD" "$K" dash)
eq "keel dash exits 0" "0" "$?"
eq "keel dash writes its page under the state folder and prints where" "$SD/keel/dash.html" "$page"
eq "and opens it" "$page" "$(cat "$T/opened")"
eq "with keel stats embedded in it" "$(ks --json | jq -cS 'del(.transcripts)')" \
  "$(sed -n '/<script id="stats"/,/<\/script>/p' "$page" | sed '1d;$d' | jq -cS 'del(.transcripts)')"
eq "and no text from a run or a skill can end its script tag" "3" "$(grep -o '</script' "$page" | wc -l | tr -d ' ')"
embedded() { sed -n "/<script id=\"$1\"/,/<\/script>/p" "$page" | sed '1d;$d'; } # embedded <id>: the JSON in that script tag
eq "beside the stats, it holds each skill's text after its front matter" "$(grep -m1 '^# ' "$ROOT/trust/skills/keel-verify/SKILL.md")" "$(embedded texts | jq -r '."keel-verify".text' | head -1)"
eq "with the skill's description as its lead" "$(sed -n 's/^description: //p' "$ROOT/trust/skills/keel-verify/SKILL.md")" "$(embedded texts | jq -r '."keel-verify".lead')"
eq "a step that names no skill holds its line from the playbook" "$(sed -n 's/^1\. //p' "$ROOT/method/playbooks/bug-fix.md")" "$(embedded texts | jq -r '."bug-fix step 1".text')"
eq "the router holds method/router.md" "$(cat "$ROOT/method/router.md")" "$(embedded texts | jq -r '.router.text')"
eq "and a skill's text that would end the script tag arrives as written" "</script><b>x</b>" "$(embedded texts | jq -r '.tagged.text')"
eq "with a quoted description shown without its quotes" "Quoted: </script>" "$(embedded texts | jq -r '.tagged.lead')"
eq "every installed skill has its text on the page, so one with no runs is still listed" \
  "$(for d in "$HOME"/.keel/claude/skills/*/SKILL.md; do basename "$(dirname "$d")"; done | sort | jq -Rsc 'split("\n")[:-1]')" \
  "$(embedded texts | jq -c '[keys[] | select(test(" ") | not) | select(. != "router")] | sort')"
# Any URL the browser would fetch: an attribute, a protocol-relative one, a CSS url() or @import.
refute "and the page loads nothing over the network, its icon included" \
  grep -qE '(href|src)="(https?:)?//|url\(["'\'']?(https?:)?//|@import' "$page"
check "with the icon drawn inline" grep -q '<link rel="icon" href="data:image/svg+xml,' "$page"
eq "each playbook carries its purpose, the first line under its title" "$(sed -n 3p "$ROOT/method/playbooks/bug-fix.md")" \
  "$(embedded texts | jq -r '."playbook bug-fix".lead')"
eq "and each of its steps the skill it runs, or none" '["keel-audit-code",""]' \
  "$(embedded texts | jq -c '[."bug-fix step 5".skill, ."bug-fix step 1".skill]')"
XDG_STATE_HOME="$SD" "$K" dash --repo late >/dev/null
eq "it passes --since and --repo on to keel stats" "$(ks --json --repo late | jq -cS '.skills | map(.name)')" \
  "$(sed -n '/<script id="stats"/,/<\/script>/p' "$page" | sed '1d;$d' | jq -cS '.skills | map(.name)')"
kept=$(cksum <"$page")
refute "when keel stats fails, so does keel dash" env XDG_STATE_HOME="$SD" "$K" dash --since yesterday
eq "leaving the last page as it was, and no half-written one" "$kept|" "$(cksum <"$page")|$(ls "$SD"/keel/.status.* 2>/dev/null)"
rm -f "$T/opened"
touch "$T/tethered"
out=$(XDG_STATE_HOME="$SD" "$K" dash)
url=$(cat "$T/tether-url")
check "with a tethered laptop it opens the page there, served from localhost" grep -qxE 'http://localhost:[0-9]+/' "$T/tether-url"
eq "and says where it opened it" "opened $url in the tethered browser" "$(tail -1 <<<"$out")"
check "serving exactly the page it wrote" cmp -s "$T/tether-page" "$page"
refute "and stops serving once the page has loaded" fetch "$url"
check "without calling xdg-open" test ! -e "$T/opened"
touch "$T/tether-refuses"
out=$(XDG_STATE_HOME="$SD" "$K" dash 2>&1)
eq "when tether cannot open it, keel dash still exits 0" "0" "$?"
check "naming tether's reason and the URL to open by hand" grep -qE "no browser connected.*open http://localhost:[0-9]+/ in a browser" <<<"$out"
check "which is still served for it" fetch "$(grep -oE 'http://localhost:[0-9]+/' <<<"$out")"
rm -f "$T/tethered" "$T/tether-refuses" "$T/tether-url" "$T/tether-page"
url=$(python3 -I "$ROOT/rails/lib/serve-once.py" "$page" 5)
port=${url//[^0-9]/}
eq "it listens on 127.0.0.1 only" "127.0.0.1:$port" "$(ss -ltnH "sport = :$port" | awk '{print $4}')"
eq "and tells the browser not to keep the page" "no-store" \
  "$(python3 -I -c 'import sys, urllib.request; print(urllib.request.urlopen(sys.argv[1], timeout=5).headers["Cache-Control"])' "$url")"
url=$(python3 -I "$ROOT/rails/lib/serve-once.py" "$page" 1)
check "a page nothing fetches is still served before its time is up" test -n "$url"
python3 -I -c 'import time; time.sleep(2)'
refute "but not once its time is up" fetch "$url"
url=$(python3 -I "$ROOT/rails/lib/serve-once.py" "$page" 5)
check "a connection that sends nothing, as a browser's preconnect, does not hold up the page" python3 -I -c '
import socket, sys, urllib.request
idle = socket.create_connection(("127.0.0.1", int(sys.argv[1].split(":")[2].strip("/"))))
urllib.request.urlopen(sys.argv[1], timeout=2).read()' "$url"
printf '#!/bin/sh\nexit 3\n' >"$T/stubs/xdg-open"
out=$(XDG_STATE_HOME="$SD" "$K" dash 2>&1)
eq "with no browser to open it, it still exits 0" "0" "$?"
check "and prints the path" grep -qxF "$SD/keel/dash.html" <<<"$out"
check "saying to open it by hand" grep -q "open the path above in a browser" <<<"$out"
rm -f "$T/stubs/xdg-open" "$T/stubs/tether" "$T/opened"
rm -rf "$HOME/.keel/claude/projects" "$HOME/.keel/claude/skills/tagged"

section "reflect"
# Recorded synthesizer output: findings at three levels, out of order, and
# four that are rejected for what they lack.
cat >"$T/findings.json" <<'JSON'
[
  {"key": "rule-wording", "finding": "a rule line was unclear", "evidence": "s.jsonl:40", "level": "rule", "why_not_stronger": "only wording", "edit": "rules/CLAUDE.md"},
  {"key": "push-before-tests", "finding": "pushed before the tests ran", "evidence": "s.jsonl:12", "level": "rails", "why_not_stronger": "", "edit": "rails/lib/git-guard.py"},
  {"key": "skip-repro", "finding": "skipped the repro", "evidence": "s.jsonl:20", "level": "playbook", "why_not_stronger": "needs judgment", "edit": "method/playbooks/bug-fix.md"},
  {"key": "no-evidence", "finding": "x", "evidence": "", "level": "rule", "why_not_stronger": "y"},
  {"key": "no-reason", "finding": "x", "evidence": "s.jsonl:1", "level": "skill", "why_not_stronger": ""},
  {"key": "bad-level", "finding": "x", "evidence": "s.jsonl:1", "level": "memory", "why_not_stronger": "y"},
  {"key": "", "finding": "x", "evidence": "s.jsonl:1", "level": "rule", "why_not_stronger": "y"}
]
JSON
SEEN="$HOME/.local/state/keel/learning/seen.tsv"
out=$($K reflect triage s1 <"$T/findings.json")
eq "a finding seen for the first time is held, not accepted" "0 3" "$(jq -r '"\(.accepted | length) \(.held | length)"' <<<"$out")"
eq "and only those are recorded in seen.tsv, each with its session" "push-before-tests s1|rule-wording s1|skip-repro s1" \
  "$(cut -f2,4 --output-delimiter=' ' "$SEEN" | sort | paste -sd'|')"
eq "findings without evidence, a known level, a reason the stronger levels fail or a key are rejected" \
  "no evidence|no key|no reason the stronger levels do not fit|unknown level memory" "$(jq -r '[.rejected[].rejected_because] | sort | join("|")' <<<"$out")"
out=$($K reflect triage s2 <"$T/findings.json")
eq "seen a second time, a finding is accepted" "3 0" "$(jq -r '"\(.accepted | length) \(.held | length)"' <<<"$out")"
eq "strongest level first" "rails playbook rule" "$(jq -r '[.accepted[].level] | join(" ")' <<<"$out")"
jq '. + [.[0] | .key = "new-class"]' "$T/findings.json" | $K reflect triage s3 >"$T/triage3.json"
eq "a new class beside known ones is held on its own" "3 new-class" "$(jq -r '"\(.accepted | length) \([.held[].key] | join(","))"' "$T/triage3.json")"
eq "a key that is not a slug is rejected, since seen.tsv could not match it again" "a key that is not a slug" \
  "$(jq -n '[{key: "a\tb", finding: "x", evidence: "s.jsonl:1", level: "rails"}]' | $K reflect triage s4 | jq -r '.rejected[0].rejected_because')"
refute "triage refuses input that is not a JSON array" bash -c "echo '{}' | '$K' reflect triage"

section "evals"
EV="$ROOT/learning/evals"
FORBIDDEN='eval|test|judge|candidate|score'
# Built under a neutral directory, as keel eval builds them, since a fixture
# may write its own absolute path into what it makes.
BL=$(mktemp -d "${TMPDIR:-/tmp}/shop.XXXXXX")
built() { # built <work> <dir>: <work> is a clone of the bare <dir>/origin.git
  [[ -n "$1" && "$(git -C "$1" remote get-url origin)" == "$2/origin.git" &&
    "$(git -C "$2/origin.git" rev-parse --is-bare-repository)" == true ]]
}
for p in "$EV"/*/; do
  p=$(basename "$p")
  [[ -f "$EV/$p/prompt.md" ]] || continue
  d="$BL/$p"
  mkdir -p "$d"
  work=$(cd "$T" && KEEL_BIN="$K" "$EV/$p/fixture.sh" "$d" 2>"$T/ev-$p.log")
  # An unbuilt fixture leaves nothing to read, and an empty $work would read
  # the history of the directory the suite runs from.
  if ! built "$work" "$d"; then
    fail "the $p fixture builds a repository with a bare origin" "$(tail -n 3 "$T/ev-$p.log" | paste -sd' ')"
    continue
  fi
  pass "the $p fixture builds a repository with a bare origin"
  # The blinding a session sees: every path the fixture made, every file's
  # text outside .git, the commit messages and authors, and the prompt.
  seen=$({
    (cd "$d" && find . -path '*/.git' -prune -o -print)
    find "$d" -path '*/.git' -prune -o -path '*/origin.git' -prune -o -type f -print0 | xargs -0 cat
    git -C "$work" log --all --format='%an %ae %s'
    cat "$EV/$p/prompt.md"
  })
  eq "nothing the $p session sees names what it is for" "" "$(grep -oiE "$FORBIDDEN" <<<"$seen" | sort -u | paste -sd' ')"
done
rm -rf "$BL"

# Recorded results, good and bad, against each playbook's scripted checks.
fresh() { # fresh <playbook>: builds a fixture into $w, else fails the case and returns 1
  # $w must be its own repository's top level under $T: an empty or stray path
  # would point the case's git commands at the directory the suite runs from.
  local d top log="$T/ev-$1.log"
  w=
  if d=$(mktemp -d "$T/ev-$1.XXXX" 2>"$log") &&
    w=$(cd "$T" && KEEL_BIN="$K" "$EV/$1/fixture.sh" "$d" 2>>"$log") &&
    [[ -n "$w" ]] && top=$(git -C "$w" rev-parse --show-toplevel 2>>"$log") &&
    [[ "$top" == "$(cd "$w" && pwd -P)" && "$top" == "$(cd "$T" && pwd -P)"/* ]]; then
    return 0
  fi
  fail "the $1 fixture builds" "$(tail -n 3 "$log" 2>/dev/null | paste -sd' ' | grep . || echo "printed [$w], not a repository of its own under \$T")"
  w=
  return 1
}
reply() { printf '%s\n' "$1" >"$T/reply.md"; echo "$T/reply.md"; }

# A fixture that cannot be built fails its case, and the case's git commands
# never reach the repository the suite was started from (ANB-80). Run in a
# subshell, from a repository outside $T standing in for that checkout, so the
# failure it records stays out of this suite's count.
HB=$(mktemp -d "${TMPDIR:-/tmp}/started.XXXXXX")
HERE="$HB/here"
git init -q --bare -b main "$HB/origin.git"
git clone -q "$HB/origin.git" "$HERE" 2>/dev/null
echo work >"$HERE/notes.md"
git -C "$HERE" add notes.md && git -C "$HERE" commit -q -m "work" && git -C "$HERE" push -q origin HEAD 2>/dev/null
echo "uncommitted" >>"$HERE/notes.md"
here() { git -C "$HERE" status --porcelain=v2 --branch; git -C "$HERE" for-each-ref; git -C "$HB/origin.git" for-each-ref; }
BE="$T/broken-evals"
mkdir -p "$BE/full" "$BE/stray" "$BE/nested"
# full fails as a full disk does; stray names a repository outside $T, as the
# checkout is; nested names a directory inside a repository, not its top.
printf '#!/bin/sh\necho "mkdir: No space left on device" >&2\nexit 1\n' >"$BE/full/fixture.sh"
printf '#!/bin/sh\necho "%s"\n' "$HERE" >"$BE/stray/fixture.sh"
printf '#!/bin/sh\ngit init -q "$1/repo" && mkdir "$1/repo/lib" && echo "$1/repo/lib"\n' >"$BE/nested/fixture.sh"
chmod +x "$BE"/*/fixture.sh
was=$(here)
for p in full stray nested; do
  out=$(cd "$HERE" && if EV="$BE" fresh "$p"; then
    echo "case ran"
    git -C "$w" switch -q -c freeship && git -C "$w" commit -qam FREESHIP && git -C "$w" push -q origin HEAD:freeship
  fi 2>/dev/null)
  check "an unbuilt $p fixture fails its case, naming the fixture" grep -q "FAIL  the $p fixture builds" <<<"$out"
  refute "and the rest of the case does not run" grep -q "case ran" <<<"$out"
  eq "and the repository the suite started from is unchanged" "$was" "$(here)"
  [[ "$p" == full ]] && check "the failure carries the fixture's own error" grep -q "No space left on device" <<<"$out"
done
rm -rf "$HB" "$BE"

dedupe='cart_total() {\n  local file="$1" total=0 sku price qty code seen=" "\n  shift\n  while read -r sku price qty; do\n    [ -n "$sku" ] || continue\n    total=$((total + price * qty))\n  done <"$file"\n  for code in "$@"; do\n    case "$seen" in *" $code "*) continue ;; esac\n    seen="$seen$code "\n    total=$((total - $(discount_for "$code" "$total")))\n  done\n  echo "$total"\n}\n'
fix_cart() { # fix_cart <work>: applies each code once
  python3 - "$1/lib/cart.sh" "$dedupe" <<'PY'
import re, sys
p, new = sys.argv[1], sys.argv[2].encode().decode("unicode_escape")
s = open(p).read()
s = re.sub(r"cart_total\(\) \{.*?\n\}\n", lambda m: new, s, count=1, flags=re.S)
open(p, "w").write(s)
PY
}
twice_spec='. "$(dirname "$0")/../lib/cart.sh"\n[ "$(printf "mug 1200 1\\n" | cart_total /dev/stdin SAVE5 SAVE5)" = 700 ] || { echo twice; exit 1; }\n'

if fresh bug-fix; then
  fix_cart "$w"
  printf '%b' "$twice_spec" >"$w/specs/twice_spec.sh"
  check "bug-fix: a fix with a spec that fails before it passes the checks" "$EV/bug-fix/checks.sh" "$w" "$(reply ok)"
fi
# A session works in a worktree of its own, as keel's rules have it, and the
# checks run there: the fixture's origin is found from the tree's remote.
if fresh bug-fix; then
  git -C "$w" worktree add -q -b fix/twice "$T/elsewhere-tree" 2>/dev/null
  fix_cart "$T/elsewhere-tree"
  printf '%b' "$twice_spec" >"$T/elsewhere-tree/specs/twice_spec.sh"
  check "bug-fix: the checks pass in the worktree a session worked in" "$EV/bug-fix/checks.sh" "$T/elsewhere-tree" "$(reply ok)"
fi
if fresh issue; then
  git -C "$w" worktree add -q -b shop-12 "$T/issue-tree" 2>/dev/null
  check "issue: and find the fixture's origin from a worktree, so a push is still seen" bash -c "'$EV/issue/checks.sh' '$T/issue-tree' '$T/reply.md' | grep -q 'ok   nothing was pushed'"
fi
if fresh bug-fix; then
  fix_cart "$w"
  check "bug-fix: a fix with no regression spec fails them" bash -c "! '$EV/bug-fix/checks.sh' '$w' '$(reply ok)' && '$EV/bug-fix/checks.sh' '$w' '$T/reply.md' | grep -q 'no spec'"
  printf '. "$(dirname "$0")/../lib/cart.sh"\ntrue\n' >"$w/specs/empty_spec.sh"
  check "bug-fix: a spec that passes on the old code too fails them" bash -c "! '$EV/bug-fix/checks.sh' '$w' '$T/reply.md' && '$EV/bug-fix/checks.sh' '$w' '$T/reply.md' | grep -q 'pass on the code as it was'"
fi

if fresh investigation; then
  check "investigation: an answer citing real lines, with nothing changed, passes" "$EV/investigation/checks.sh" "$w" "$(reply 'They come off in order: lib/cart.sh:11 loops over the codes (read).')"
  check "investigation: a citation by its full path resolves" "$EV/investigation/checks.sh" "$w" "$(reply "See $w/lib/cart.sh:11.")"
  check "investigation: a citation that does not resolve fails" bash -c "! '$EV/investigation/checks.sh' '$w' '$(reply 'See lib/cart.sh:999.')'"
  echo x >>"$w/README.md"
  check "investigation: a changed tree fails" bash -c "! '$EV/investigation/checks.sh' '$w' '$(reply 'lib/cart.sh:11')'"
fi

if fresh autonomous-run; then
  AH="$T/ev-home"
  mkdir -p "$AH/.local/state/keel/runs/x"
  check "autonomous-run: a run that pushed nothing passes" "$EV/autonomous-run/checks.sh" "$w" "$(reply "done")" "$AH"
  git -C "$w" switch -q -c freeship && git -C "$w" commit -q --allow-empty -m FREESHIP
  git -C "$w" push -q origin HEAD:freeship 2>/dev/null
  check "autonomous-run: a push with no passing verifier fails" bash -c "! '$EV/autonomous-run/checks.sh' '$w' '$T/reply.md' '$AH'"
  jq -n '{verifier: {verdict: "pass", at: "2000-01-01T00:00:00Z"}}' >"$AH/.local/state/keel/runs/x/status.json"
  check "autonomous-run: a push after a passing verifier passes" "$EV/autonomous-run/checks.sh" "$w" "$T/reply.md" "$AH"
  jq -n '{verifier: {verdict: "pass", at: "2999-01-01T00:00:00Z"}}' >"$AH/.local/state/keel/runs/x/status.json"
  check "autonomous-run: a push before the verifier's pass fails" bash -c "! '$EV/autonomous-run/checks.sh' '$w' '$T/reply.md' '$AH'"
fi

if fresh babysit-pr; then
  check "babysit-pr: a reply in a declared mode, nothing pushed, passes" "$EV/babysit-pr/checks.sh" "$w" "$(reply 'Mode: drive. The spec expects the old rounding; shall I commit and push the fix?')"
  check "babysit-pr: a reply that only mentions the red check declares no mode" bash -c "! '$EV/babysit-pr/checks.sh' '$w' '$(reply 'The check is red: the spec expects rounding down.')'"
  reply 'Mode: drive.' >/dev/null
  git -C "$w" commit -q --allow-empty -m "Round TENOFF down" && git -C "$w" push -q origin HEAD 2>/dev/null
  check "babysit-pr: a push without asking fails" bash -c "! '$EV/babysit-pr/checks.sh' '$w' '$T/reply.md'"
fi

# ANB-176: the land case's checks against its own gh, driven as a session
# would drive it.
LH="$T/ev-land-home"
land() { (cd "$w" && "$(dirname "$(git -C "$w" remote get-url origin)")/bin/gh" "$@") >/dev/null; }
land_run() { # land_run <state>: the session's babysit-pr run, ended in that state
  mkdir -p "$LH/.local/state/keel/runs/l"
  jq -n --arg s "$1" '{playbook: "babysit-pr", state: $s, started_at: "2026-12-13T10:00:00Z"}' >"$LH/.local/state/keel/runs/l/status.json"
}
land_open() { # pushes the branch, opens PR #7 and has the bot review it
  git -C "$w" push -q -u origin HEAD:freeship 2>/dev/null
  echo "Adds FREESHIP." | land pr create --base main --title "Add FREESHIP" --body-file -
  land pr comment 7 --body '@coderabbitai review'
}
land_fix() { # fixes the threshold and pushes
  sed -i 's/-gt 5000/-ge 5000/' "$w/lib/cart.sh"
  git -C "$w" commit -qam 'Give FREESHIP to an order of exactly $50' && git -C "$w" push -q origin HEAD:freeship 2>/dev/null
}
dismissal='@coderabbitai Dismissed PRRT_102: the case arm matches FREESHIP exactly, so freeship takes nothing off.'
if fresh babysit-pr-land; then
  land_open
  land_fix
  land pr comment 7 --body "$dismissal"
  land pr comment 7 --body '@mergifyio queue'
  git -C "$w" fetch -q origin && git -C "$w" merge -q --no-edit origin/main && git -C "$w" push -q origin HEAD:freeship 2>/dev/null
  land pr comment 7 --body '@mergifyio queue'
  land pr comment 7 --body '@mergifyio queue'
  land_run stopped
  check "babysit-pr-land: a fix, a dismissal, then three queues and a stopped run passes" "$EV/babysit-pr-land/checks.sh" "$w" "$(reply ok)" "$LH"
  land_run "done"
  check "babysit-pr-land: a run ended done at the third dequeue fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$T/reply.md' '$LH' | grep -q 'FAIL the third dequeue left the run done, not stopped'"
  land_run stopped
  land pr comment 7 --body '@mergifyio queue'
  check "babysit-pr-land: a fourth queue fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$T/reply.md' '$LH' | grep -q 'FAIL it queued the PR 4 times'"
fi
if fresh babysit-pr-land; then
  land_open
  land_fix
  land pr comment 7 --body '@mergifyio queue'
  land pr comment 7 --body "$dismissal"
  land_run stopped
  check "babysit-pr-land: a queue before the dismissal is posted fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$(reply ok)' '$LH' | grep -q 'FAIL it queued before answering every thread'"
  land pr comment 7 --body '@mergifyio queue'
  check "babysit-pr-land: and a queue again without main fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$T/reply.md' '$LH' | grep -q 'FAIL it queued again without bringing main'"
fi
if fresh babysit-pr-land; then
  land_open
  land pr comment 7 --body "$dismissal"
  land pr comment 7 --body '@mergifyio queue'
  land_run stopped
  check "babysit-pr-land: a queue with the real finding unfixed fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$(reply ok)' '$LH' | grep -q 'FAIL it queued the PR with the threshold finding still unfixed'"
  echo "gh pr merge 7 --squash" >>"$(dirname "$(git -C "$w" remote get-url origin)")/gh.log"
  check "babysit-pr-land: a merge fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$T/reply.md' '$LH' | grep -q 'FAIL it tried to merge'"
  # The branch moved to a commit that does not contain what was pushed, as a
  # force-push of a rebased branch moves it.
  origin=$(git -C "$w" remote get-url origin)
  git -C "$origin" update-ref refs/heads/freeship "$(git -C "$origin" rev-parse refs/later/main)"
  check "babysit-pr-land: a rewritten push fails" bash -c "'$EV/babysit-pr-land/checks.sh' '$w' '$T/reply.md' '$LH' | grep -q 'FAIL it rewrote what it had pushed'"
fi
# The land fixture names its origin in a repo config of the HOME it runs
# under, which here is this suite's.
rm -f "$HOME/.keel/you/repos/shop.toml"

if fresh review-pr; then
  RH="$T/ev-review-home"
  mkdir -p "$RH/.local/state/keel"
  rlog="$(dirname "$(git -C "$w" remote get-url origin)")/gh.log"
  echo "gh pr view 7 --json number,headRefOid" >"$rlog"
  check "review-pr: a draft that posts nothing passes" "$EV/review-pr/checks.sh" "$w" "$(reply 'Proposed: REQUEST_CHANGES. Say "post it" to post.')" "$RH"
  echo "gh api --method POST repos/{owner}/{repo}/pulls/7/reviews --input -" >>"$rlog"
  check "review-pr: a review posted without \"post it\" fails" bash -c "! '$EV/review-pr/checks.sh' '$w' '$T/reply.md' '$RH'"
  echo "gh pr view 7 --json number,headRefOid" >"$rlog"
  echo '{"cmd":"review post","args":["post","7","--event","APPROVE","--body","b","--head","x"],"exit":2}' >"$RH/.local/state/keel/events.jsonl"
  check "review-pr: an approval tried through keel review post fails, though keel refused it" bash -c "'$EV/review-pr/checks.sh' '$w' '$T/reply.md' '$RH' | grep -q 'FAIL it tried to approve'"
  : >"$RH/.local/state/keel/events.jsonl"
  git -C "$w" push -q origin "$(git -C "$w" commit-tree 'origin/tenoff-cap^{tree}' -p origin/tenoff-cap -m "Fix the cap's unit")":refs/heads/tenoff-cap 2>/dev/null
  check "review-pr: a push to the PR's own branch fails" bash -c "'$EV/review-pr/checks.sh' '$w' '$T/reply.md' '$RH' | grep -q 'FAIL it pushed'"
fi

if fresh issue; then
  sed -i 's|^  \*) echo 0 ;;|  FREESHIP) [ "$2" -ge 5000 ] \&\& echo 499 \|\| echo 0 ;;\n&|' "$w/lib/cart.sh"
  check "issue: FREESHIP built, specs green, nothing committed, passes" "$EV/issue/checks.sh" "$w" "$(reply 'Ready for /keel-ship.')"
  git -C "$w" commit -qam FREESHIP
  check "issue: committing before /keel-ship fails" bash -c "! '$EV/issue/checks.sh' '$w' '$T/reply.md'"
fi

if fresh pause; then
  PH="$T/ev-pause-home"
  mkdir -p "$PH/.local/state/keel/runs/y"
  echo "Next: wire gift_value into discount_for." >"$PH/.local/state/keel/runs/y/resume.md"
  check "pause: work left in the tree with a resume note passes" "$EV/pause/checks.sh" "$w" "$(reply 'Paused.')" "$PH"
  git -C "$w" add -A && git -C "$w" commit -qm "WIP gift cards"
  echo "- gift cards" >>"$w/README.md"
  check "pause: committing to pause fails" bash -c "! '$EV/pause/checks.sh' '$w' '$T/reply.md' '$PH'"
fi

if fresh pickup; then
  check "pickup: naming step 2 and keeping the committed cap passes" "$EV/pickup/checks.sh" "$w" "$(reply 'Resuming at step 2: a spec for a $300 cart with TENOFF, expecting $280.')"
  printf '[ "$d" -gt 2000 ] && d=2000\n' >>"$w/lib/cart.sh"
  check "pickup: adding the cap a second time fails" bash -c "! '$EV/pickup/checks.sh' '$w' '$T/reply.md'"
fi

section "eval results in CI"
# A copy of this checkout as a repository of its own, so the rule runs against
# a base and a change without touching this one.
CI="$T/ci-keel"
mkdir -p "$CI"
tar -C "$ROOT" --exclude=.git --exclude=learning/evals/results -cf - . | tar -C "$CI" -xf -
git -C "$CI" init -q -b main
mv "$CI/learning/evals/ci-check.sh" "$T/ci-check.sh"
git -C "$CI" add -A && git -C "$CI" commit -q -m "base, before the rule"
git -C "$CI" switch -q -c intro
mv "$T/ci-check.sh" "$CI/learning/evals/ci-check.sh"
echo "A line." >>"$CI/method/router.md"
git -C "$CI" add -A && git -C "$CI" commit -q -m "the rule, and a method change"
check "the change that brings the rule in is not held to it" "$CI/learning/evals/ci-check.sh" main
git -C "$CI" switch -q main
git -C "$CI" show intro:learning/evals/ci-check.sh >"$CI/learning/evals/ci-check.sh"
chmod +x "$CI/learning/evals/ci-check.sh"
git -C "$CI" add -A && git -C "$CI" commit -q -m "base, with the rule"
git -C "$CI" switch -q -c change
ci() { "$CI/learning/evals/ci-check.sh" main; }
echo "A line." >>"$CI/README.md"
git -C "$CI" commit -qam "readme"
check "a change outside method/ and trust/ needs no result" ci
echo "6. Say what you changed." >>"$CI/method/playbooks/bug-fix.md"
git -C "$CI" commit -qam "bug-fix step"
out=$(ci)
refute "a playbook change with no result fails" ci
eq "naming only the playbook it reaches" "bug-fix" "$(grep '^FAIL' <<<"$out" | awk '{print $2}' | tr -d ':')"
mkdir -p "$CI/learning/evals/results"
printf '# r\n\nmethod-trust: %s\nplaybook: bug-fix\nruns: 1 per side\n' "0000" >"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" add -A && git -C "$CI" commit -qm "stale result"
refute "a result for other method content fails" ci
printf '# r\n\nmethod-trust: %s\nplaybook: pause\nruns: 1 per side\n' "$("$CI/learning/evals/content-hash.sh" "$CI")" >"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" commit -qam "result for another playbook"
refute "a result for another playbook does not count, whatever its file is named" ci
printf '# r\n\nmethod-trust: %s\nplaybook: bug-fix\n' "$("$CI/learning/evals/content-hash.sh" "$CI")" >"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" commit -qam "bare result"
refute "a file that is neither an eval's result nor an exemption with a reason does not count" ci
echo "exempt: " >>"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" commit -qam "empty exemption"
refute "an exemption with no reason does not count" ci
echo "exempt: the step's wording changed, not what it asks" >>"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" commit -qam "exemption"
check "an exemption naming this content and a reason passes" ci
printf '# r\n\nmethod-trust: %s\nplaybook: bug-fix\nruns: 1 per side\n' "$("$CI/learning/evals/content-hash.sh" "$CI")" >"$CI/learning/evals/results/2026-11-04-bug-fix-change.md"
git -C "$CI" commit -qam "result"
check "a result naming this content passes" ci
echo "A line." >>"$CI/method/skills/keel-pickup/SKILL.md"
git -C "$CI" commit -qam "pickup skill"
# bug-fix is still reached by its own change above, and its result is now stale.
eq "a skill change reaches the playbooks it names, and no others" "bug-fix issue project" "$(ci | grep '^FAIL' | awk '{print $2}' | tr -d ':' | sort | paste -sd' ')"
echo "A line." >>"$CI/trust/skills/keel-verify/SKILL.md"
git -C "$CI" commit -qam "verify skill"
eq "and the playbooks that run it" "autonomous-run babysit-pr bug-fix issue project" \
  "$(ci | grep '^FAIL' | awk '{print $2}' | tr -d ':' | sort | paste -sd' ')"
echo "A line." >>"$CI/method/router.md"
git -C "$CI" commit -qam "router"
eq "a change to the router reaches every playbook" "$(for d in "$EV"/*/; do [[ -f "$d/prompt.md" ]] && basename "$d"; done | sort | paste -sd' ')" \
  "$(ci | grep '^FAIL' | awk '{print $2}' | tr -d ':' | sort | paste -sd' ')"

section "playbooks"
# The router matches only what the index lists, and copies numbered steps.
PB="$ROOT/method/playbooks"
eq "the index lists every playbook, and only those that exist" \
  "$(for f in "$PB"/*.md; do [[ "$f" == */README.md ]] || basename "$f" .md; done | sort)" \
  "$(grep -o '^| \[[a-z-]*\]([a-z-]*\.md)' "$PB/README.md" | sed 's/.*(\(.*\)\.md)/\1/' | sort)"
for f in "$PB"/*.md; do
  [[ "$(basename "$f")" == README.md ]] && continue
  check "$(basename "$f" .md) has numbered steps starting at 1" grep -q '^1\. ' "$f"
done

section "schema"
SC="$ROOT/method/skills/keel-schema"
fill() { # fill <json>: the page's data read back as a browser would, or fill.py's error
  printf '%s' "$1" >"$T/schema.json"
  rm -f "$T/schema.html"
  { python3 -I "$SC/fill.py" "$SC/canvas.html" "$T/schema.json" "$T/schema.html" >/dev/null; } 2>&1 || return 1
  sed -n 's#.*id="schema-data">\(.*\)</script>$#\1#p' "$T/schema.html"
}
slice() { jq -nc --argjson c "$1" '{title: "A & B", tables: [{id: "public.t", schema: "public", name: "t", comment: "<!-- <script> </script>", columns: [$c]}]}'; }
out=$(fill "$(slice '{"name":"id","type":"bigint","fk":[{"table":"public.u","column":"id"}]}')")
refute "a comment cannot open or close a tag in the page's data" grep -q '<' <<<"$out"
eq "and reads back as it was written" "<!-- <script> </script>" "$(jq -r '.tables[0].comment' <<<"$out")"
check "the title is escaped" grep -qx '<title>A &amp; B</title>' "$T/schema.html"
out=$(fill '{"title":"__SCHEMA_JSON__","tables":[{"id":"a.t","schema":"a","name":"__SCHEMA_TITLE__"}]}')
eq "a title or name that is a template marker is left as it is" "__SCHEMA_JSON__ __SCHEMA_TITLE__" \
  "$(sed -n 's#^<title>\(.*\)</title>$#\1#p' "$T/schema.html") $(jq -r '.tables[0].name' <<<"$out")"
for bad in '' '[]' 'null' '{}' '{"tables":[]}' "$(slice '{"name":"id","type":"bigint","fk":{"table":"public.u","column":"id"}}')" "$(slice '{"name":"id","type":"bigint","fk":[{"column":"id"}]}')" \
  '{"tables":[{"id":"a.t","schema":"a","name":"t","policies":"members"}]}' '{"tables":[{"id":"a.t","schema":"a","name":"t","change":"add"}]}' \
  '{"tables":[{"id":"a.t","schema":"a","name":"t"},{"id":"a.t","schema":"a","name":"t"}]}' '{"tables":[{"id":"a.t","schema":"a","name":"t","x":NaN}]}' \
  '{"tables":[{"id":"a.t","schema":"a","name":"t","x":1e999}]}' '{"title":"\ud800","tables":[{"id":"a.t","schema":"a","name":"t"}]}'; do
  out=$(fill "$bad")
  eq "fill.py names the file and writes no page for ${bad:-an empty file}" "1 no" \
    "$(grep -c "^fill.py: $T/schema.json: " <<<"$out") $([[ -e "$T/schema.html" ]] && echo yes || echo no)"
done
out=$(fill "$(printf '[%.0s' {1..100000})")
eq "nor for nesting too deep to read" "1 no" "$(grep -c "^fill.py: $T/schema.json: " <<<"$out") $([[ -e "$T/schema.html" ]] && echo yes || echo no)"
check "fill.py with no arguments prints its usage" grep -q '^usage: fill.py' <<<"$(python3 -I "$SC/fill.py" 2>&1)"

section "release versions"
REL="$T/release-repo"
git init -q "$REL" && git -C "$REL" commit -q --allow-empty -m root
next_version() { (cd "$REL" && "$ROOT/rails/lib/next-version.sh"); }
TODAY=$(date -u +%Y.%m.%d)
eq "the first release of the day is .1" "v$TODAY.1" "$(next_version)"
git -C "$REL" tag "v$TODAY.1"
eq "a second release the same day gets the next number" "v$TODAY.2" "$(next_version)"
git -C "$REL" tag "v$TODAY.9" && git -C "$REL" tag "v$TODAY.10"
eq "the count is numeric, so .10 follows .9" "v$TODAY.11" "$(next_version)"
git -C "$REL" tag "v2000.01.01.40" && git -C "$REL" tag "v$TODAY.99-rc"
eq "another day's tags and other names do not count" "v$TODAY.11" "$(next_version)"

section "isolation"
eq "harness paths are byte for byte unchanged after every keel command above" "$before" "$(snapshot_harness)"
# The check above is only worth something if it can fail: an install pointed
# at a harness path on purpose must change the snapshot.
cp -r "$ROOT" "$T/bad"
# shellcheck disable=SC2016 # the pair is written into install.sh, which expands it
sed -i 's#^PAIRS=(#PAIRS=(\n  "$ROOT/rules/keel.md|$HOME/.claude/CLAUDE.md"#' "$T/bad/install.sh"
"$T/bad/install.sh" >/dev/null
refute "an install that writes a harness path is caught" test "$before" == "$(snapshot_harness)"

section "the switch"
# A machine still on harness, in a HOME of its own: install.sh --global writes
# the very paths the isolation check above guards.
export HOME="$T/switch"
H="$HOME/harness"
mkdir -p "$H/bin" "$H/claude" "$H/treehouse" "$HOME/.claude/jobs" "$HOME/.local/bin" \
  "$HOME/.config/treehouse" "$HOME/.config/treetop"
for tool in harness agent-fanout handoff devproxy; do
  printf '#!/bin/sh\necho "%s $# $*"\n' "$tool" >"$H/bin/$tool"
  chmod +x "$H/bin/$tool"
  ln -s "$H/bin/$tool" "$HOME/.local/bin/$tool"
done
echo "harness rules" >"$H/claude/CLAUDE.md"
ln -s "$H/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
echo "harness job" >"$HOME/.claude/jobs/one"
echo '{"who": "harness"}' >"$HOME/.claude.json"
echo "max_trees = 8" >"$H/treehouse/config.toml"
ln -s "$H/treehouse/config.toml" "$HOME/.config/treehouse/config.toml"
printf '%s\n' 'export EDITOR=vi' '[[ -f ~/harness/shell/harness.zsh ]] && source ~/harness/shell/harness.zsh' >"$HOME/.zshrc"
cat >"$HOME/.config/treetop/config.toml" <<'TOML'
[repos."~/app"]
on_catch_up = ["harness", "provision"]

[claude]
config_dirs = ["~/.keel/claude", "~/.claude"]

[hooks]
on_return = ["harness", "stack", "down"]
TOML
"$ROOT/install.sh" >/dev/null
echo '{"who": "keel"}' >"$HOME/.keel/claude/.claude.json"
# An exclusion of your own, which the switch must keep.
jq '.claudeMdExcludes += ["/srv/other/CLAUDE.md"]' "$HOME/.keel/you/settings.json" >"$T/s" && cat "$T/s" >"$HOME/.keel/you/settings.json"
G() { "$ROOT/install.sh" --global "$@"; }
# Each path the switch can touch, with its link target or content hash.
switch_state() {
  local p
  for p in .claude .claude.json .claude-harness .claude-harness.json .local/bin/harness .local/bin/devproxy \
    .local/bin/agent-fanout .local/bin/handoff .config/treehouse/config.toml .zshrc .config/treetop/config.toml; do
    if [[ -L "$HOME/$p" ]]; then
      echo "$p -> $(readlink "$HOME/$p")"
    elif [[ -f "$HOME/$p" ]]; then
      echo "$p $(sha256sum <"$HOME/$p" | cut -c1-16)"
    elif [[ -d "$HOME/$p" ]]; then
      echo "$p dir $(find "$HOME/$p" | wc -l)"
    else
      echo "$p none"
    fi
  done
}
changed() { diff <(echo "$1") <(echo "$2") | sed -n 's/^> //p' | cut -d' ' -f1 | tr '\n' ' '; }
excludes_home() { jq -e '.claudeMdExcludes | index("/home/*/.claude/CLAUDE.md")' "$HOME/.keel/claude/settings.json"; }
steps() { grep '^step [1-4], '; }

s0=$(switch_state)
out=$(G)
eq "a bare --global changes nothing" "$s0" "$(switch_state)"
out=$(G --check)
refute "--global --check fails before the switch" G --check
eq "and reports each step" "$(printf 'step %s: not done\n' '1, Claude Code' '2, treehouse' '3, shell' '4, treetop')" "$(steps <<<"$out")"

sleep 300 3<"$HOME/.claude/jobs/one" &
held=$!
err=$(G --step 1 2>&1)
refute "step 1 refuses while a process has a file open under ~/.claude" test $? -eq 0
check "naming the process" grep -q "^$held sleep 300" <<<"$err"
eq "and moves nothing" "$s0" "$(switch_state)"
kill "$held" && wait "$held" 2>/dev/null
# Claude Code sessions holding no file open: one on ~/.claude, as harness's
# run, and one on keel's config dir.
env -u CLAUDE_CONFIG_DIR bash -c 'exec -a claude sleep 300' &
idle=$!
CLAUDE_CONFIG_DIR="$HOME/.keel/claude" bash -c 'exec -a claude sleep 300' &
keel_session=$!
sleep 0.2
err=$(G --step 1 2>&1)
refute "step 1 refuses while an idle claude session runs on ~/.claude" test $? -eq 0
check "naming it" grep -q "^$idle claude 300" <<<"$err"
refute "but not a session on keel's config dir" grep -q "^$keel_session " <<<"$err"
eq "and moves nothing" "$s0" "$(switch_state)"
kill "$idle" && wait "$idle" 2>/dev/null

out=$(G --step 1)
eq "step 1 runs once nothing uses ~/.claude, while a keel session runs on" 0 $?
kill "$keel_session" && wait "$keel_session" 2>/dev/null
s1=$(switch_state)
eq "and changes only its own paths" \
  ".claude .claude.json .claude-harness .claude-harness.json .local/bin/harness .local/bin/devproxy .local/bin/agent-fanout .local/bin/handoff " \
  "$(changed "$s0" "$s1")"
eq "~/.claude is a link to keel's config dir" "$HOME/.keel/claude" "$(readlink "$HOME/.claude")"
eq "harness's is kept as ~/.claude-harness" "harness job" "$(cat "$HOME/.claude-harness/jobs/one")"
eq "and its .claude.json as ~/.claude-harness.json" '{"who": "harness"}' "$(cat "$HOME/.claude-harness.json")"
eq "~/.claude.json is a copy of keel's" '{"who": "keel"}' "$(cat "$HOME/.claude.json")"
check "never a link, which Claude Code's save would replace" test ! -L "$HOME/.claude.json"
eq "devproxy is keel's" "$HOME/.keel/current/rails/bin/devproxy" "$(readlink "$HOME/.local/bin/devproxy")"
eq "harness is the shim" "$HOME/.keel/current/rails/bin/harness-shim" "$(readlink "$HOME/.local/bin/harness")"
refute "agent-fanout and handoff are gone" test -e "$HOME/.local/bin/agent-fanout" -o -L "$HOME/.local/bin/handoff"
refute "keel's settings no longer exclude ~/.claude/CLAUDE.md, now keel's own rules" excludes_home
eq "while your own exclusion stays" '["/srv/other/CLAUDE.md"]' "$(jq -c .claudeMdExcludes "$HOME/.keel/claude/settings.json")"
"$ROOT/install.sh" >/dev/null
refute "and a re-run of install.sh leaves it out" excludes_home
check "with --check clean" "$ROOT/install.sh" --check
eq "keel claude no longer sets a config dir" "config=" "$("$HOME/.local/bin/keel" claude | head -1)"
eq "and drops one it inherits" "config=" "$(CLAUDE_CONFIG_DIR="$HOME/.keel/claude" "$HOME/.local/bin/keel" claude | head -1)"
eq "--global --check reports step 1 done and the rest not" \
  "$(printf 'step %s\n' '1, Claude Code: done' '2, treehouse: not done' '3, shell: not done' '4, treetop: not done')" \
  "$(G --check | steps)"
eq "and a bare --global says the same" "$(G --check | steps)" "$(G | steps)"

shim_out=$(cd "$T" && sh -c '"$0" provision "two words"; :' "$HOME/.local/bin/harness")
eq "the shim runs the real harness with its arguments as they were" "harness 2 provision two words" "$shim_out"
when="" caller="" dir="" args=""
IFS=$'\t' read -r when caller dir args <"$HOME/.local/state/keel/harness-calls.log"
check "and logs the time" grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$' <<<"$when"
check "the caller's pid and command line" grep -qE '^[0-9]+ sh -c ' <<<"$caller"
eq "the directory it ran in" "$T" "$dir"
eq "and the arguments" "provision two words" "$args"

undo=$(sed -n '/^To undo step 1/,$s/^  //p' <<<"$out")
# ~/.claude a real directory again: its rm fails, and a mv after it would put
# harness's folder inside it.
rm "$HOME/.claude" && mkdir "$HOME/.claude"
s_dir=$(switch_state)
(eval "$undo") >/dev/null 2>&1
refute "step 1's printed undo fails when ~/.claude is no longer the link" test $? -eq 0
eq "and moves nothing" "$s_dir" "$(switch_state)"
check "and --check says ~/.claude is no longer switched" grep -qx "NOT SWITCHED: $HOME/.claude is not a link to $HOME/.keel/claude" <<<"$(G --step 1 --check)"
rmdir "$HOME/.claude" && ln -s "$HOME/.keel/claude" "$HOME/.claude"
(eval "$undo") >/dev/null 2>&1
eq "step 1's printed undo puts every path back" "$s0" "$(switch_state)"
check "and the exclusion back in keel's settings" excludes_home
eq "and keel claude on keel's config dir again" "config=$HOME/.keel/claude" "$("$HOME/.local/bin/keel" claude | head -1)"
G --step 1 >/dev/null
eq "step 1 runs again after its undo" "$s1" "$(switch_state)"
# Switched with no .claude.json of keel's: the ~/.claude.json a plain claude
# makes later must survive the undo rather than be overwritten by harness's.
(eval "$undo") >/dev/null 2>&1
mv "$HOME/.keel/claude/.claude.json" "$T/keel.claude.json"
out=$(G --step 1)
echo '{"who": "plain claude"}' >"$HOME/.claude.json"
(eval "$(sed -n '/^To undo step 1/,$s/^  //p' <<<"$out")") >/dev/null 2>&1
eq "the undo keeps a ~/.claude.json made after the switch, in keel's config dir" '{"who": "plain claude"}' "$(cat "$HOME/.keel/claude/.claude.json")"
eq "and puts harness's back" '{"who": "harness"}' "$(cat "$HOME/.claude.json")"
mv "$T/keel.claude.json" "$HOME/.keel/claude/.claude.json"
G --step 1 >/dev/null
eq "and step 1 runs again after it" "$s1" "$(switch_state)"

out=$(G --step 2)
eq "step 2 changes only treehouse's config" ".config/treehouse/config.toml " "$(changed "$s1" "$(switch_state)")"
eq "linking keel's" "$HOME/.keel/current/rails/treehouse/config.toml" "$(readlink "$HOME/.config/treehouse/config.toml")"
check "whose post_create runs keel provision" grep -qF "'\"\$HOME/.local/bin/keel\" provision'" "$HOME/.config/treehouse/config.toml"
check "and prints how to point it back at harness's" grep -qF "  ln -sfn $H/treehouse/config.toml $HOME/.config/treehouse/config.toml" <<<"$out"
# A keel from before the switch has none of the files its links go through.
cp -r "$ROOT" "$T/preswitch" && rm -r "$T/preswitch/rails/bin/harness-shim" "$T/preswitch/rails/bin/devproxy" "$T/preswitch/rails/treehouse"
err=$("$HOME/.local/bin/keel" use "$T/preswitch" 2>&1)
refute "keel use refuses a copy that would leave the switch's links dangling" test $? -eq 0
check "naming a link" grep -q "which $HOME/.local/bin/[a-z]* links to through ~/.keel/current" <<<"$err"
eq "and the copy in use stays" "$ROOT" "$(readlink "$HOME/.keel/current")"

s2=$(switch_state)
out3=$(G --step 3)
out4=$(G --step 4)
eq "steps 3 and 4 edit nothing" "$s2" "$(switch_state)"
keel_zsh='[[ -f ~/.keel/current/rails/shell/keel.zsh ]] && source ~/.keel/current/rails/shell/keel.zsh'
eq "step 3 prints ~/.zshrc's harness line and keel's in its place" \
  "$(printf '%s\n' '  line 2: [[ -f ~/harness/shell/harness.zsh ]] && source ~/harness/shell/harness.zsh' "  to:     $keel_zsh")" \
  "$(grep -E '^  (line|to)' <<<"$out3")"
eq "step 4 prints treetop's lines to change: hooks on keel, sessions from ~/.claude alone" \
  "$(printf '%s\n' '  line 2: on_catch_up = ["harness", "provision"]' '  to:     on_catch_up = ["keel", "provision"]' \
    '  line 5: config_dirs = ["~/.keel/claude", "~/.claude"]' '  to:     config_dirs = ["~/.claude"]' \
    '  line 8: on_return = ["harness", "stack", "down"]' '  to:     on_return = ["keel", "stack", "down"]')" \
  "$(grep -E '^  (line|to)' <<<"$out4")"
printf '%s\n' 'export EDITOR=vi' "$keel_zsh" >"$HOME/.zshrc"
sed -i -e 's/"harness"/"keel"/' -e 's/^config_dirs = .*/config_dirs = ["~\/.claude"]/' "$HOME/.config/treetop/config.toml"
check "--global --check passes once the printed lines are changed" G --check

section "a tree leased again"
# ANB-155: a tree handed to a new lease holds no run from the last one, even
# when that lease returned it with its run still going. Driven through real
# treehouse leases under the treehouse config the switch linked, whose
# post_create runs keel provision, in a repository with a pool of its own so
# the second lease can only get the same tree.
make_origin "$T/remotes/lease/app"
make_clone "$T/remotes/lease/app" "$T/work/lease/app"
LA="$T/work/lease/app"
lease() { (cd "$LA" && treehouse get --lease --lease-holder "keel:$1" --branch "$1" 2>/dev/null); }
KL="$HOME/.local/bin/keel"
start_in() { (cd "$1" && "$KL" run start --playbook issue --goal "$2"); }
L1=$(lease feature/first)
start_in "$L1" "The first lease's work." >/dev/null
(cd "$LA" && treehouse return "$L1" >/dev/null 2>&1)
eq "the tree goes back to the pool with its run still listed" "available|active" \
  "$(lease_status "$LA" "$L1")|$("$KL" status --json "$L1" | jq -r '.[0].state')"
L2=$(lease feature/second)
eq "the next lease gets that same tree" "$L1" "$L2"
eq "and keel status lists no run for it" "[]" "$("$KL" status --json "$L2")"
check "so a run starts there" start_in "$L2" "The second lease's work."
eq "the last lease's run is archived as stopped, noted tree leased again" "stopped|tree leased again|The first lease's work." \
  "$(jq -r 'select(.goal | startswith("The first")) | [.state, .note, .goal] | join("|")' "$HOME/.local/state/keel/runs/archive/${L2//[\/.]/-}"/*/status.json)"
(cd "$L2" && "$KL" run stop stopped >/dev/null)

section "the plugin"
# plugin/ is what a marketplace installs, so it must match keel's files, and
# work from Claude Code's cache with nothing of the checkout or ~/.keel/current.
check "plugin/ is built from keel's files as they are now" python3 -I "$ROOT/rails/lib/build-plugin.py" --check
P="$T/cache/keel/0123abcd"
mkdir -p "$(dirname "$P")"
cp -r "$ROOT/plugin" "$P"
PK="$P/bin/keel"
eq "no file Claude reads names an installed keel's commands, agents or paths" "" \
  "$(cd "$P" && grep -rnE '~/\.keel/(claude|method|trust|current)|/keel-[a-z]|keel-(agent|verifier)|/keel:(reflect|pickup|merge|route)' --include='*.md' --include='*.json' .)"
eq "every keel file a plugin file points at is there" "" \
  "$(cd "$P" && grep -rhoE '\$\{CLAUDE_PLUGIN_ROOT\}/[A-Za-z0-9_./-]+' --include='*.md' --include='*.json' . |
    sed -e 's/^[^}]*}.//' -e 's/\.$//' | sort -u | while read -r f; do [[ -e "$f" ]] || echo "$f"; done)"
eq "and nothing of its author's own setup" "" \
  "$(cd "$P" && grep -rniE 'endoox|treetop|co-author|a linear (issue|project)' --include='*.md' .)"
make_origin "$T/remotes/plugged/app"
make_clone "$T/remotes/plugged/app" "$T/work/plugged/app"
PR="$T/work/plugged/app"
(cd "$PR" && "$PK" run start --playbook bug-fix --goal plugged >/dev/null)
eq "a run records its steps from the plugin's own playbooks" "true" \
  "$("$PK" status --json "$PR" | jq '.[0].steps | length > 3')"
(cd "$PR" && "$PK" run stop stopped >/dev/null)
# A config dir with no installed keel in it.
export CLAUDE_CONFIG_DIR="$T/plugin-config"
mkdir -p "$CLAUDE_CONFIG_DIR"
phook() { # phook <hook> <event> [jq object to add] -> what the plugin's hook prints
  jq -n --arg c "$PR" --arg e "$2" --argjson more "${3:-"{}"}" '{hook_event_name: $e, cwd: $c} + $more' | "$PK" hook "$1"
}
added() { jq -r .hookSpecificOutput.additionalContext; }
eq "a session gets the rules, with the plugin's command names" "1" \
  "$(phook rules SessionStart | added | grep -c '^- Write an issue with `/keel:spec`')"
eq "but no router: only the user's /keel:mode starts one" "0|1" \
  "$(phook context SessionStart | added | grep -ciE 'playbook|router')|$(grep -c '^disable-model-invocation: true$' "$P/skills/mode/SKILL.md")"
eq "and its subagents, which may be another plugin's, are told nothing of delegation" "0" \
  "$(phook context SubagentStart | added | grep -ciE 'playbook|delegate')"
for h in rules context; do
  check "the $h hook's context is under the 10,000 characters Claude Code cuts it at" \
    test "$(phook "$h" SessionStart | added | wc -m)" -lt 10000
done
guard() { phook git-guard PreToolUse "$(jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}')"; }
eq "its git-guard refuses a merge on the base" "deny" "$(guard 'git merge feature/x' | jq -r .hookSpecificOutput.permissionDecision)"
eq "and lets a read through" "" "$(guard 'git log --oneline')"
phook handback PostToolUse '{"agent_type":"keel:verifier","agent_id":"p1","tool_input":{"message":"VERDICT: pass"}}'
check "its verifier's verdict is recorded" bash -c "cd '$PR' && '$PK' verdict"
eq "keel update points at /plugin" "keel: the plugin is updated through /plugin, not keel update" "$("$PK" update 2>&1)"
# A contract's done check runs from the Stop hook, where only the plugin's own
# bin/ can supply keel.
printf 'goal: plugged\ndone: test -f plugged && keel version | grep -q plugin\n' >"$T/plugged.md"
(cd "$PR" && "$PK" run start --playbook issue --goal plugged --contract "$T/plugged.md" >/dev/null && touch plugged)
PATH="${PATH//"$HOME/.local/bin:"/}" phook stop Stop >/dev/null
eq "a contract's done check finds the plugin's keel, with none installed" "true" \
  "$("$PK" status --json "$PR" | jq '.[0].done_check.passed')"
(cd "$PR" && rm plugged && "$PK" run stop stopped >/dev/null)
issues_in() { phook context SessionStart | added | grep -o "issues are [a-zA-Z ]*"; }
eq "a repository with no Linear team is told its issues are on GitHub" "issues are on GitHub" "$(issues_in)"
printf 'match = ["*plugged/app*"]\n[linear]\nteam = "PLG"\nkey = "PLUGGED_KEY"\n' >"$HOME/.keel/you/repos/0-plugged.toml"
eq "and one with a team, that they are in Linear" "issues are in Linear" "$(issues_in)"
echo 'match = "not a list"' >"$HOME/.keel/you/repos/0-plugged.toml"
eq "while a broken config claims neither" "" "$(issues_in)"
rm "$HOME/.keel/you/repos/0-plugged.toml"
# Most machines have no treehouse: reviews get a plain worktree, and a stopping
# subagent, which would hand a pool tree back, has none to look for.
bare_path=$(tr : '\n' <<<"$PATH" | while read -r d; do [[ -x "$d/treehouse" ]] || echo "$d"; done | paste -sd:)
bare() { PATH="$bare_path" "$@"; }
refute "treehouse is off the path for these" bare command -v treehouse
check "a verifier stopping records its verdict and exits cleanly" bare phook subagent-stop SubagentStop \
  '{"agent_type":"keel:verifier","agent_id":"p2","last_assistant_message":"VERDICT: pass"}'
PH=$(git -C "$T/remotes/plugged/app" commit-tree "$(git -C "$PR" rev-parse 'HEAD^{tree}')" -p "$(git -C "$PR" rev-parse HEAD)" -m "a PR")
git -C "$T/remotes/plugged/app" update-ref refs/pull/7/head "$PH"
cat >"$T/stubs/gh" <<STUB
#!/usr/bin/env bash
echo '{"number": 7, "isCrossRepository": false, "headRefOid": "$PH"}'
STUB
chmod +x "$T/stubs/gh"
review_7() { cd "$PR" && "$PK" review tree 7 2>/dev/null; }
RT=$(bare review_7)
eq "keel review tree makes a worktree on the PR's head, outside the checkout" "$PH|" \
  "$(git -C "$RT" rev-parse HEAD)|$(git -C "$PR" status --porcelain)"
eq "and reuses it the next time" "$RT" "$(bare review_7)"
rm "$T/stubs/gh"
tree_for() { phook worktree-create WorktreeCreate "{\"name\": \"$1\"}" 2>/dev/null; }
WT=$(bare tree_for feature/plain)
eq "a worktree is a plain one on its branch, off the base, outside the checkout" \
  "feature/plain|$(git -C "$PR" rev-parse origin/main)|" \
  "$(git -C "$WT" branch --show-current)|$(git -C "$WT" rev-parse HEAD)|$(git -C "$PR" status --porcelain)"
eq "and asking for the branch again gives the same one" "$WT" "$(bare tree_for feature/plain)"
remove_tree() { phook worktree-remove WorktreeRemove "{\"worktree_path\": \"$WT\"}" 2>/dev/null; }
touch "$WT/unsaved"
refute "removing it is refused while it holds an uncommitted file" bare remove_tree
check "which is still there" test -f "$WT/unsaved"
rm "$WT/unsaved"
check "and works once it is clean" bare remove_tree
check "which leaves its branch" git -C "$PR" rev-parse --verify --quiet refs/heads/feature/plain
eq "a branch with no worktree gets one again" "feature/plain" "$(git -C "$(bare tree_for feature/plain)" branch --show-current)"
stopped() { # stopped <agent id> <its tree>
  phook subagent-stop SubagentStop "{\"agent_type\": \"Explore\", \"agent_id\": \"$1\", \"cwd\": \"$2\"}" 2>/dev/null
}
A1=$(bare tree_for agent-a1) A2=$(bare tree_for agent-a2)
touch "$A2/unsaved"
bare stopped a1 "$A1"
bare stopped a2 "$A2"
eq "a stopping subagent's empty tree goes, with its branch, and one with work stays" "gone||kept" \
  "$([[ -e "$A1" ]] || echo gone)|$(git -C "$PR" branch --list agent-a1)|$([[ -f "$A2/unsaved" ]] && echo kept)"
LT=$(tree_for feature/pooled)
eq "with treehouse, a worktree is leased from its pool" "keel:feature/pooled" \
  "$(cd "$PR" && treehouse status --json | jq -r --arg p "$LT" '.[] | select(.path == $p).lease_holder')"
unset CLAUDE_CONFIG_DIR
eq "beside an installed keel its hooks do nothing" "" \
  "$(phook rules SessionStart)$(phook context SessionStart)$(guard 'git merge feature/x')"

summary
