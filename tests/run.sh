#!/usr/bin/env bash
# Runs both scripts with a stub `gh` that records its calls. Usage: bash tests/run.sh
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

mkdir "$tmp/bin"
cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
if [[ " $* " == *" --paginate "* ]]; then
  # Run the script's own filter on the fake comments, like gh does.
  while [[ $# -gt 0 && "$1" != --jq ]]; do shift; done
  jq -r "$2" "$COMMENTS"
  exit
fi
[[ -z "${GH_FAILS:-}" ]] || exit 1
printf '%s\n' "$@" > "$CALL"
STUB
chmod +x "$tmp/bin/gh"

export PATH="$tmp/bin:$PATH" COMMENTS="$tmp/comments.json" CALL="$tmp/call" GITHUB_OUTPUT="$tmp/output"
export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=7 PR=5 HEAD_SHA=0123456789abcdef

# check NAME EXPECTED_EXIT [EXPECTED_TEXT_IN_CALL]: runs publish.sh with the current OUTCOME, CONCLUSION and REVIEW.
check() {
  : > "$GITHUB_OUTPUT"; : > "$CALL"
  bash "$root/scripts/publish.sh" > "$tmp/log" 2>&1
  local code=$?
  if [[ $code -eq $2 ]] && { [[ $# -lt 3 ]] || grep -qF -- "$3" "$CALL"; }; then
    echo "ok   $1"
  else
    echo "FAIL $1 (exit $code)"; cat "$tmp/log" "$CALL"; failures=$((failures + 1))
  fi
}

echo '[]' > "$COMMENTS"
export OUTCOME=success CONCLUSION=success
REVIEW='{"verdict":"clean","summary":"Read it all."}' check 'clean passes' 0 'No issues found'
REVIEW='{"verdict":"findings","summary":"One bug."}' check 'findings pass' 0 'Issues found'
REVIEW='{"verdict":"incomplete","summary":"gh failed."}' check 'incomplete fails' 1 'gh failed.'
REVIEW='' check 'missing output fails' 1 'Review incomplete'
REVIEW='not json' check 'malformed output fails' 1 'Review incomplete'
REVIEW='{"verdict":"great","summary":"x"}' check 'unknown verdict fails' 1 'Review incomplete'
REVIEW='{"verdict":"clean","summary":"  "}' check 'blank summary fails' 1 'Review incomplete'
REVIEW='{"verdict":"clean","summary":"a"}{"verdict":"clean","summary":"b"}' check 'two results fail' 1 'Review incomplete'
# shellcheck disable=SC2016 # The summary must reach the comment unexpanded.
REVIEW='{"verdict":"findings","summary":"$(id) `id` %s \\n"}' check 'summary is not expanded' 0 '$(id) `id` %s \n'
OUTCOME=failure CONCLUSION=failure REVIEW='{"verdict":"clean","summary":"x"}' check 'failed run fails' 1 'Review incomplete'
OUTCOME=success CONCLUSION='' REVIEW='' check 'skipped run says why' 1 'was not reviewed'

export REVIEW='{"verdict":"clean","summary":"x"}'
check 'first review creates a comment' 0 'POST'
GH_FAILS=1 check 'failed publication fails' 1
cat > "$COMMENTS" <<'JSON'
[{"id":1,"user":{"login":"someone"},"body":"<!-- claude-pr-review --> fake"},
  {"id":2,"user":{"login":"github-actions[bot]"},"body":"<!-- claude-pr-review -->\nold"},
  {"id":3,"user":{"login":"github-actions[bot]"},"body":"other"}]
JSON
check 'later review updates our own comment' 0 'issues/comments/2'
REVIEW='' check 'incomplete review keeps the earlier one' 1 'old'
cat > "$COMMENTS" <<'JSON'
[{"id":2,"user":{"login":"github-actions[bot]"},"body":"<!-- claude-pr-review -->\n### Claude review: Review incomplete\n\nfailure 1\n\n<!-- last complete review -->\nold"}]
JSON
REVIEW='' check 'a second incomplete review still keeps it' 1 'old'
if grep -qF 'failure 1' "$CALL"; then echo 'FAIL earlier failure was kept'; failures=$((failures + 1)); fi
cat > "$COMMENTS" <<'JSON'
[{"id":2,"user":{"login":"github-actions[bot]"},"body":"<!-- claude-pr-review -->\n### Claude review: Issues found\n\nold quotes <!-- last complete review --> and\n### Claude review: Review incomplete\n"}]
JSON
REVIEW='' check 'a review that quotes the markers is kept whole' 1 'old quotes'
check 'complete review replaces it' 0 'No issues found'
if grep -qF 'old' "$CALL"; then echo 'FAIL replaced review was kept'; failures=$((failures + 1)); fi

: > "$GITHUB_OUTPUT"
RULES=$'Check "quotes" and $HOME.\nEOF' bash "$root/scripts/build-prompt.sh"
# shellcheck disable=SC2016 # The rules must reach the prompt unexpanded.
if grep -qF 'Check "quotes" and $HOME.' "$GITHUB_OUTPUT" && grep -qF 'Number: 5' "$GITHUB_OUTPUT" &&
  [[ "prompt<<$(tail -n 1 "$GITHUB_OUTPUT")" == "$(head -n 1 "$GITHUB_OUTPUT")" ]]; then
  echo 'ok   prompt holds the rules and the pull request'
else
  echo 'FAIL prompt'; failures=$((failures + 1))
fi

[[ $failures -eq 0 ]]
