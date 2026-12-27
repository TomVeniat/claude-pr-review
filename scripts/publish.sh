#!/usr/bin/env bash
# Publishes the review as one comment, updated on each push, and fails unless the review is complete.
# Everything in REVIEW was written by the model: treat it as data.
set -euo pipefail

marker='<!-- claude-pr-review -->'
divider='<!-- last complete review -->'
incomplete='Review incomplete'
verdict=incomplete
summary='Claude did not return a usable review. Open the run below for the log, then re-run the job.'

if [[ "$OUTCOME" == success && -z "$CONCLUSION" ]]; then
  # claude-code-action ends with success, and sets no conclusion, when it decides not to run.
  summary='This commit was not reviewed. Claude skips a pull request that changes the review workflow file itself, until that file is on the default branch, and one that comes from a fork.'
elif [[ "$OUTCOME" == success ]] && jq -es '
    length == 1 and (.[0] |
      (.verdict | IN("clean", "findings", "incomplete"))
      and (.summary | type == "string" and test("\\S")))
  ' <<< "$REVIEW" > /dev/null 2>&1; then
  verdict=$(jq -r '.verdict' <<< "$REVIEW")
  # GitHub refuses a comment over 65,536 characters.
  summary=$(jq -r '.summary[0:30000]' <<< "$REVIEW")
fi
echo "verdict=$verdict" >> "$GITHUB_OUTPUT"

case "$verdict" in
  clean) title='No issues found' ;;
  findings) title='Issues found' ;;
  *) title=$incomplete ;;
esac

run="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
# shellcheck disable=SC2016 # The backticks are Markdown.
body=$(printf '%s\n### Claude review: %s\n\n%s\n\n[Review run](%s) for `%.8s`' \
  "$marker" "$title" "$summary" "$run" "$HEAD_SHA")

# Anyone can write the marker in a comment, so only accept our own.
comments="repos/$GITHUB_REPOSITORY/issues/$PR/comments"
earlier=$(gh api --paginate "$comments?per_page=100" --jq "
  .[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$marker\"))) | {id, body}" |
  jq -s 'last // empty')
id=$(jq -r '.id' <<< "$earlier")

# The next review reads the open issues from this comment, so an incomplete one must not erase them.
if [[ "$verdict" == incomplete && -n "$id" ]]; then
  kept=$(jq -r --arg marker "$marker" --arg divider "$divider" --arg incomplete "$incomplete" '
    .body | if startswith($marker + "\n### Claude review: " + $incomplete + "\n")
      then split($divider)[1:] | join($divider)
      else ltrimstr($marker) end' <<< "$earlier")
  if [[ -n "$kept" ]]; then
    body+=$'\n\n'"$divider${kept:0:32000}"
  fi
fi

if [[ -n "$id" ]]; then
  gh api --silent -X PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$id" -f body="$body"
else
  gh api --silent -X POST "$comments" -f body="$body"
fi

if [[ "$verdict" == incomplete ]]; then
  echo "::error::The review is incomplete. See the comment on the pull request."
  exit 1
fi
