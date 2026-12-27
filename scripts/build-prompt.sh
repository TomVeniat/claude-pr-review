#!/usr/bin/env bash
# Writes the review prompt to the step output `prompt`: prompt.md, the calling repository's rules, then the pull request.
set -euo pipefail

if [[ -z "$PR" ]]; then
  echo "::error::This action only works on pull_request events."
  exit 1
fi

# The rules can hold any text, so the delimiter must not be guessable.
delimiter="prompt-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
{
  echo "prompt<<$delimiter"
  cat "$(dirname "${BASH_SOURCE[0]}")/../prompt.md"
  if [[ -n "${RULES//[[:space:]]/}" ]]; then
    printf '\n## Repository rules\n\nWhere these differ from the instructions above, follow these.\n\n%s\n' "$RULES"
  fi
  printf '\n## Pull request\n\nRepository: %s\nNumber: %s\nHead commit: %s\n' "$GITHUB_REPOSITORY" "$PR" "$HEAD_SHA"
  echo "$delimiter"
} >> "$GITHUB_OUTPUT"
