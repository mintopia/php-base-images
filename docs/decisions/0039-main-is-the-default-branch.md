# Decision: `main` is the default branch, and nightlies publish from it

Status: accepted
Date: 2026-12-23

## Context
GitHub runs scheduled workflows on the default branch only, which was `develop`. Nightlies therefore published live tags from unreleased code. They also skipped the products jobs, which run on `main` only (ADR 0024, ADR 0030, ADR 0038), so every lane compiled every product, and an upstream break in one product failed every lane that needed it.

## Decision
- `main` is the repository's default branch, so the daily check runs on it and publishes only released code.
- Work still lands on `develop` first, and reaches `main` by pull request.
- The products jobs stay on `main` only.

## Consequences
- Nightlies restore products from the cache instead of compiling them, and pull requests can read `main`'s caches.
- A fix for a broken nightly takes effect only once it is merged to `main`.
- New pull requests target `main` unless `develop` is chosen as the base.
- Runs dispatched on `develop` still publish live tags, and build missing products inline.

## Supersedes
None
