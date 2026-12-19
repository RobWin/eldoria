# Systems42 development and documentation

Eldoria uses the official Systems42 layout with project content under `sys42/spec/` and project conventions under `sys42/custom/`. The method and agent skills are reproducibly materialized using the official installer, pinned to upstream commit `1a4c968195a3f27a22c06dd4c98aee3926ea5b98`; dashboard release `0.29.0` is pinned to commit `018ba68a77ca1e8932b60aa34a1b1ce798002839`. The current method is licensed in parts by upstream (MIT scripts, CC BY 4.0 method, CC BY-SA 4.0 req42/arc42 derivatives). The installer retains upstream attribution. Eldoria project content keeps its own ownership/licensing.

## Local setup (Windows, macOS, Linux)

Install Git, Python 3.12+, and optionally Docker/Podman or uv.

```sh
python scripts/setup-systems42.py
python -m pip install PyYAML==6.0.3
python sys42/method/scripts/metamodel-lint.py
python scripts/validate-systems42.py
bash sys42/dashboard.sh
```

On Windows use `py -3` if needed and Git Bash/WSL for the dashboard launcher. Open the `sys42/` folder in Obsidian, or the local dashboard URL printed by the launcher. `bash sys42/dashboard.sh uv` is the documented alternative without Docker. The official installer is executed in a disposable repository and its method/skills are copied without overwriting existing project files. These generated method files are ignored by Git; the committed project pages, existing Rojo configuration and agent rules are preserved. Run setup again on a fresh checkout. A differing local method file causes setup to stop; review and remove only generated files before updating the pin. Do not edit the generated method; use sys42/custom.

## Requirements and delivery

- [Vision](VISION.md), [PRD](PRD.md), [quality goals](QUALITY-GOALS.md), [solution strategy](SOLUTION-STRATEGY.md), [traceability](REQUIREMENTS-TRACEABILITY.md) and [wiki index](../sys42/spec/index.md).
- Wiki pages are draft projections until the owner reviews the migration/authority decision. Do not independently edit two sources for the same requirement. Use upstream new-page.py for future additions.
- Every original issue links a mutable plan comment. Update that same comment with checked tasks, test evidence, commit and next action after each verified slice.
- Never record player data or credentials in the wiki.

## Pages publication

The GitHub Actions workflow builds/validates the official static dashboard on pull requests. Publication is only allowed from main in a public repo, after the maintainer configures **Settings → Pages → Source: GitHub Actions** and sets repository variable `SYSTEMS42_PUBLISH=true` to acknowledge the public-content review. It does not publish the Roblox game. Before changing the repo to public, review Git history, binary snapshots, asset rights and secrets. Remove/rotate anything sensitive. Public repo visibility alone does not publish a site.

Expected default address after successful deployment: https://robwin.github.io/eldoria/. The actual address is the deploy job's Pages URL. For GitLab Pages, a separate GitLab project/mirror and CI configuration would be required; this repository uses GitHub Actions and GitHub Pages.

The local installation, full schema validation and static export must pass in CI before declaring the integration complete. No production data is used.
