# RLHD-Automation

Automated integration builds for [`RuffledPlume/RLHD`](https://github.com/RuffledPlume/RLHD).

> **Warning: staging/unstable.** The `feature-dev-staging` branch is force-pushed by automation and may be rebuilt, rewritten, or temporarily broken at any time. Do not base work on it.
>
> The stable, user-facing branch is `feature-dev`. It is updated manually by rebasing onto `feature-dev-staging` after conflicts are resolved and the build is verified.

## Branches

| Role | Branch |
| --- | --- |
| Stable (user-facing) | [`feature-dev`](https://github.com/RuffledPlume/RLHD/tree/feature-dev) |
| Staging (automation) | [`feature-dev-staging`](https://github.com/RuffledPlume/RLHD/tree/feature-dev-staging) |
| Upstream | [`117HD/RLHD`](https://github.com/117HD/RLHD) |

## Merged feature branches

The workflow merges the following branches (in order) on top of `117HD/RLHD` into `feature-dev-staging`:

- [`RuffledPlume/RLHD:OIT`](https://github.com/RuffledPlume/RLHD/tree/OIT) — merged into staging
- [`RuffledPlume/RLHD:EnviormentExpressions`](https://github.com/RuffledPlume/RLHD/tree/EnviormentExpressions) — merged into staging
- [`RuffledPlume/RLHD:PositionalShadows3.0`](https://github.com/RuffledPlume/RLHD/tree/PositionalShadows3.0) — conflict / needs resolution
- [`RuffledPlume/RLHD:ExpressionParserAllocations`](https://github.com/RuffledPlume/RLHD/tree/ExpressionParserAllocations) — merged into staging

## How it works

- Source list: [`branches.txt`](./branches.txt)
- Workflow: [`.github/workflows/feature-merge.yml`](./.github/workflows/feature-merge.yml)
- On conflict, the workflow publishes a `conflicts/<key>` branch in `RuffledPlume/RLHD` with resolve instructions and a local helper script.
- Resolved conflicts are harvested into `patches/` and reused by future builds.
- After the staging build is clean, `feature-dev` is manually rebased onto `feature-dev-staging`.

_This README is generated from `branches.txt` during rebuilds._
