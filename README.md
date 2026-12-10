# Square360 Shared Workflows

Reusable GitHub Actions workflows and composite actions for Square360's Pantheon-hosted Drupal sites. Client repos do not call these directly: the `square360/pantheon-github-workflows` Composer plugin installs two thin callers (`deploy-to-dev.yml`, `deploy-multidev.yml`) that reference the reusables below at the `v4` moving major tag.

## Reusable workflows (`.github/workflows/`)

| Workflow | Runs when | Does |
|---|---|---|
| `reusable-pantheon-deploy-dev.yml` | release PR merges to master/main | semantic-release, push to DEV, LIVE backup (verified by listing), `drush deploy`, ClickUp channel notice |
| `reusable-pantheon-deploy-pr-multidev.yml` | PR opened/updated | `pr-NNN` multidev, php-quality, route-smoke, Twig compile, opt-in ZAP + VRT |
| `reusable-pantheon-deploy-rc-multidev.yml` | PR merged to develop (real merges only) | `rc-YYYY-WW` multidev, composer-audit gate, route-smoke, Twig compile, ZAP, opt-in VRT |
| `reusable-pantheon-deploy-epic-multidev.yml` | push to `epic/**` | `epr-*` multidev, Twig compile, ZAP gate |
| `reusable-pantheon-vrt.yml` | called by the multidev workflows | Playwright screenshots LIVE vs multidev, diff report to S3, job summary |
| `reusable-pantheon-security-scan.yml` | called by the multidev workflows | OWASP ZAP baseline, reports to S3, job summary |
| `reusable-route-smoke.yml` | called by the multidev workflows | authenticated key-route checks from `.github/smoke-routes.txt` |
| `reusable-php-quality.yml` | called by the PR multidev workflow | plugin class-load check + unit suites |
| `reusable-composer-diff.yml` | PR opened/updated | composer.lock diff as a sticky PR comment |
| `reusable-semantic-release.yml` | called by the DEV deploy and module repos | version + changelog from conventional commits; on a Drupal extension, refuses a non-major release that drops a core major from `core_version_requirement` (`core_drop_ok: true` overrides) |
| `reusable-satis-publish.yml` | module/theme repos | verify a tagged package is published on the Satis registry |
| `reusable-module-tests.yml` | module repos, on PR | Unit + Kernel suites in a throwaway Drupal per core version (default 10.5 and 11), SQLite, no Pantheon |

Each file's header comment is the reference for its inputs, gates, labels and skip flags. Per-repo knobs live in the client repo under `.github/workflow_config/` (`vrt-config.yml`, `.pantheon-workflows-manifest.json`) and `.github/smoke-routes.txt`.

## Composite actions (`.github/actions/`)

- `terminus-install` — pinned Terminus release (4.3.3) + machine-token login.
- `composer-audit` — the security-advisory gate shared by the RC and DEV deploys: blocks at high and above (Drupal tier read from the advisory title), production packages only.
- `pantheon-push` — PHP + Composer install, push the workspace to a Pantheon env (upstream push-to-pantheon's `main.sh` at a pinned tag and sha256), verify the ref landed, record the GitHub deployment (DEV only; multidevs get none, #208).
- `pantheon-post-deploy-drush` — waits for the env, then `drush deploy` (updb → cr → cim → cr → deploy:hook) and cache clear.
- `pantheon-twig-compile` — `drush twig:compile` on a multidev; reports every `*.html.twig` that no longer compiles (template, line, message). Warn-only until the fleet survey is done (#192); component partials are not covered yet (#195).

## What a client repo needs

- **One secret:** `OP_SERVICE_ACCOUNT_TOKEN` (org-level). Every other credential is read from the 1Password `s360-cicd` vault at run time; nothing else is stored in GitHub.
- **Three variables:** `PANTHEON_SITE`, `CLICKUP_CHANNEL_ID` (the client's ClickUp `[internal]` chat channel; every reusable reads it directly), `WORKFLOW_SKIP_TERMINUS`. `SLACK_CHANNEL` is no longer read.
- **The callers,** installed and kept current by `composer require square360/pantheon-github-workflows`.
- **Optional:** `COMPOSER_AUDIT_GATE=false` turns the composer audit gate (RC and DEV deploy) into a warning, for a deliberate override mid-incident; delete the variable afterwards.
- **Optional:** `TWIG_COMPILE_GATE=true` makes the multidev Twig compile check fail the workflow on that repo ahead of the fleet; `false` keeps it warn-only once the gate is on. `.github/twig-compile-ignore.txt` lists template path prefixes (relative to the docroot, e.g. `modules/contrib/foo/`) whose errors are reported but never fail it.
- **Optional:** `S360_RUNNER_LABEL` overrides the runner image for every job (default `ubuntu-latest`). Set it on one repo to try a new image (`ubuntu-26.04`), or at org level to roll the whole fleet back (`ubuntu-24.04`) without a release.

## PR labels the workflows read

`--run-vrt`, `--run-security` (opt-in scans), `--skip-multidev`, `--docs-only` (skip the build), `--reindex` (reset and reindex every Search API index on the multidev after each deploy, for a PR that changes an index; needs `square360/s360_solr_health`; on the RC when present at merge time). Any other label is ignored. `approved`, `needs review`, `released` are lifecycle labels for humans.

## Semantic Release Configuration

These workflows use [semantic-release](https://semantic-release.gitbook.io/) to automatically determine version numbers and generate release notes based on commit messages.

### Supported Commit Types

The workflows are configured to include **all** commit types in release notes, organized into sections:

| Commit Type | Section in Release Notes | Triggers Version Bump |
|-------------|-------------------------|----------------------|
| `feat` | Features | Minor (1.x.0) |
| `fix` | Bug Fixes | Patch (1.0.x) |
| `perf` | Performance Improvements | Patch (1.0.x) |
| `revert` | Reverts | Patch (1.0.x) |
| `refactor` | Code Refactoring | Minor (1.x.0) |
| `chore` | Chores | Patch (1.0.x) |
| `docs` | Documentation | No version bump |
| `style` | Styles | No version bump |
| `test` | Tests | No version bump |
| `build` | Build System | No version bump |
| `ci` | Continuous Integration | No version bump |

### Commit Message Format

Follow the [Conventional Commits](https://www.conventionalcommits.org/) specification:

```
<type>(<scope>): <subject>

<body>

<footer>
```

**Examples:**
- `feat(auth): add JWT authentication`
- `fix(api): resolve null pointer exception in user endpoint`
- `chore(deps): update drupal core to 10.2.0`
- `docs(readme): update deployment instructions`

### Breaking Changes

To trigger a major version bump (x.0.0), add `BREAKING CHANGE:` in the commit footer:

```
feat(api): change user endpoint response format

BREAKING CHANGE: The user endpoint now returns an array instead of an object
```

Or use the `!` notation:

```
feat!: change API response format
```

## Versioning

Releases are cut by semantic-release on every merge to `main`; the `v4` moving major tag follows the newest 4.x release (`major-tag.yml`). Callers reference `@v4`. Pin a full tag (`@v4.10.2`) only when a repo must stay behind deliberately, and record why in the caller.

## Contributing

When updating workflows:
1. Test changes in a development branch
2. Create a pull request for review
3. Tag releases for version management
4. Update documentation as needed

## Support

For questions or issues with these workflows, please create an issue in this repository.