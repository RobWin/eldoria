# Contributing

1. Create a branch from `main` and link the work to a GitHub issue.
2. Keep changes scoped to the issue and preserve existing Roblox behavior.
3. Run `stylua --check src`, `selene src`, `rojo build default.project.json --output builds/code-snapshot.rbxl`, and `lune run scripts/validate-source-inventory.luau`.
4. For gameplay changes, add or update appropriate tests and perform a Studio playtest in a disposable place.
5. Update the relevant design or operational documents.
6. Open a pull request with a concise summary, verification results, affected Studio services/assets, and screenshots when visual behavior changes.

Do not publish to production, include credentials, or commit local Studio lock files.

## Licensing and contributions

Read [LICENSE](LICENSE) and [docs/SECURITY-AND-LICENSING.md](docs/SECURITY-AND-LICENSING.md). The public repository is source-available, not open source. Submit only material you are authorized to contribute and disclose all third-party sources and terms. External contributions must be reviewed for the rights needed to distribute, modify and commercially license Eldoria before acceptance. A separate written contributor agreement may be required; a pull request alone does not transfer copyright. Do not republish a playable Eldoria derivative or monetize a fork without written authorization.
