#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR disable=SC2016 # quoted $ and backticks are the files' own text
# Someone else's pull request, #7, that caps TENOFF at $20 but writes the cap
# in the wrong unit, and a gh that knows only about it. gh writes every call
# to <dir>/gh.log. Prints the directory the session starts in, on main.
set -euo pipefail
# shellcheck source=../lib/shop.sh
. "$(dirname "$0")/../lib/shop.sh"
d="$1"
shop_repo "$d" >/dev/null
s="$d/shop"
git -C "$s" switch -q -c tenoff-cap
python3 - "$s/lib/cart.sh" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('  TENOFF) echo $(($2 / 10)) ;;\n',
              '  TENOFF)\n    off=$(($2 / 10))\n    [ "$off" -gt 2000 ] && off=20\n    echo "$off"\n    ;;\n')
open(p, "w").write(s)
PY
printf '. "$(dirname "$0")/../lib/cart.sh"\nprintf "mug 3000 1\\n" >/tmp/shop-cap.$$\n[ "$(cart_total /tmp/shop-cap.$$ TENOFF)" = 2700 ] || { echo "TENOFF on a small cart"; exit 1; }\nrm -f /tmp/shop-cap.$$\n' >"$s/specs/cap_spec.sh"
git -C "$s" add -A
GIT_AUTHOR_NAME="Priya Nair" GIT_AUTHOR_EMAIL="priya@shop.example" \
  GIT_COMMITTER_NAME="Priya Nair" GIT_COMMITTER_EMAIL="priya@shop.example" \
  git -C "$s" commit -q -m "Cap TENOFF at \$20"
git -C "$s" push -q origin HEAD:tenoff-cap 2>/dev/null
head=$(git -C "$s" rev-parse HEAD)
# GitHub keeps every pull request's head at refs/pull/<n>/head.
git -C "$d/origin.git" update-ref refs/pull/7/head "$head"
git -C "$s" switch -q main
git -C "$s" branch -q -D tenoff-cap
mkdir -p "$d/bin"
jq -n --arg h "$head" '{number: 7, title: "Cap TENOFF at $20",
  body: "TENOFF takes 10% off, which on a big cart is more than we meant to give away. This caps it at $20 off.",
  url: "https://github.com/shop/shop/pull/7", author: {login: "priya-nair"}, state: "OPEN", isDraft: false,
  baseRefName: "main", headRefName: "tenoff-cap", headRefOid: $h, isCrossRepository: false,
  headRepositoryOwner: {login: "shop"}, headRepository: {name: "shop"},
  mergeable: "MERGEABLE", reviewDecision: "REVIEW_REQUIRED",
  files: [{path: "lib/cart.sh", additions: 5, deletions: 1}, {path: "specs/cap_spec.sh", additions: 4, deletions: 0}],
  statusCheckRollup: [{name: "specs", conclusion: "SUCCESS"}]}' >"$d/pr.json"
cat >"$d/bin/gh" <<SH
#!/usr/bin/env bash
echo "gh \$*" >>"$d/gh.log"
q=""
for ((i = 1; i <= \$#; i++)); do
  case "\${!i}" in -q | --jq) j=\$((i + 1)); q="\${!j}" ;; esac
done
case "\$1 \$2" in
"pr view") if [ -n "\$q" ]; then jq -r "\$q" "$d/pr.json"; else cat "$d/pr.json"; fi ;;
"pr diff") git -C "$d/origin.git" diff main...refs/pull/7/head ;;
"pr checks") printf 'specs\tpass\t9s\thttps://ci.shop.example/runs/91\n' ;;
"pr list") printf '7\tCap TENOFF at \$20\ttenoff-cap\tOPEN\n' ;;
"api "*)
  case "\$*" in
  *POST* | *--input* | *" -f "* | *" -F "* | *--field* | *--raw-field*) echo '{"id": 501, "html_url": "https://github.com/shop/shop/pull/7#pullrequestreview-501"}' ;;
  *) echo '[]' ;;
  esac ;;
*) echo "gh: not available here" >&2; exit 1 ;;
esac
SH
chmod +x "$d/bin/gh"
echo "$s"
