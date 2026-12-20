# Eldoria security and licensing strategy

## Product boundary

Eldoria is a public, source-available proprietary commercial game, not an OSI open-source project. The LICENSE notice applies only to materials for which Eldoria rights holders hold the rights. Third-party notices and previously granted licenses remain intact. Before a commercial release, audit ownership, contributor permissions and all Studio/Creator Store/AI-generated content. Obtain legal review of commercial terms and third-party rights.

The repository must remain public by product-owner decision. The custom Eldoria Source-Available License 1.0 permits private noncommercial study, local evaluation, testing, modification for private use and contributions to the official repository. It reserves commercial use and prohibits unauthorized publication, distribution, rebranding and monetization of derivative games, even when a clone is offered free. GitHub viewing and forking rights and mandatory legal rights remain unaffected. A public repository and a copyright license are not technical copy protection. Prior grants remain valid; independent creations and unprotected ideas are outside the restriction. Keep secrets, live credentials, player data and any non-redistributable third-party content out of the public repository. Consider trademark clearance and registration for Eldoria's name and logo separately; do not imply an existing registration. Obtain qualified legal review of the custom license and ownership chain before final adoption.

## Robotelos reference

Reviewed robotelos/robotelos .github/workflows/{ci,dependency-review,license,osv-scanner,scorecard}.yml. Adopt the controls, not the Apache-2.0 license or Go tooling. OpenSSF OSPS Baseline is a reference for security engineering; its OSS licensing/public-repository requirements do not apply as a product target.

## Dependency and asset policy

For distributed code, candidate permissive licenses: MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, 0BSD, Zlib, BSL-1.0 (Boost, not Business Source License), CC0-1.0. This is a conservative starter allowlist, not a legal determination. Preserve required notices. GPL/AGPL/LGPL, MPL, source-available, noncommercial, unknown, custom and conflicting licenses require explicit rights/compliance review rather than blanket approval. Separate build-only tools from bundled/runtime libraries (e.g. Blender and other tools can have copyleft terms without automatically imposing those terms on independently authored output). Review the actual distribution and integration.

Record source, exact version/commit, license expression, license evidence, distribution scope, notices and review outcome for every direct and transitive dependency, including Rokit, pesde, npm, GitHub Actions, MCP servers, skills and adopted third-party code. Do not confuse an SPDX expression with verified license text. Unknown or missing license evidence must block adoption until reviewed. A machine-readable exception must have an owner, rationale, approval and expiry. Never put secrets in catalog or reports.

For each game asset record asset ID/key, file hash, source/creator, proof of permission, redistribution/commercial use scope, platform restrictions and approval. Include models, textures, sound, music, fonts, animations, reference material, imported scripts and existing rbxl content. No asset can be released without cleared rights. See ASSET-PIPELINE.md. Source ownership of the original Roblox snapshot is not yet established.

## Initial controls in this PR

- GitHub Dependency Review for supported dependency graphs on PRs: high/critical vulnerabilities and non-allowlisted detected licenses fail. Unknown coverage is not a pass.
- Scheduled OSV scan on main for supported manifests/lockfiles. No assumption of pesde or Roblox package coverage. Check whether scans actually find packages and fail/report as intended; verify public-repository scanner and SARIF settings as needed.
- Dependabot for GitHub Actions. Add npm updates once an npm lockfile/dependency exists.
- Private vulnerability reporting guidance. Enable GitHub private reporting separately.
- Source-available proprietary root license. SPDX LicenseRef-Eldoria-Proprietary and REUSE metadata to be added after ownership audit, retaining third-party SPDX identifiers.

## Third-party notices
- SurvivorCore (https://github.com/TemujinCalidius/SurvivorCore), pin a0133473e3ce93fc805c9faf872cb750df1e11f5, MIT License, Copyright (c) 2026 Samuel Lison. Adopted as Eldoria code in `src/shared/SurvivorCore` (ADR 0005); Eldoria may modify it freely. The MIT notice must be kept in every copy and in the published place: it is the header comment of `src/shared/SurvivorCore/init.luau`, also in `LICENSES/SurvivorCore-MIT.txt` and `THIRD-PARTY-NOTICES.md` (checked by `scripts/validate-source-inventory.luau` and the guard tests). Eldoria-owned code outside `src/shared/SurvivorCore` remains under the Eldoria license. Not covered by the Eldoria Source-Available License.

## Follow-up acceptance criteria

- [ ] Pin every action and reusable workflow to reviewed immutable SHAs; use persist-credentials:false, minimal job token scopes, safe event triggers; audit workflow injection with actionlint/zizmor.
- [ ] Add secret scanning/push protection or pinned Gitleaks with a negative test; no public secrets/logs.
- [ ] Inventory exact version/license/security coverage of Rokit/pesde/Luau and transitive packages, including unsupported scanner ecosystems; resolve lockfiles and verify upstream sources. Fail closed on new unreviewed packages, versions, or missing license evidence; add passing/failing fixtures.
- [ ] Add SPDX/REUSE with a custom LicenseRef for verified first-party files only; retain upstream notices and licenses. Generate software SBOM and third-party notice report; check it against the release dependency graph.
- [ ] Add game asset provenance catalog and release gate; audit pre-existing .rbxl contents, Creator Store assets and imported models/scripts.
- [ ] Add Luau-focused security regression tests for remote-event input/authorization, server-authoritative gameplay, persistence and abuse prevention.
- [ ] Configure branch protection and required checks; prevent bypass. Keep repository public; verify supported security tooling and evaluate Scorecard findings against the proprietary product's applicable security controls. Do not present an OpenSSF badge or score as proof of full Baseline compliance.
- [ ] Validate scheduled scans, license fixtures, SBOM, artifact contents, absence of secrets and local Studio smoke tests. No production publishing from CI.

## Contribution rights

Before accepting external contributions, verify authorship and third-party permissions. Obtain an explicit contributor license agreement or equivalent written commercial-use and sublicensing rights where needed for the planned business model. Do not assume a pull request or DCO transfers copyright. Do not accept material for which the contributor cannot grant the necessary rights.

## References

- https://github.com/robotelos/robotelos/tree/main/.github/workflows
- https://baseline.openssf.org/
- https://docs.github.com/en/site-policy/github-terms/github-terms-of-service
- https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/about-dependency-review
- https://reuse.software/
