# Art direction

Eldoria targets a readable, stylized medieval high-fantasy look with soft shapes, natural colors, warm material accents, and clear silhouettes. The current place contains prototype landscape assets and a dedicated `EldoriaArtDirection` module; the art direction must be applied consistently to player races, enemies, weapons, POIs, and UI.

## Production rules

- Separate gameplay stats from model appearance.
- Prefer authored, reusable rigs and modular armor/accessories over ad hoc part construction.
- Keep clear silhouette differences between races and creature archetypes.
- Avoid relying on color alone to communicate faction, rarity, or interaction state.
- Track asset source, creator, license, Roblox asset ID, import date, and approval status.
- Check geometry, rigging, textures, animation, scale, and desktop (PC) performance in Studio. Eldoria is optimised for PC and favours visual detail; see docs/CHARACTER-PIPELINE.md for the triangle budgets.

## Current limitation

The binary place is the only complete record of Studio-authored terrain and model instances. It does not provide a searchable source asset catalog. Add catalog records during the asset audit rather than guessing ownership or license terms.
