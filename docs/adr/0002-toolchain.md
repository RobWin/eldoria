# ADR 0002: Pinned Roblox toolchain

**Status:** Accepted for the initial engineering foundation

## Decision

Pin Rokit-managed versions of Rojo, StyLua, Selene, Luau LSP, Lune, and pesde in `rokit.toml`. Use the same versions locally and in CI.

## Rationale

This gives Windows contributors a reproducible installation and avoids depending on tools installed globally. Pesde is present for future dependency work, but the initial migration adds no third-party runtime dependency.

## Consequences

Tool versions must be updated deliberately with release and compatibility review. CI setup action versions also need routine security updates and should eventually be pinned to full commit SHAs.
