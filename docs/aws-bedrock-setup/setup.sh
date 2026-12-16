#!/usr/bin/env bash
# Sets up AWS so GitHub Actions (anthropics/claude-code-action) can call Claude on
# Amazon Bedrock with GitHub OIDC: no long-lived AWS keys stored in GitHub.
#
# Creates (idempotently):
#   1. IAM OIDC identity provider for token.actions.githubusercontent.com
#   2. IAM role trusted by that provider, scoped to GITHUB_SUBJECT
#   3. Inline policy on the role allowing Bedrock model invocation
#
# Usage:
#   AWS_PROFILE=my-profile GITHUB_SUBJECT='repo:MyOrg@12345/*' ./setup.sh
#
# Variables (env):
#   AWS_PROFILE      AWS CLI profile to use                (required by you)
#   GITHUB_SUBJECT   Comma-separated OIDC "sub" patterns allowed to assume the role.
#                    Required. GitHub sends one of two sub formats:
#                      repo:OWNER@OWNER_ID/*   immutable format (owner/repo IDs embedded;
#                                              newer repos use this, survives renames)
#                      repo:OWNER/*            legacy name-only format (older repos)
#                    Narrow it to one repo with repo:OWNER@OWNER_ID/REPO@REPO_ID:*
#                    Check a repo's format: gh api repos/OWNER/REPO/actions/oidc/customization/sub
#                    Get owner id:          gh api users/OWNER --jq .id
#                    Patterns are case-sensitive and must match the owner's exact login case.
#   ROLE_NAME        IAM role name                         (default: ClaudeCodeGitHubActionsBedrock)
#   MAX_SESSION      Role max session duration, seconds    (default: 3600)
set -euo pipefail

: "${GITHUB_SUBJECT:?Set GITHUB_SUBJECT, e.g. repo:MyOrg@12345/* (see header)}"
# Turn "a,b" into a JSON array: ["a","b"]
SUB_JSON="[$(echo "$GITHUB_SUBJECT" | sed 's/[^,][^,]*/"&"/g')]"
ROLE_NAME="${ROLE_NAME:-ClaudeCodeGitHubActionsBedrock}"
POLICY_NAME="BedrockInvokeForClaudeCode"
MAX_SESSION="${MAX_SESSION:-3600}"
OIDC_HOST="token.actions.githubusercontent.com"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${OIDC_HOST}"
echo "Account: ${ACCOUNT_ID}  Subject: ${GITHUB_SUBJECT}  Role: ${ROLE_NAME}"

# 1. OIDC provider (one per account; reuse if it exists).
#    No thumbprint needed: AWS validates GitHub's OIDC endpoint via its trusted CA library.
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  echo "[1/3] OIDC provider exists: $OIDC_ARN"
  aws iam add-client-id-to-open-id-connect-provider \
    --open-id-connect-provider-arn "$OIDC_ARN" --client-id sts.amazonaws.com 2>/dev/null || true
else
  aws iam create-open-id-connect-provider \
    --url "https://${OIDC_HOST}" \
    --client-id-list sts.amazonaws.com \
    --tags Key=purpose,Value=github-actions-oidc >/dev/null
  echo "[1/3] Created OIDC provider: $OIDC_ARN"
fi

# 2. Role with trust policy limited to the GitHub subject.
TRUST_POLICY="$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "Federated": "${OIDC_ARN}" },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": { "${OIDC_HOST}:aud": "sts.amazonaws.com" },
        "StringLike":   { "${OIDC_HOST}:sub": ${SUB_JSON} }
      }
    }
  ]
}
EOF
)"

if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROLE_NAME" --policy-document "$TRUST_POLICY"
  aws iam update-role --role-name "$ROLE_NAME" --max-session-duration "$MAX_SESSION"
  echo "[2/3] Role exists, trust policy updated: $ROLE_NAME"
else
  aws iam create-role \
    --role-name "$ROLE_NAME" \
    --description "GitHub Actions (claude-code-action) -> Amazon Bedrock via OIDC" \
    --assume-role-policy-document "$TRUST_POLICY" \
    --max-session-duration "$MAX_SESSION" \
    --tags Key=purpose,Value=claude-code-github-actions >/dev/null
  echo "[2/3] Created role: $ROLE_NAME"
fi

# 3. Bedrock invocation permissions (inline policy; re-running overwrites it).
aws iam put-role-policy \
  --role-name "$ROLE_NAME" \
  --policy-name "$POLICY_NAME" \
  --policy-document "file://${SCRIPT_DIR}/policies/bedrock-invoke-policy.json"
echo "[3/3] Attached inline policy: $POLICY_NAME"

ROLE_ARN="$(aws iam get-role --role-name "$ROLE_NAME" --query Role.Arn --output text)"
echo
echo "Done. Add this as GitHub secret AWS_ROLE_TO_ASSUME:"
echo "  $ROLE_ARN"
