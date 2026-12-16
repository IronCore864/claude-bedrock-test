# claude-bedrock-test

Sandbox repo for testing [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions) running on **Amazon Bedrock** through GitHub OIDC.

- `src/inventory/`: a small inventory library used as test material
- `.github/workflows/claude.yml`: Claude replies to `@claude` mentions in issues and PRs
- `.github/workflows/claude-code-review.yml`: Claude reviews every PR automatically
- `.github/workflows/ci.yml`: runs the tests

```bash
python -m pip install pytest
PYTHONPATH=src pytest -q
```
