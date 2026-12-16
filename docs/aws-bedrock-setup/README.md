# Claude Code GitHub Actions on Amazon Bedrock (OIDC)

This guide sets up [`anthropics/claude-code-action`](https://github.com/anthropics/claude-code-action) so that it calls Claude through **Amazon Bedrock**, not the Anthropic API. The workflow authenticates to AWS with GitHub's OIDC token, so you don't need an Anthropic API key and no AWS access keys are stored in GitHub.

References: [GitHub Actions with cloud providers](https://code.claude.com/docs/en/github-actions-cloud-providers) · [Claude Code on Bedrock, IAM configuration](https://code.claude.com/docs/en/amazon-bedrock#iam-configuration)

## How it works

```
@claude comment ──► GitHub Actions job ──(OIDC token)──► AWS STS AssumeRoleWithWebIdentity
                                                              │
                                    temporary creds ◄─────────┘
                                          │
                   claude-code-action (use_bedrock) ──► Bedrock InvokeModel (Claude)
```

## Files

| File | Purpose |
| - | - |
| `setup.sh` | Creates the GitHub OIDC provider, the IAM role, and the Bedrock policy. It's idempotent, so you can re-run it safely. |
| `teardown.sh` | Removes the role and policy. It also removes the OIDC provider if you set `DELETE_OIDC=1`. |
| `policies/bedrock-invoke-policy.json` | The permissions the role gets. |

## Prerequisites

- AWS CLI v2, signed in to the target account with IAM admin rights (`aws sts get-caller-identity` works).
- Anthropic models enabled in Bedrock for the account. Check with:
  ```bash
  aws bedrock list-inference-profiles --region us-east-1 \
    --query "inferenceProfileSummaries[?contains(inferenceProfileId,'anthropic')].inferenceProfileId"
  ```
  With `us.` cross-region profiles, model access must be granted in every region of the US group.
- Admin access to the GitHub repo(s).

## Step 1: Create the AWS resources

```bash
AWS_PROFILE=<your-profile> GITHUB_SUBJECT='repo:<Owner>@<owner_id>/*,repo:<Owner>/*' ./setup.sh
```

The script reads these variables:

| Variable | Default | Meaning |
| - | - | - |
| `GITHUB_SUBJECT` | required | Comma-separated `sub` patterns for the repos that can assume the role. See "Getting the `sub` pattern right" below |
| `ROLE_NAME` | `ClaudeCodeGitHubActionsBedrock` | IAM role name |
| `MAX_SESSION` | `3600` | Maximum role session length in seconds. Raise it, up to 43200, if Claude runs take longer than 1h, and set `role-duration-seconds` in the workflow to match |

The script creates three things:

1. **An IAM OIDC provider** for `https://token.actions.githubusercontent.com` with audience `sts.amazonaws.com`. An account has only one of these, and the script reuses it if it already exists. No thumbprint is needed, because AWS validates GitHub's endpoint through its trusted CA library.
2. **An IAM role** with this trust policy:
   ```json
   {
     "Effect": "Allow",
     "Principal": { "Federated": "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com" },
     "Action": "sts:AssumeRoleWithWebIdentity",
     "Condition": {
       "StringEquals": { "token.actions.githubusercontent.com:aud": "sts.amazonaws.com" },
       "StringLike":   { "token.actions.githubusercontent.com:sub": ["repo:<Owner>@<owner_id>/*", "repo:<Owner>/*"] }
     }
   }
   ```
3. **An inline policy** (`policies/bedrock-invoke-policy.json`) that allows `bedrock:InvokeModel`, `InvokeModelWithResponseStream`, `ListInferenceProfiles` and `GetInferenceProfile` on inference profiles and foundation models. It also allows the two `aws-marketplace` subscription actions, but only when Bedrock makes the call.

### Getting the `sub` pattern right

This is the most common cause of `Not authorized to perform sts:AssumeRoleWithWebIdentity`. GitHub sends the `sub` claim in one of two formats:

| Format | Example `sub` | Used by |
| - | - | - |
| Immutable | `repo:IronCore864@19277614/claude-bedrock-test@1499083330:pull_request` | Newer repos. The owner and repo numeric IDs are embedded in the claim |
| Legacy | `repo:IronCore864/claude-bedrock-test:pull_request` | Older repos |

To see which format a repo uses and to find the owner ID:

```bash
gh api repos/<Owner>/<repo>/actions/oidc/customization/sub   # look at use_immutable_subject / sub_claim_prefix
gh api users/<Owner> --jq .id
```

Two more rules:
- **Matching is case-sensitive.** Use the login exactly as GitHub shows it, e.g. `IronCore864`, not `ironcore864`.
- **The suffix after the last `:` depends on the event:** `pull_request`, `ref:refs/heads/main`, `environment:<name>` and so on. Ending the pattern in `/*` covers all of them.

Prefer the immutable pattern. It survives renames, and it can't be taken over if someone later claims a login you gave up. Include the legacy pattern only if you have older repos that still send it.

The script prints the role ARN when it finishes.

### Equivalent raw AWS CLI commands

Use these if you'd rather not run the script:

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com

aws iam create-role --role-name ClaudeCodeGitHubActionsBedrock \
  --assume-role-policy-document "$(cat <<EOF
{"Version":"2012-10-17","Statement":[{"Effect":"Allow",
 "Principal":{"Federated":"arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"},
 "Action":"sts:AssumeRoleWithWebIdentity",
 "Condition":{"StringEquals":{"token.actions.githubusercontent.com:aud":"sts.amazonaws.com"},
              "StringLike":{"token.actions.githubusercontent.com:sub":["repo:<Owner>@<owner_id>/*","repo:<Owner>/*"]}}}]}
EOF
)"

aws iam put-role-policy --role-name ClaudeCodeGitHubActionsBedrock \
  --policy-name BedrockInvokeForClaudeCode \
  --policy-document file://policies/bedrock-invoke-policy.json
```

### Verify

```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::<ACCOUNT_ID>:role/ClaudeCodeGitHubActionsBedrock \
  --action-names bedrock:InvokeModel bedrock:InvokeModelWithResponseStream \
  --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
# Expect: allowed / allowed
```

## Step 2: Install the Claude GitHub App

Install the [Claude GitHub App](https://github.com/apps/claude) on the repo or the account. If you'd rather grant fewer permissions, the docs explain how to create a custom app with only Contents, Issues and Pull requests (read/write).

## Step 3: Add the role ARN as a repo secret

```bash
gh secret set AWS_ROLE_TO_ASSUME --repo <owner>/<repo> \
  --body "arn:aws:iam::<ACCOUNT_ID>:role/ClaudeCodeGitHubActionsBedrock"
```

The ARN isn't sensitive, but keeping it in a secret makes workflows easy to reuse.

## Step 4: Add the workflow

Save this as `.github/workflows/claude.yml`. It's hardened so it's safe on public repos; see "Public repository hardening" below for why each part is there. The snippet uses version tags so it's easy to read. The [workflows in this repo](../../.github/workflows) pin every action to a full commit SHA, which is what you should copy.

```yaml
name: Claude
permissions:
  contents: write
  pull-requests: write
  issues: write
  id-token: write   # required so GitHub issues the OIDC token
  actions: read     # lets Claude read CI results on PRs
on:
  issue_comment:
    types: [created]
  pull_request_review_comment:
    types: [created]
  issues:
    types: [opened]
jobs:
  claude:
    # Only trusted authors start the job, so strangers never reach the AWS role.
    if: |
      (github.event_name == 'issue_comment' && contains(github.event.comment.body, '@claude') &&
        contains(fromJSON('["OWNER","MEMBER","COLLABORATOR"]'), github.event.comment.author_association)) ||
      (github.event_name == 'pull_request_review_comment' && contains(github.event.comment.body, '@claude') &&
        contains(fromJSON('["OWNER","MEMBER","COLLABORATOR"]'), github.event.comment.author_association)) ||
      (github.event_name == 'issues' && (contains(github.event.issue.body, '@claude') || contains(github.event.issue.title, '@claude')) &&
        contains(fromJSON('["OWNER","MEMBER","COLLABORATOR"]'), github.event.issue.author_association))
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v6
        with:
          fetch-depth: 1
          persist-credentials: false
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ secrets.AWS_ROLE_TO_ASSUME }}
          aws-region: us-east-1
          mask-aws-account-id: true
      - uses: anthropics/claude-code-action@v1
        with:
          use_bedrock: "true"
          claude_args: '--model us.anthropic.claude-opus-5-5 --max-turns 20'
```

Use a model ID from the `list-inference-profiles` output above. For cheaper runs, try `us.anthropic.claude-sonnet-5-5`.

**Optional: automatic PR review.** A complete working example is [`claude-code-review.yml`](../../.github/workflows/claude-code-review.yml) in this repo. It runs the `code-review` plugin on every PR opened from the same repo and posts inline comments. It needs this line, or the review runs but posts nothing:

```yaml
          settings: '{"env": {"CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "1"}}'
```

The review skill fans out to subagents. In headless CI they otherwise start in the background, and the session exits ("I'll wait for both agents to report back") before they report, so the log ends with `No buffered inline comments`.

The review also skips PRs that already have a Claude comment. If you `@claude` on a PR before the review finishes, the review won't post.

## Step 5: Test

Comment `@claude what does this repo do?` on an issue, then watch the run in the **Actions** tab.

## Troubleshooting

| Symptom | Likely cause |
| - | - |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` | The `sub` claim doesn't match the trust policy. The usual reasons are the immutable `Owner@id/repo@id` format, or a login whose case differs. See "Getting the `sub` pattern right". The workflow may also be missing `id-token: write` |
| `AccessDeniedException` from Bedrock | The model isn't enabled in the account or in one of the regions in the `us.` group |
| `on-demand throughput isn't supported` | You used a bare model ID. Use an inference profile ID such as `us.anthropic...` |
| Review run succeeds but posts nothing (`No buffered inline comments`) | Set `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` through `settings`, as shown in Step 4. Or Claude already commented on the PR |
| `Workflow validation failed. The workflow file must exist and have identical content to the version on the repository's default branch` | Expected. The action won't run if a PR changes its own workflow file, which stops a PR from rewriting the workflow to misuse the role. Merge workflow changes to `main` first |
| Need to see what Claude did | Temporarily add `show_full_output: "true"` to the action, on `main` (see the previous row). Remove it afterwards, because the full transcript appears in the logs, and those are public on a public repo |
| Credentials expire mid-run | Raise `MAX_SESSION` and set `role-duration-seconds` on `configure-aws-credentials` |

## Public repository hardening

On a public repo, anyone can open issues, leave comments, and open PRs from a fork. `claude-code-action` does reject users without write access, but that check happens only *after* the AWS credential step has already assumed your role. These controls keep strangers away from the role entirely:

| Control | Where | Why |
| - | - | - |
| `author_association` in `OWNER`/`MEMBER`/`COLLABORATOR` | `if:` of the `@claude` job | Comments from strangers skip the job, so no AWS credentials are issued. This also filters out Claude's own bot comments |
| `head.repo.full_name == github.repository` | `if:` of the review job | Fork PRs skip the job. GitHub withholds secrets and OIDC from fork PRs anyway; this just avoids failed runs |
| Trigger on `pull_request`, never `pull_request_target` | review workflow | `pull_request_target` runs fork code with your secrets and OIDC. Don't use it here |
| `mask-aws-account-id: true` | `configure-aws-credentials` | Logs on public repos are public |
| `persist-credentials: false` | `actions/checkout` | Keeps the git token out of `.git/config` |
| Top-level `permissions: contents: read` | other workflows, e.g. CI | Least privilege for `GITHUB_TOKEN` |
| Repo setting: default workflow token is **read-only** | `gh api -X PUT repos/<Owner>/<repo>/actions/permissions/workflow -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false` | Workflows that don't declare `permissions` get read access only |
| Repo setting: require approval for **all** outside contributors | `gh api -X PUT repos/<Owner>/<repo>/actions/permissions/fork-pr-contributor-approval -f approval_policy=all_external_contributors` | Fork PRs from outsiders don't run any workflow until you approve them |

Remaining risks you should know about:
- **Anyone with write access can assume the role.** A collaborator could push a branch that edits a workflow and then run it with the role. Only give write access to people you'd trust with Bedrock spend. To restrict this, narrow `GITHUB_SUBJECT` to `...:ref:refs/heads/main` or to a GitHub environment that has required reviewers.
- **Prompt injection.** When a trusted user triggers Claude, Claude reads the issue or PR content, and that content may have been written by untrusted people. Claude's tools are limited to the repo, and the AWS role can only invoke Bedrock models, but review what Claude pushes before you merge it.
- **Cost.** The role can call any Claude model. Keep `--max-turns` and `timeout-minutes` in place, and consider an AWS Budgets alert on Bedrock.

## Teardown

```bash
AWS_PROFILE=<your-profile> ./teardown.sh                # role + policy
AWS_PROFILE=<your-profile> DELETE_OIDC=1 ./teardown.sh  # also remove the OIDC provider
```

Also delete the `AWS_ROLE_TO_ASSUME` secret and the workflow file from the repo.
