# claude-bedrock-test

This is a public sandbox for running [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions) safely. Inference goes through **Amazon Bedrock**, and the job authenticates with GitHub OIDC, so the repository stores no Anthropic API key and no AWS access key.

- `src/inventory/` is a small inventory library that Claude works on.
- [`.github/workflows/claude.yml`](.github/workflows/claude.yml): Claude answers `@claude` mentions in issues and PRs.
- [`.github/workflows/claude-code-review.yml`](.github/workflows/claude-code-review.yml): Claude reviews PRs opened from branches in this repo and posts inline comments.
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs the tests.
- [`docs/aws-bedrock-setup/`](docs/aws-bedrock-setup/) has the AWS side: an OIDC provider, an IAM role, and a Bedrock-only policy, with a script and the plain AWS CLI commands.

Using the Claude API instead of Bedrock? Replace the `configure-aws-credentials` step and `use_bedrock` with `anthropic_api_key: ${{ secrets.ANTHROPIC_API_KEY }}`, or use the action's workload identity federation inputs. See the [official setup guide](https://code.claude.com/docs/en/github-actions).

## Examples

The demo PRs (#1, #2, and #5) were closed on purpose. They contain deliberate bugs so the workflows had something to find. The Dependabot PRs (#3 and #4) were merged.

- [#2](https://github.com/IronCore864/claude-bedrock-test/pull/2) and [#5](https://github.com/IronCore864/claude-bedrock-test/pull/5): the automatic review posts inline comments on real bugs, such as float money math, a silently swallowed exception, and a case-sensitive "case-insensitive" search.
- [#1](https://github.com/IronCore864/claude-bedrock-test/pull/1): an `@claude` mention, answered on Bedrock.
- [#7](https://github.com/IronCore864/claude-bedrock-test/issues/7): with the credential scrub on, Claude can still commit and push, and its permission layer refuses to run `env`.
- [#3](https://github.com/IronCore864/claude-bedrock-test/pull/3) and [#4](https://github.com/IronCore864/claude-bedrock-test/pull/4): Dependabot bumps the SHA-pinned actions, and the review job skips bot PRs.

## What the workflows can reach

| Credential | Where it lives | What it can do | How it's limited |
| - | - | - | - |
| AWS credentials for Bedrock | Not stored. Each run gets them from the OIDC token exchange, and they last 1 hour | Invoke Claude models on Bedrock | IAM trust policy limited to this owner's repos, and a policy that only allows Bedrock invocation |
| Claude GitHub App token | Not stored. Each run gets it from the OIDC token exchange, and it's revoked when the run ends | Contents, issues, and PRs in this repo | Install the app only on selected repos. In the review job, `--disallowedTools` blocks `git commit`/`git push`, because the `permissions:` block doesn't narrow this token (tested) |
| `GITHUB_TOKEN` | Created per job | Whatever each job's `permissions:` block grants | Repo default is read-only, and every workflow declares its permissions |
| `AWS_ROLE_TO_ASSUME` secret | Repository secret | Nothing on its own. It's only the role ARN | n/a |

These workflows have no other secrets. Deployment jobs, if added, belong in separate workflows with their own environment-scoped credentials.

## Security controls in this repo

**Who can trigger a run, and what Claude reads**
- The `@claude` job starts only for comments and issues from `OWNER`, `MEMBER`, or `COLLABORATOR` (`author_association`). On a public repo, a stranger's comment never reaches the AWS role.
- `include_comments_by_actor` passes only the maintainer's and Claude's own comments into the prompt. A trusted trigger doesn't make the rest of the thread trustworthy.
- The review job skips fork PRs and uses `pull_request`, never `pull_request_target`. The action's own `allow_fork_prs` stays at its default, `false`.
- Every outside contributor's workflow run needs approval.

**Short-lived credentials only**
- AWS uses GitHub OIDC and `AssumeRoleWithWebIdentity`, and the Claude GitHub App token is short-lived. The only stored secret is a role ARN.

**Logs**
- `show_full_output` is off, and `ACTIONS_STEP_DEBUG` is not set. Either one would print full tool output, which can include environment variables, into public logs.
- `mask-aws-account-id: true` and `persist-credentials: false` are set.
- `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB: "1"` strips AWS, Anthropic, and GitHub credentials from the environment of the commands Claude runs. A prompt-injected `env` can't print them.

**Supply chain**
- Every action is pinned to a full commit SHA, and Dependabot proposes updates as PRs. The review's plugin marketplace can't be pinned: the action only accepts `.git` URLs without a ref, and a local clone can't use the reserved `claude-plugins-official` name. It comes from the same publisher as the action.
- The repo only allows GitHub-owned actions plus `aws-actions/configure-aws-credentials`, `anthropics/claude-code-action`, and `oven-sh/setup-bun` (which the Claude action uses), and requires SHA pinning.
- `CODEOWNERS` covers `.github/`, `CLAUDE.md`, and `.claude/`. A ruleset on `main` requires a PR and passing CI, and blocks force pushes and deletion.
- On PRs, `claude-code-action` runs only if the workflow file matches the default branch, so a PR can't rewrite the workflow to misuse the credentials.

**Secret leaks**
- GitHub secret scanning and push protection are enabled.

## Run the tests

```bash
python -m pip install pytest
PYTHONPATH=src pytest -q
```

The PRs in this repo contain deliberate bugs. They're there to test the review.
