# Deployment

## Current state

No production deployment is configured. The place is currently a local Studio snapshot and reports `PlaceId=0`, `GameId=0`; no cloud experience has been identified. CI is limited to static checks and a code-only Rojo build.

## Environments

Create isolated development/test experiences before automating engine tests or deployment. Roblox recommends separate experiences where data stores or secrets must be isolated from production. Confirm ownership and access boundaries before adding credentials or collaborators.

## Deployment safeguards

- Never publish unfinished changes to production.
- Use least-privilege Open Cloud scopes stored as GitHub Actions secrets only after a dedicated test experience is selected.
- Require a human production approval.
- Keep test player data completely separate from production.
- Record the place version, commit SHA, toolchain, and rollback path for each deployment.

The Open Cloud publish and Luau execution APIs are candidates for a later CI increment; neither has been configured or exercised.
