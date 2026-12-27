# Localization (issue #202, first slice)

Languages: English (source and fallback) and German.

- All texts of this slice are in `src/shared/Eldoria/Loc.luau`, one entry per key. A new language is one more field per entry.
- The server sends `{ key, args }` through the `Notify` remote; a plain string is still shown as it is. The client picks the language from `Player.LocaleId` (`de*` is German, everything else English). An unknown key shows a neutral text and is logged once.
- Covered: race selection screen (title "Choose your character", Continue, short race names; `race.<Id>.name` and `.description` stay for the server), run notifications and refusals of `ExpeditionWorld`, the run panel and the "Extraction" label, the realm exit dialog (`exit.*`), the hub gate confirmation and refusals (`TravelRules`, `travel.*`), the return notices of `RealmReturn`, and "Found ...!" of loot containers (`loot.found`; item names stay as they are).
- Still English: race system messages, other settlement chest and return messages, "is empty" and container access messages, proximity prompts, the map, item names and the rest of the UI.

## Decision: own catalog instead of a `LocalizationTable`

`docs/REUSE-STRATEGY.md` prefers native features. This slice uses a small Luau catalog so that completeness, placeholders and fallbacks are covered by headless tests, with no Studio or Dashboard step. When Roblox automatic translation is wanted, export the catalog to a `LocalizationTable` (Rojo builds one from a `.csv` file) and switch `Loc.format` to the translator; the keys and the payload stay.

## Not verified

No run with a German locale in Studio yet; whether `Player.LocaleId` follows Studio's language setting is not checked.
