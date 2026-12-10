# GitHub Copilot Instructions for Square360 Shared Pantheon Workflows

This file contains specific instructions for GitHub Copilot when working with this repository's GitHub Actions workflows and Pantheon deployment automation.

## Repository Context

This repository contains reusable GitHub Actions workflows for deploying Drupal sites to Pantheon hosting platform. The main workflows are:

- `reusable-deploy-pantheon.yml` - Deploys to Pantheon environments with semantic release
- `reusable-deploy-multidev.yml` - Deploys PRs to Pantheon multidev environments
- `reusable-semantic-release.yml` - Handles semantic versioning and releases

## Key Technologies & Dependencies

- **GitHub Actions**: Workflow automation platform
- **Pantheon**: Drupal hosting platform with Terminus CLI
- **pantheon-systems/push-to-pantheon** (0.9.5): its `scripts/main.sh` does the Pantheon push, run by our `pantheon-push` composite (see below)
- **Semantic Release**: Automated versioning and changelog generation
- **Terminus**: Pantheon's command-line interface
- **Drush**: Drupal command-line tool

## Workflow Patterns & Conventions

### 1. Reusable Workflow Structure
All workflows follow this pattern:
```yaml
name: Reusable [Workflow Name]
on:
  workflow_call:
    inputs:
      # Required and optional inputs
    secrets:
      # Required secrets
```

### 2. Required Secrets Pattern
Standard secrets across all workflows:
- `PANTHEON_SSH_KEY`: SSH key for Pantheon Git access
- `PANTHEON_MACHINE_TOKEN`: Pantheon API authentication
- Semantic release pushes with a short-lived token from the "Square360 CI" GitHub App (`s360-cicd/github-app-ci` in 1Password), not a personal token

### 3. Input Parameter Conventions
- Use descriptive names with underscores
- Always include `description`, `required`, and `type`
- Provide sensible defaults for optional inputs
- `pantheon_site`: Always required string input
- `slack_channel`: Deprecated and ignored (kept so older callers don't fail; removed in v5). Notifications use the `CLICKUP_CHANNEL_ID` repository variable.

### 4. Environment Variable Patterns
- Use `TERMINUS_MACHINE_TOKEN` for Terminus CLI authentication
- Set shell to `bash` in defaults
- Use `-n` flag for non-interactive Terminus commands

## Pantheon-Specific Guidelines

### 1. pantheon-systems/push-to-pantheon
- We do **not** `uses:` the action (#176): its composite runs `bobheadxi/deployments@v1`, which is unmaintained and Node 20 only. `.github/actions/pantheon-push` downloads upstream's self-contained `scripts/main.sh` at a pinned tag, checks a pinned sha256, and calls its functions in the action's order. The GitHub deployment record is posted by our own `gh api` steps, for DEV only: multidev targets get no deployment, so they create no GitHub environment (#208).
- Bumping upstream: change `UPSTREAM_VERSION` and `UPSTREAM_SHA256` together, re-read upstream's `action.yml` for added or reordered steps, and re-validate the unshallow sed patch.
- Once upstream drops `bobheadxi`, going back to the plain action (exact-version pinned; upstream is pre-1.0) is an option.
- Required parameters: `ssh_key`, `machine_token`, `site`, `target_env`
- Standard settings:
  ```yaml
  git_user_name: ${{ github.event.pull_request.user.login || github.actor }}
  git_user_email: ${{ github.event.pull_request.user.email || format('{0}@users.noreply.github.com', github.actor) }}
  delete_old_environments: false
  clone_content: false
  ```

### 2. Terminus Command Patterns
Standard Drupal deployment commands:
```bash
terminus -n drush ${{ inputs.pantheon_site }}.${{ inputs.target_env }} -- updb -y    # Database updates
terminus -n drush ${{ inputs.pantheon_site }}.${{ inputs.target_env }} -- cim -y     # Config import
terminus -n drush ${{ inputs.pantheon_site }}.${{ inputs.target_env }} -- cr -y      # Cache rebuild
```

### 3. Backup Management
- Check backup age before creating new ones
- Use `--keep-for=30` for backup retention
- Create backups on `live` environment before deployments

## Semantic Release Integration

### 1. Configuration Pattern
Create semantic-release config dynamically if not present:
```yaml
- name: Create semantic-release configuration
  run: |
    cat > package.json << 'EOF'
    {
      "name": "semantic-release-config",
      "private": true,
      "release": {
        "branches": ["master", "main"],
        "plugins": [
          "@semantic-release/commit-analyzer",
          "@semantic-release/release-notes-generator",
          "@semantic-release/changelog",
          "@semantic-release/github",
          [
            "@semantic-release/git",
            {
              "assets": ["CHANGELOG.md"],
              "message": "chore(release): ${nextRelease.version} [skip ci]\n\n${nextRelease.notes}"
            }
          ]
        ]
      }
    }
    EOF
```

### 2. Branch Context Handling
Force semantic-release to run in push context for PR-triggered workflows:
```bash
export GITHUB_EVENT_NAME=push
export GITHUB_REF=refs/heads/${{ github.event.pull_request.base.ref || github.ref_name }}
export GITHUB_HEAD_REF=""
export GITHUB_BASE_REF=""
```

## ClickUp Channel Notifications

### 1. Configuration
Every reusable posts to the client's ClickUp `<Client> [internal]` chat channel, named by the
`CLICKUP_CHANNEL_ID` **repository variable** (e.g. `12b9zb-88811`). A reusable workflow reads the
caller's `vars`, so callers pass nothing. No variable = no notification (a notice, never a failure).
Posting goes through `.github/actions/clickup-notify` (v3 chat API, Markdown body) with the
`op://s360-cicd/clickup/api-token` token, which is the Grimbert Talos CI account.

### 2. Notification Content
- Status headline with `site.env`
- Ticket link (from branch / PR title), PR link, multidev or environment URL on success
- Failed step and error on failure; composer audit, scan and VRT counts where they apply
- Workflow run link

PR and epic multidevs no longer comment on the ticket per build; the channel post links the
ticket instead, and the ClickUp GitHub app shows PRs on the ticket natively. Route-smoke posts
on failure only.

## Code Quality Standards

### 1. YAML Formatting
- Use 2-space indentation
- Always quote string values that could be interpreted as other types
- Use `|` for multi-line strings in run commands
- Group related steps with descriptive names

### 2. Job Dependencies
- Use `needs` for job dependencies
- Use `if: ${{ always() && (needs.job.result == 'success' || needs.job.result == 'skipped') }}` for conditional execution
- Handle both success and skipped states appropriately

### 3. Error Handling
- Use `-y` flags for non-interactive commands
- Include `--no-interaction` and `--quiet` for Terminus commands
- Provide meaningful step names and commit messages

## Security Considerations

### 1. Secret Handling
- Never log or echo secrets
- Use `env:` blocks for secret assignment to commands
- Mark optional secrets appropriately in workflow_call

### 2. Permissions
Set minimal required permissions:
```yaml
permissions:
  deployments: write
  contents: write
  pull-requests: read  # or write for multidev workflows
```

### 3. Checkout Behavior
- Use `fetch-depth: 1` for shallow clones when possible
- Use `ref: ${{ github.event.pull_request.base.ref || github.ref }}` for target branch checkout
- Disable `persist-credentials: false` for semantic release security

## Testing & Debugging

### 1. Workflow Testing
- Test in development branches before merging
- Use `--debug` flag for semantic-release troubleshooting
- Validate YAML syntax before committing

### 2. Common Issues
- Multidev environment naming: use sanitized PR numbers or branch names
- Git user configuration: always set before semantic-release
- Backup timing: check `backup_hours_threshold` logic carefully

## Maintenance Guidelines

### 1. Version Updates
- Pin every third-party action to a full commit SHA with its version as a comment (`uses: actions/checkout@<40-char sha> # v6.1.0`), never a tag: a tag can be re-pointed, and these jobs see the CI secrets. Dependabot (`.github/dependabot.yml`) keeps the pins current. Our own actions and workflows stay on the `@v4` moving tag.
- Test action updates in development before production
- Update documentation when changing versions

### 2. Workflow Versioning
- Tag releases for workflow versions
- Use semantic versioning for workflow releases
- Maintain backward compatibility when possible

### 3. Documentation
- Update README.md when adding new workflows
- Include usage examples for all new inputs
- Document breaking changes in CHANGELOG.md

## Common Patterns for New Workflows

When creating new workflows, follow this template:
```yaml
name: Reusable [Descriptive Name]

on:
  workflow_call:
    inputs:
      pantheon_site:
        description: 'Pantheon site name'
        required: true
        type: string
      # Additional inputs...
    secrets:
      PANTHEON_SSH_KEY:
        required: true
      PANTHEON_MACHINE_TOKEN:
        required: true

defaults:
  run:
    shell: bash

jobs:
  job_name:
    name: [Descriptive Job Name]
    runs-on: ubuntu-latest
    permissions:
      # Minimal required permissions
    steps:
      - uses: actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803 # v6.1.0
      # Additional steps...
```

Remember: These workflows are shared across multiple projects, so changes should be backward-compatible and well-tested.