# Test strategy

## Layers

1. Static formatting, lint, source inventory, and Rojo build in GitHub Actions.
2. Engine-independent deterministic tests for pure item, recipe, race, and loot rules.
3. Roblox TestService integration tests for remotes, server authority, character lifecycle, and persistence adapters.
4. Studio playtests for end-to-end flows and visual behavior.
5. Multiplayer and fault tests for concurrent requests, disconnects, duplicate events, failed saves, and reconnects.

## Safety and determinism

- Use seeded random generators and controlled clocks for rules that involve randomness or time.
- Use a mock persistence adapter in automated tests; never access production player data.
- Keep test data isolated from production universes and data stores.
- Treat client requests as untrusted and verify ownership, range, item counts, and rate limits on the server.
- Record the Studio build, place snapshot, tool versions, test scenario, and outcome.

## Status

The first CI workflow runs formatter/linter/project validation and an inventory script. Dedicated gameplay unit and integration test suites have not yet been added. No end-to-end scenario is considered verified until it is run in a disposable Studio playtest.
