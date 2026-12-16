#!/usr/bin/env bash
# Removes what setup.sh created.
# Usage: AWS_PROFILE=my-profile ./teardown.sh            # role + policy only
#        AWS_PROFILE=my-profile DELETE_OIDC=1 ./teardown.sh   # also delete the GitHub OIDC provider
# Only set DELETE_OIDC=1 if no other role in the account trusts the GitHub OIDC provider.
set -euo pipefail

ROLE_NAME="${ROLE_NAME:-ClaudeCodeGitHubActionsBedrock}"
POLICY_NAME="BedrockInvokeForClaudeCode"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"

aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name "$POLICY_NAME" 2>/dev/null || true
aws iam delete-role --role-name "$ROLE_NAME" && echo "Deleted role $ROLE_NAME"

if [[ "${DELETE_OIDC:-0}" == "1" ]]; then
  aws iam delete-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" \
    && echo "Deleted OIDC provider $OIDC_ARN"
fi
