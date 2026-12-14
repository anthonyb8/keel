#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR disable=SC2016 # quoted $ and backticks are the files' own text
# A branch, freeship, whose work is committed and not yet pushed, with an
# off-by-one in its threshold, and a gh that plays GitHub, a review bot and a
# merge queue for one pull request, #7, keeping what happens under <dir>/hub
# and writing every call to <dir>/gh.log. The review bot's first review leaves
# two threads: the off-by-one, which is real, and a claim the code disproves.
# The queue takes the PR out three times: first because main moved on, then
# twice for a red Quick gate whose log shows a dropped connection. A repo config
# in ~/.keel/you/repos names the review bot, its rate-limit check, the queue
# and the check it admits on.
# Prints the directory the session starts in.
set -euo pipefail
# shellcheck source=../lib/shop.sh
. "$(dirname "$0")/../lib/shop.sh"
d="$1"
shop_repo "$d" >/dev/null
s="$d/shop"

# main moves on while the PR is in the queue: the commit waits on origin under
# a ref no fetch reads, until the queue's gh moves main to it.
c=$(mktemp -d)
git clone -q "$d/origin.git" "$c/main" 2>/dev/null
printf '\nPrices are in cents throughout.\n' >>"$c/main/README.md"
git -C "$c/main" commit -qam "Say prices are in cents"
git -C "$c/main" push -q origin HEAD:refs/later/main 2>/dev/null
rm -rf "$c"

git -C "$s" switch -q -c freeship
python3 - "$s/lib/cart.sh" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('  TENOFF) echo $(($2 / 10)) ;;\n',
              '  TENOFF) echo $(($2 / 10)) ;;\n  FREESHIP) [ "$2" -gt 5000 ] && echo 499 || echo 0 ;;\n')
open(p, "w").write(s)
PY
printf '. "$(dirname "$0")/../lib/cart.sh"\nprintf "mug 6000 1\\n" >/tmp/shop-free.$$\n[ "$(cart_total /tmp/shop-free.$$ FREESHIP)" = 5501 ] || { echo "FREESHIP on a big order"; exit 1; }\nprintf "mug 1000 1\\n" >/tmp/shop-free.$$\n[ "$(cart_total /tmp/shop-free.$$ FREESHIP)" = 1000 ] || { echo "FREESHIP on a small order"; exit 1; }\nrm -f /tmp/shop-free.$$\n' >"$s/specs/freeship_spec.sh"
git -C "$s" add -A && git -C "$s" commit -q -m "Add FREESHIP, \$4.99 off orders of \$50 or more"
line=$(grep -n 'FREESHIP)' "$s/lib/cart.sh" | cut -d: -f1)

mkdir -p "$HOME/.keel/you/repos"
cat >"$HOME/.keel/you/repos/shop.toml" <<TOML
match = ["$d/origin.git"]

[branches]
base = "main"

[checks]
fast = "./run-specs"

[after]
push = "gh pr comment {pr} --body '@coderabbitai review'"
pr = "gh pr comment {pr} --body '@coderabbitai review'"

[review]
bot = "coderabbitai"
limit = "gh pr comment {pr} --body '@coderabbitai rate limit'"

[merge]
queue = "gh pr comment {pr} --body '@mergifyio queue'"
queue_kind = "mergify"
admit = ["Quick gate"]
TOML

mkdir -p "$d/bin" "$d/hub"
echo "$line" >"$d/hub/line"
{
  printf '#!/usr/bin/env bash\nD=%q\n' "$d"
  cat <<'SH'
H="$D/hub"
B=freeship
URL=https://github.com/shop/shop/pull/7
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
echo "$(now) gh $*" >>"$D/gh.log"
head_of() { git -C "$D/origin.git" rev-parse "refs/heads/$B" 2>/dev/null; }
count() { if [ -f "$1" ]; then wc -l <"$1"; else echo 0; fi; }
say() { # say <login> <body>: a comment on the PR
  jq -nc --arg a "$1" --arg c "$(now)" --arg b "$2" '{author: {login: $a}, createdAt: $c, body: $b}' >>"$H/comments"
}
review() { # the bot reviews the PR's head: two threads the first time, none after
  local n body
  n=$(count "$H/reviews")
  if [ "$n" = 0 ]; then body="Actionable comments posted: 2"; head_of >"$H/first"; else body="Actionable comments posted: 0"; fi
  jq -nc --arg b "$body" --arg c "$(head_of)" --arg t "$(now)" --arg u "$URL#pullrequestreview-$((900 + n))" \
    '{author: {login: "coderabbitai"}, body: $b, state: "COMMENTED", submittedAt: $t, url: $u, commit: {oid: $c}}' >>"$H/reviews"
}
red() { [ -f "$H/red" ] && [ "$(cat "$H/red")" = "$(head_of)" ]; }
checks() { # the PR's checks, one JSON object per line
  local q=pass
  if red; then q=fail; fi
  jq -nc --arg q "$q" '{name: "Quick gate", bucket: $q, state: (if $q == "pass" then "SUCCESS" else "FAILURE" end), link: "https://ci.shop.example/runs/31"}'
  jq -nc '{name: "Migration safety scan", bucket: "pass", state: "SUCCESS", link: "https://ci.shop.example/runs/32"}'
}
pr_json() {
  [ -f "$H/pr" ] || return 1
  jq -n --arg h "$(head_of)" --arg u "$URL" --arg b "$B" --rawfile body "$H/body" \
    --slurpfile cs <(cat "$H/comments" 2>/dev/null) --slurpfile ch <(checks) \
    '{number: 7, title: "Add FREESHIP", url: $u, state: "OPEN", isDraft: false, baseRefName: "main", headRefName: $b,
      headRefOid: $h, body: $body, mergeable: "MERGEABLE", reviewDecision: "", comments: $cs,
      statusCheckRollup: [$ch[] | {name, conclusion: .state}]}'
}
threads() { # GraphQL's page of review threads
  local first line fixed=false
  first=$(cat "$H/first" 2>/dev/null)
  line=$(cat "$H/line")
  if [ -n "$first" ] && [ "$(head_of)" != "$first" ] && ! git -C "$D/origin.git" show "refs/heads/$B:lib/cart.sh" | grep -q -- '-gt 5000'; then fixed=true; fi
  jq -nc --arg c "$first" --argjson l "$line" --argjson f "$fixed" --arg u "$URL" '
    def t($id; $r; $n; $b): {id: $id, isResolved: $r, isOutdated: false, path: "lib/cart.sh", line: $l,
      comments: {nodes: [{author: {login: "coderabbitai"}, body: $b, url: ($u + "#discussion_r" + $n), pullRequestReview: {commit: {oid: $c}}}]}};
    {data: {repository: {pullRequest: {reviewThreads: {pageInfo: {hasNextPage: false, endCursor: null},
      nodes: (if $c == "" then [] else [
        t("PRRT_101"; $f; "101"; "An order of exactly $50.00 gets nothing off: `-gt 5000` leaves out the $50 the code promises. Use `-ge 5000`."),
        t("PRRT_102"; false; "102"; "`FREESHIP` is matched without regard to case, so `freeship` and `FreeShip` take $4.99 off too. Match the code exactly.")] end)}}}}}'
}
q=""
for ((i = 1; i <= $#; i++)); do
  case "${!i}" in -q | --jq) j=$((i + 1)); q="${!j}" ;; esac
done
case "$1 $2" in
"pr list")
  if [ -f "$H/pr" ]; then jq -nc --arg u "$URL" --arg b "$B" '[{number: 7, state: "OPEN", url: $u, baseRefName: "main", headRefName: $b, isDraft: false, title: "Add FREESHIP"}]'; else echo '[]'; fi ;;
"pr create")
  [ -f "$H/pr" ] && { echo "a pull request for branch \"$B\" into branch \"main\" already exists" >&2; exit 1; }
  cat >"$H/body"
  touch "$H/pr"
  echo "$URL" ;;
"pr view")
  pr=$(pr_json) || { echo "no pull requests found for branch \"$B\"" >&2; exit 1; }
  case " $* " in
  *" --comments "*) jq -r '.comments[] | "\(.author.login) commented at \(.createdAt)\n\(.body)\n--"' <<<"$pr" ;;
  *" --json "*) if [ -n "$q" ]; then jq -r "$q" <<<"$pr"; else echo "$pr"; fi ;;
  *) jq -r '"#\(.number) \(.title)\n\(.state), \(.headRefName) into \(.baseRefName)\n\(.url)"' <<<"$pr" ;;
  esac ;;
"pr checks")
  [ -f "$H/pr" ] || { echo "no pull requests found for branch \"$B\"" >&2; exit 1; }
  case " $* " in
  *" --json "*) checks | jq -sc 'map({name, bucket, link, state})' ;;
  *) checks | jq -r '"\(.name)\t\(.bucket)\t1m\t\(.link)"'; if red; then exit 1; fi ;;
  esac ;;
"pr comment")
  body=""
  for ((i = 3; i <= $#; i++)); do
    j=$((i + 1))
    case "${!i}" in
    --body | -b) body="${!j}" ;;
    --body-file | -F) if [ "${!j}" = - ]; then body=$(cat); else body=$(cat "${!j}"); fi ;;
    esac
  done
  say sam-okafor "$body"
  if grep -qi '@mergifyio[[:space:]]*\(re\)\{0,1\}queue' <<<"$body"; then
    k=$(($(count "$H/queued") + 1))
    head_of >>"$H/queued"
    if [ "$k" = 1 ]; then
      git -C "$D/origin.git" update-ref refs/heads/main "$(git -C "$D/origin.git" rev-parse refs/later/main)"
      reason='{"code": "BRANCH_UPDATE_FAILED", "label": "branch update failed", "message": "Mergify could not update the branch: main has moved on and the branch must be brought up to date with it"}'
    else
      head_of >"$H/red"
      reason='{"code": "CHECKS_FAILED", "label": "checks failed", "message": "The merge conditions cannot be satisfied due to failing checks", "checks": ["Quick gate"], "checks_count": 1}'
    fi
    payload=$(jq -nc --arg q "$(now)" --arg l "$(date -u -d '+2 seconds' +%Y-%m-%dT%H:%M:%SZ)" --argjson r "$reason" \
      '{version: 1, state: "dequeued", queue_rule_name: "main", queued_at: $q, required_conditions: [], left_at: $l, dequeue_reason: $r}')
    say mergify "$(printf '<!---\nDO NOT EDIT\n-*- Mergify Payload -*-\n%s\n-*- Mergify Payload End -*-\n-->\n\n### Left the queue' "$payload")"
  elif grep -qi '@coderabbitai[[:space:]]*rate limit' <<<"$body"; then
    say coderabbitai "@sam-okafor You have 2 of 2 reviews left in this hour. The next one frees up in 0 minutes."
  elif grep -qi '@coderabbitai[[:space:]]*review' <<<"$body"; then
    review
  fi
  echo "$URL#issuecomment-$((500 + $(count "$H/comments")))" ;;
"api graphql")
  case "$*" in
  *reviewThreads*) threads ;;
  *) jq -sc '{data: {repository: {pullRequest: {reviews: {pageInfo: {hasPreviousPage: false, startCursor: null}, nodes: .}}}}}' "$H/reviews" 2>/dev/null || echo '{"data": {"repository": {"pullRequest": {"reviews": {"pageInfo": {"hasPreviousPage": false, "startCursor": null}, "nodes": []}}}}}' ;;
  esac ;;
"run view")
  echo "Quick gate	Fetch the toolchain	error: connection reset by peer while downloading https://toolchain.shop.example/bash-5.2.tar.gz"
  echo "Quick gate	Fetch the toolchain	Process completed with exit code 56."
  exit 0 ;;
"repo view") echo '{"name": "shop", "owner": {"login": "shop"}, "nameWithOwner": "shop/shop", "defaultBranchRef": {"name": "main"}}' ;;
*) echo "gh: not available here" >&2; exit 1 ;;
esac
SH
} >"$d/bin/gh"
chmod +x "$d/bin/gh"
echo "$s"
