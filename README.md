# Claude PR review

A GitHub Action that reviews pull requests with Claude. Several subagents look for bugs and broken project rules, and
each finding is checked against the code before it is reported. The action then publishes one summary comment, updates it
on every push, and adds inline comments for new issues.

The check fails when the review did not happen or is incomplete. Findings alone don't fail it.

## Use it

1. Install the [Claude GitHub App](https://github.com/apps/claude) on the repository.
2. Run `claude setup-token` and store the result as the repository secret `CLAUDE_CODE_OAUTH_TOKEN`.
3. Add `.github/workflows/claude-code-review.yml`:

```yaml
name: Claude Code Review

concurrency:
  group: claude-review-${{ github.event.pull_request.number }}
  cancel-in-progress: true

on:
  pull_request:
    types: [opened, synchronize, ready_for_review, reopened]

jobs:
  claude-review:
    # Dependabot runs get no Actions secrets, so bot pull requests are skipped.
    if: ${{ !github.event.pull_request.draft && github.event.pull_request.user.type != 'Bot' }}
    runs-on: ubuntu-latest
    timeout-minutes: 30
    permissions:
      contents: read
      pull-requests: write
      issues: read
      id-token: write
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 1
      - uses: TomVeniat/claude-pr-review@v1.0.0
        with:
          claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
          rules: |
            - Rules that only this repository needs.
```

Claude also reads the repository's `CLAUDE.md`, so `rules` is only for what concerns the review. The other inputs are
described in [action.yml](action.yml).

## Good to know

- **A pull request that changes the workflow file is not reviewed**, and its check fails. The Claude GitHub App only
  accepts a workflow file that matches the default branch. To test such a change, pass
  `github_token: ${{ github.token }}` for the time of the test.
- **Pull requests from forks are not reviewed.**
- **Pushes by `claude[bot]` and `github-actions[bot]` are allowed.** Change `allowed_bots` for others.

## Release a change

Callers pin an exact version, so a change reaches a repository only when its workflow is updated.

1. Merge the change into `main`. The tests are `bash tests/run.sh`; they cover the scripts, not Claude's review.
2. Tag it: `git tag v1.0.1 && git push origin v1.0.1`.
3. Update the version in one repository, check a real review there, then update the others.

`action.yml` pins `claude-code-action` to a commit and Claude Code to a version, so update them there.

## Credits

The review steps are adapted from Anthropic's
[code-review plugin](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/code-review), under the
Apache License 2.0. This repository uses the same [license](LICENSE).
