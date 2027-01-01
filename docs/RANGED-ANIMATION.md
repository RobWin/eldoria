# Ranged weapons: bow (and crossbow) design note

Status: **proposal for owner review. Only slice 1 (the SC-03 boot-option gate,
section 6), slice 2 (bow and arrow data; placeholder values), slice 3a
(Studio-only server path), slice 3b (crossbow and ammunition data,
Studio-only test kit), slice 3c (pose data and visible prototypes), slice 3d (bow client; all section 9),
B1 (arc simulation with drag, section 10), B2 (aim compensation, section 11), B3 (visible arrows, section 12), T1 (thrown spears, section 13), T2a (visible spears, section 14), T2b (throw pose, section 15) and the predicted own arrow (section 16) are implemented;
everything else is proposal.** It maps FR-031 (docs/PRD.md:47, owned by
issue #9), QR-016 and the architecture decisions ADR-0005, ADR-0008, ADR-0009,
ADR-0011 and ADR-0017 to a bow slice plan. BB-034 is the target building block; BB-045 (line 24) states that bow
capability is not adopted and that the bow remotes exist only in Studio (updated with slice 3a). Proven facts below were
read in the repository at the commit this note was cut from; anything marked
*unverified* was not run in Studio.

Owner decision (2026-12-21, relayed): the vendored SurvivorCore bow logic
(draw time, ammo, trajectory, cooldown, damage) is to be adopted, together with
bow items, arrows and other ammunition.

## 1. What exists today

| Area | State | Where |
| --- | --- | --- |
| Server bow logic | Complete in the vendor code but **closed by default** (slice 1): `Combat.start` creates and listens on `BowDraw` / `BowRelease` only when `options.bow == true` (strict boolean); the first start wins, a later start cannot enable it. Draw state, ownership and cooldown rules since slice 3a: section 9. | `src/shared/SurvivorCore/systems/Combat.luau` (`onBowDraw`, `onBowRelease`, `Combat.start`) |
| Start path | `Port.startCombat` passes `bow = BowConfig.isEnabled(RunService:IsStudio())` and the ledger check `owns`, then asserts that `BowDraw`, `BowRelease`, `BowState` and `BowShot` exist exactly when the bow is enabled (never in a live server). | `src/server/EldoriaSurvivorCorePort.luau` (`Port.startCombat`), `src/shared/Eldoria/BowConfig.luau` |
| Client | `EldoriaBow.client.luau` (slice 3d) sends `BowDraw` / `BowRelease`, shows the reticle and plays the poses. It is inert unless the bow remotes exist, that is in Studio test runs only; not run in Studio yet. Vendor `CombatInput` (aim, draw and arrow render) stays excluded from the project mapping, reference only. | `src/client/EldoriaBow.client.luau`, `src/shared/Eldoria/BowIntent.luau`, `src/shared/Eldoria/BowAim.luau`, `default.project.json:4-6` |
| Item data | `Shortbow` (Tool, `weaponType = "bow"`) and `Arrow` (Type `Ammo`) exist since slice 2; `HuntingCrossbow` (`weaponType = "crossbow"`), `WarArrow`, `FireArrow` and `CrossbowBolt` since slice 3b. All values are placeholders. No recipe, loot, starter or shop entry grants them; only the Studio-only test kit does (section 9). No quiver item. | `src/shared/Eldoria/ItemData.luau`, `src/shared/Eldoria/BowTestKit.luau` |
| Adapter | `weaponFields` maps the ranged weapon types (`"bow"` and `"crossbow"`, `RangedWeapon.isRanged`) to a strictly validated `weaponKind = "bow"` def, every other Tool to melee; `ammoFields` validates Ammo; `toItemDefs` registers both field sets and rejects an invalid bow or ammo def (never a melee fallback). Outside Studio nothing grants a bow and the port boots Combat with the bow closed. | `SurvivorCoreAdapter.luau:149-237`, `:535-585` |
| Ammo ledger | Vendor `Inventory` is the single count ledger; capacity is a separate gate (`InventoryGate`) installed by the port. `Inventory.remove` is used by the bow. There is no separate Eldoria count ledger. *Gate runtime path unverified in Studio.* | `Inventory.luau:461-530`, `InventoryGate.luau:8-11`, `EldoriaSurvivorCorePort.luau:121-138` |
| Client send path | `EldoriaCombat.client.luau` fires `CombatSwing` for a Tool with `_ItemId`, except ranged Tools (`RangedWeapon.isRanged`, guard since slice 3d): no `CombatSwing`, no swing, no default slash. Their input belongs to `EldoriaBow.client.luau`. | `EldoriaCombat.client.luau` (`wireTool`), `EldoriaBow.client.luau` |
| Pose driver | Melee-shaped: keyframes `{time, easing, poses}` in joint-local Euler YXZ, markers `TrailOn/Hit/TrailOff/End`, `validate` forces `Hit == hitDelay` and last key `< 0.6 s`; `evaluate` clamps outside the keys and the driver fades out after a fixed duration. No hold phase; the bow has its own `RangedPose` (slice 3c) on the shared maths of `PoseSample`. | `MeleePoseData.luau`, `MeleePoseDriver.luau`, `PoseSample.luau`, `RangedPose.luau`, `RangedPoseData.luau`, `docs/MELEE-ANIMATION.md` |
| Grip | `WeaponGrips.luau` per `weaponType`, `bow` and `crossbow` since slice 3c; unknown types fall back to LEGACY. | `WeaponGrips.luau` (`byType`) |
| Shared ability/cost/cooldown | None. `CooldownGate` is per key and not used by combat. | ADR-0009 describes the target |
| Assets | GEAR-002 Elven yew recurve bow (684 tris, per-asset status `rebuilt-v2`, v2 `.blend` committed) and GEAR-006 crossbow are in `assets/specs/environment-library-v2.json`; no Roblox asset ID; kit-level status Candidate, rights review pending. Quiver accessories already have IDs (`roblox-asset-ids.md`). **Not wired by this note.** | `environment-library-v2.json:708-790` |
| Tests | Slice 1 boot gate and release rejections, slice 2 `CombatSwing` drop for a bow (Lune, real `Combat.luau`, fake environment); slice 2 mapping and validation, slice 3a switch and draw hardening. | `tests/shared/CombatBowGateCases.luau`, `tests/shared/BowConfigCases.luau`, `tests/shared/BowDrawCases.luau`, `tests/shared/SurvivorCoreAdapterCases.luau`, `tests/shared/CatalogCases.luau` |

## 2. Gaps in the vendor bow path against AGENTS.md

These must be closed by the server slices, in this order of risk:

1. **SC-03 (open, P1)**: unused `BowDraw/BowRelease` must be gated by explicit
   boot options and require canonical owned/equipped identity
   (docs/evaluation/SURVIVORCORE-ARCHITECTURE-REVIEW.md:26). The boot-option
   gate is done (slice 1; Studio only since slice 3a), and the bow checks the
   inventory ledger at draw and release (slice 3a, unit tests only). **SC-03
   stays open**: melee shares `equippedWeapon` without a ledger check and
   nothing was run in Studio.
2. **Stale draw** (slice 3a, unit tests only): a draw is bound to the character
   and the Tool instance and ends on every path listed in section 9.
3. **Replay** (slice 3a, unit tests only): the draw is consumed before the ammo
   spend, so a replayed release finds no draw. There is still no request id.
4. **`BowDraw` rate** (slice 3a, unit tests only): at most one processed request
   per 0.1 s and player.
5. **Cooldown consumed on refusal** (slice 3a, unit tests only): `lastShot` is
   set only after the ammo spend succeeded.
6. **Unvalidated values** (closed at the adapter by slice 2): the vendor itself
   does not validate or clamp; the adapter now validates every bow and ammo
   value, clamps `weaponMaxRange`/`ammoRange` to 300 studs and floors
   `weaponCooldown` at 0.35 s before a def is registered. Finite values above the limits (damage 1000, draw time 10 s, projectile speed 1000, ammo modifiers 1000) are rejected, not clamped; all limits are placeholders.
7. **Ack** (slice 3a, unit tests only): `BowState` tells the owner drawing,
   fired, rejected or cancelled. `EldoriaBow.client.luau` listens to it (slice 3d).
8. Unverified: whether the mob damage multiplier wrapper also scales bow
   damage (`SurvivorCoreAdapter.luau:170-176`).

What is already right and should be kept: the draw time is measured on the
server and the client `alpha` is ignored; `targetPoint` is validated finite and
bounded; one ammo unit is removed per accepted release; the arc simulation is
bounded by `maxRange` and floors its step size.

## 3. Proposed server-authoritative flow

Client sends **intent only**; the server decides everything durable.

1. `BowDraw` (intent: start drawing the equipped bow). Server checks alive,
   the held Tool is an owned bow by canonical identity, rate bound, not already
   drawing. It records `drawStart` with a server clock and replies with an ack
   (accept/reject + reason). New: the ack.
2. `BowRelease(targetPoint, requestId)`. Server checks alive, bow still
   equipped and owned, finite/bounded `targetPoint`, scoped `requestId`
   not seen, cooldown, minimum draw time, ammo present. It computes draw
   fraction from its own clock, plans the ammo spend, **commits it once**, sets
   the cooldown, then simulates the arrow (bounded, no yields, or one raycast
   per step; ADR-0008) and applies damage via the shared effect path.
   Invalid or replayed requests consume nothing and do not change cooldown.
3. **Cancellation policy** (to be fixed by ADR-0009 review): unequip, death,
   respawn, disconnect, swap-away and weapon-swap clear `drawStart`; a release
   after a cancel is rejected with no cost. A release is an accepted
   activation once the cost commits at acceptance (ADR-0009); a miss still counts as accepted.
4. Origin of the arrow is derived on the server from the character (and the
   bow's `ArrowNock`/`Muzzle` attachment position if present), never from a
   client-supplied origin. The client's `targetPoint` is an aim hint that the
   server clamps to range and angle limits.
5. Hit detection stays server-side. The vendor arc simulation is the starting
   point; FastCast2 is an evaluation candidate only (docs/REUSE-STRATEGY.md:20)
   and is not adopted by this note.
6. Cooldown, cost and effect rules must go through the shared ability model
   (ADR-0009) so that melee, ranged, magic and NPC actions do not each grow
   their own copy. Until that module exists, the bow slice keeps the vendor
   rules but must not add a second ad-hoc copy elsewhere.

## 4. Items and ammunition

The first four points are done (slice 2, data only); all values are placeholders
pending owner decisions.

- `Type = "Ammo"` category. The adapter's `counterVocabulary` still only knows
  Material and Consumable, so ammo yields no quest or achievement counter.
  Stack size 99 in `Placement` (like `BanditCoin`), generic icon spec in
  `ItemIcons`.
- Ammo item fields, as read by `Combat.luau:233-241`: `ammoDamage` and `ammoDrop`
  (required, finite, > 0, <= 1000), `ammoSpeed` and `ammoRange` (optional, <= 1000; absent or 0 =
  the bow's own value; `ammoRange` clamped to 300 studs), `ammoDrag` (optional quadratic drag in
  1/stud, 0 to 0.01, anything else rejected; absent or 0 = none; section 10).
- Bow item fields: `weaponType = "bow"`, `Damage` (the only damage source,
  registered as `weaponDamage`), `weaponDrawTime`, `weaponProjectileSpeed`,
  `weaponMaxRange`, `weaponCooldown`, `weaponAmmo` (one single ammo item id, as
  the vendor reads it; not a list). Per race shortbow / longbow / recurve
  variants are content, not code: one definition per variant.
- Adapter routing: `weaponFields` branches on `RangedWeapon.isRanged` (`"bow"`
  and `"crossbow"`). A bow with any invalid value, or whose ammo def is missing or
  rejected, is rejected as a whole, not registered and never treated as melee.
- Equip: bow occupies both hands (#31); hotbar and active weapon selection
  (#33) must exist before it is usable.
- Persistence: save writes are OFF. Ammo counts are session-only until #12;
  no trading, selling or loot of ammo for production before #12.
- Loot: the loot table is inline in `EldoriaLootChests.server.luau:27-38`;
  ammo drops are a separate later slice.

## 5. Presentation

Principle: presentation is predicted locally and never decides an outcome.
It goes through the shared joint writer of #68, not a second writer.

- The RIGHT arm holds the bow forward, the LEFT hand pulls the string to the cheek:
  Roblox welds an equipped Tool to the right hand, so a bow in the left hand would
  need its own weld (corrected with slice 3c; this note first said the opposite). Keyframes
  stay joint-local Euler YXZ like `MeleePoseData`; the pop guard (60 deg per
  frame per field at 60 fps) applies at the shortest draw time (section 9, slice 3c).
- Sequence is **draw -> hold -> release**, separate from the melee combo
  (which is gated by a 0.6 s send window and `hitDelay`).
- Minimal driver extension (done in slice 3c as the separate module `RangedPose`, not inside
  the melee driver): a `ranged` sequence type with
  - `draw` keys (ease in), a **hold** phase where evaluation time freezes at
    the hold key until release or cancel (the validator exempts the open-ended
    hold from the `< 0.6 s` rule; the draw keys themselves keep it),
  - a `Release` marker (instead of `Hit`; it only triggers recoil and the arrow
    visual, never damage) and short recoil keys, then fade-out,
  - `Cancel` = fade out from the current pose within a bounded time.
  Melee data and tests are unchanged.
- Arrow visual: a local arrow on the string during draw, which leaves it on release (section 16); the
  server arrow is a separate server simulation and its visual is a replicated
  presentation of server state.
- Grip: `WeaponGrips.byType.bow` with the bow limb orientation; offline FK
  clearance of bow vs arm like the melee grips, frozen baselines in tests.
- **Replication**: client-side `Transform` writes do not replicate
  (docs/MELEE-ANIMATION.md:76), so other players would not see the draw or
  hold. See owner decision 4.
- Client send gate: a bow Tool must not fire `CombatSwing` or the default slash
  (guard in `EldoriaCombat.client.luau` since slice 3d); draw is sent on
  press, release on release (via `Activated`/`Deactivated` or
  `UserInputService`; the vendor client uses `UserInputService`, so
  `Deactivated` is optional).
- The Muzzle/`ArrowNock` attachment lives on the bow model (Blender session);
  models are not wired by this note.

## 6. Slice plan (each its own PR, tests alongside, rebase on main first)

All slices attach to issue #9 (FR-031); #31, #33, #68 and #12 are dependencies
as noted. No new issue is needed.

1. **SC-03 gate** (gate done; owned-identity/stale-draw checks for the bow
   followed in slice 3a; SC-03 stays open): explicit boot option so `BowDraw/BowRelease`
   are only registered when enabled (`Combat.start({ bow = true })`, strict
   boolean; the port passed `bow = false` until slice 3a). Lune tests on the real
   `Combat.luau` (`tests/shared/CombatBowGateCases.luau`): closed by default,
   non-boolean values and a late second start stay closed, no bow held,
   unequipped before release, malformed `targetPoint` (nil, NaN, inf, 1e7,
   string, table) spend no ammo and no cooldown, one accepted shot spends one
   arrow. Not run in Studio. No gameplay change while no bow item exists.
2. **Data** (data done, placeholders pending owner decisions, reachable only in Studio test runs:
   a Studio-only test kit grants the items (BowTestKit) and a live server has no bow remotes; Lune only,
   not run in Studio): bow and arrow definitions (shortbow, arrow first), `Ammo`
   category, adapter routing and validation, catalog tests. One-line
   registrations only in shared tables (dagger/hammer/spear sessions edit the
   same tables: `ItemData` tool table and `Placement`, `WeaponGrips.byType`,
   `MeleeAnimations`, `ItemIcons`, `SurvivorCoreAdapter.weaponFields`).
3. **Server authority hardening** (slice 3a done without request ids, see
   section 9; Lune only): cancellation policy, request ids and
   replay tests, `BowDraw` rate bound and ack, cooldown only on accepted
   shots, value clamps; fake clock/RNG tests; ammo spent once through the
   canonical inventory path (confirm the gate runs: Studio test in a
   disposable place).
4. **Presentation data and driver extension** (done as slice 3c, Lune only): `ranged` sequence, hold and
   Release marker, bow grip, tests with frozen baselines and FK clearance.
   Pure data/driver; no server change. May start before the server slices.
5. **Eldoria-owned bow client** (done as slice 3d without the arrow visual, Lune only): input, local arrow visual, send gate, via the
   #68 writer; replicated presentation per owner decision 4.
6. **Crossbow**: reuse the same path; hold has no draw cost, reload phase and
   bolts as ammo.
7. **Loot/crafting for ammo** and quiver accessory visual.

## 7. Decisions for the owner

1. Approve the slice order, in particular that SC-03 comes before any bow item.
2. Keep the vendor bow rules (draw time scaling, arc simulation) or
   re-express them under the shared ability model first (ADR-0009)? Proposal:
   keep, then migrate.
3. Aim style: third-person crosshair/cursor aim vs first-person; hold-to-draw
   vs click-to-draw and release; auto-cancel on sprint?
4. Should other players see the draw and hold (needs an authoritative
   replicated pose state or a server-driven AnimationTrack) or only the shot?
5. Draw-time to damage and range curve, minimum draw time, cooldown, friendly
   fire, damage vs mobs vs players.
6. Ammunition (the vendor equip fails closed while the capacity gate is set, `Inventory.luau:185-187`; owned-bow identity: ADR-0006): arrow types (plain, fire, ...), one quiver slot vs ammo as grid
   items, stack size, auto-pick from quiver, break/recover chance (`ammoDrop`).
7. Bow variants per race (short, long, recurve) and crossbow scope; bow
   occupies both hands (#31).
8. Asset rights: the bow and crossbow models are per-asset `rebuilt-v2` but the
   kit is Candidate with legal review pending; no Roblox IDs yet. Approve
   upload to the test place only after review.
9. Where the Muzzle/`ArrowNock` attachment sits and whether the server derives
   the arrow origin from it or from the character root.
10. Whether FastCast2 is evaluated for projectiles (REUSE-STRATEGY) or the
    bounded vendor simulation is kept. Considered for B1 (section 10; from research reports only, the library repositories were not opened by the implementer): the own simulation is kept and no library is
    adopted.

## 8. Blockers and limits

- Production publish is blocked by #12 (AGENTS.md release gate; SC-01).
  Dev/Studio slices are not blocked.
- This note was written from source reading only; nothing was run in Studio.

## 9. Owner decisions (2026-12-22) and plan for slices 3+

Decisions relayed from the owner:

- **Aim**: crosshair in third person (no first person in this game). Test with the crosshair first.
- **Draw visible to others**: yes. Presentation is local per client, so the server replicates a small authoritative
  draw state and every client animates the character from it (precedent: creature `AttackStamp`,
  `EldoriaCreatureAnim.client.luau`). Clear it on release, cancel, unequip and death.
- **Ammunition**: plain, war and fire arrow plus crossbow bolt as separate `Ammo` items (separate counters through the
  canonical inventory, session-only while save writes are OFF, #12). One fixed ammo id per bow (`weaponAmmo`), so
  no player-selectable ammo state yet. No grid rebuild.
- **Quiver**: own quiver models with three fill levels (empty, few arrows, full) per people; the fill level follows
  the arrow count (selection rule in the quiver spec). The existing `Quiver`/`Elf_Quiver` accessories stay as fallback for human and elf; the dwarf and orc quivers have no fallback asset (slice 3e must handle that).
- **Reachability**: the bow becomes reachable ONLY in Studio/test configuration, never in production: a server-side
  guard (`RunService:IsStudio()` plus an explicit constant, default off for published places) decides the
  `Combat.start({ bow = ... })` flag and the test grant. No upload, no production place.

Slices (one PR each, plan check with a clear OK, one worker at a time, acceptance by a separate advisor):

| Slice | Content |
| --- | --- |
| 3a | Server: Studio-only bow flag; hardening (draw state cleared on death/respawn/unequip/disconnect, `BowDraw` rate bound, cooldown consumed only by an accepted shot, one accepted release spends one arrow once, replay-safe); acknowledgement event; replicated draw attribute on the character; tests with fake clock. |
| 3b | Data: `Fire` and `War` arrows, `Bolt`, crossbow item (`weaponType = "crossbow"`, adapter routing to the bow path with its own draw time), Studio-only test grant (bridge `EldoriaGrantItem`/`EldoriaEquipTool`). |
| 3c | Presentation data: `ranged` pose sequence (draw, hold until release, release/recoil), `bow` and `crossbow` grips, validation exemption for the open-ended hold, frozen baselines, FK clearance. |
| 3d | Client: crosshair (screen centre), aim point from the camera, press to draw and release to fire (intent only), guard in `EldoriaCombat` (no `CombatSwing` for bows), local and remote draw animation from the replicated state. |
| 3e | HUD arrow counter and the quiver fill-level selection once the quiver models exist. |
| Q | Quiver models (separate asset PRs): human/bandit first, then elf, then dwarf and orc. |

### Slice 3a status (server only)

Implemented; evidence is Lune only. Bow remotes gated by config; owned identity and stale-draw enforced in unit
tests only; not verified in Studio. SC-03 stays open.

- **Switch**: `BowConfig.isEnabled(RunService:IsStudio())` is false for every live server; `TEST_ENABLED` can only
  close the bow in Studio. There is no production switch. Clients must not read `BowConfig` as authority.
- **Draw**: `BowDraw` is accepted for a living player who holds a bow Tool whose `_ItemId` is in the inventory ledger
  (`Inventory.has`, the ledger `Port.remove` spends from). It is bound to the character and that Tool instance. A second
  `BowDraw` during a valid draw is refused; a stale one is replaced. At most one request per 0.1 s is processed.
- **Release**: refused unless character, Tool instance, item id and ledger still match and the cooldown is over. This
  check reads current state and does not rely on signals. The draw is consumed first, then one arrow is spent, then the
  cooldown starts. A refused release costs nothing and ends the draw.
- **Attack gate**: `BowDraw` and `BowRelease` ask the same gate as melee (`Combat.setAttackGate`, the port installs
  `Movement.canAttack`): refused with `attack_locked` while blocking, rolling, recovering or guard broken. A release
  refused this way ends the draw and costs nothing.
- **Dodge**: an accepted dodge ends an open draw at once (`Combat.cancelDraw`, `cancelled` with reason `dodged`), so a
  shot cannot be charged through a roll. A refused dodge leaves the draw alone.
- **Shield**: block and bow share the right mouse button. Every ranged weapon (`RangedWeapon.isRanged`) must be
  `twoHanded`, which excludes an offhand shield, so there is no extra shield rule; a test checks every item.
- **Cancellation policy**: release, dodge, death, respawn, unequip or Tool swap, disconnect and expiry all go through one
  function that drops the draw, its listeners and timer, and the replicated attribute. A draw expires after 10 s or
  twice the bow's draw time, whichever is longer (placeholder, owner decision: how long may a player hold?).
- **Replicated state**: character attribute `EldoriaBowDrawStart` (server time of the accepted draw), nil when not
  drawing. Display only; the server never reads it back.
- **`BowState`** (server to owner only, exists only when the bow is enabled): `{ state, reason? }` with state
  `drawing`, `fired`, `rejected` or `cancelled`. A refused release of an active draw sends `cancelled` and `rejected`
  with the same reason. `rejected` is limited to one per 0.25 s and may be dropped, so a client must end its draw on
  `cancelled` or `fired`, not on `rejected`. A refused `BowDraw` (no active draw) sends only `rejected`, which may be
  dropped: a client starts its draw animation only on `drawing` and otherwise times out locally.
- **Not done**: request ids, a minimum draw time, aim angle limits, the nock origin, a Studio run with real signals.

Tests: `tests/shared/BowConfigCases.luau` (3), `tests/shared/BowDrawCases.luau` (16) and the changed
`tests/shared/CombatBowGateCases.luau`, all on the real `Combat.luau` with a fake clock, scheduler, signals, Tools and
ledger (`lune run tests/run.luau`). The bow start wiring of the port is covered by a source-text guard only; the dodge
wiring also by `tests/shared/PortMovementCases.luau` (real Port and Movement, stubbed Combat).

### Slice 3b status (data and Studio-only test kit)

Implemented; evidence is Lune only, nothing was run in Studio. SC-03 stays open.

- **Items** (all numbers are placeholders pending owner decisions): `HuntingCrossbow` (damage 18, draw 2 s, 240 studs/s,
  range 300, cooldown 1 s, `CrossbowBolt`, two-handed, 3x2) and the ammunition `WarArrow` (damage x1.5), `FireArrow`
  (x1.25) and `CrossbowBolt` (x1), stack 99. `Arrow` keeps its id as the plain arrow. `FireArrow` has no burn effect.
- **Unfireable for now**: a bow names ONE ammo id and none names `WarArrow` or `FireArrow`. They can be granted but not
  fired until a later slice adds ammo selection.
- **Ranged rule**: `RangedWeapon.isRanged` (`bow`, `crossbow`) is the one rule. The adapter sends both through the same
  strict validation and registers `weaponKind = "bow"`; `WeaponLoot.validate` rejects both as a row and as a class weight.
- **Test kit**: `EldoriaBowTestKit.server.luau` returns at once unless `BowTestKit.shouldGrant(RunService:IsStudio())`
  (the same `BowConfig` switch as the remotes). It runs in the sandbox, the hub and all four realms
  (`BowTestKit.grantsInRole`). It grants 1 `Shortbow`, 1 `HuntingCrossbow`, 1 `WoodenShield` (to test shield blocking, placed before the ammunition so the grid still fits), 1 `SpearHuman` (to test the spear throw, section 13; added with the throw), 1 `ElderStaff` (spell cast preview, [CASTING-ANIMATION.md](CASTING-ANIMATION.md)) and 40 of each ammunition
  through `EldoriaGrantItem`, once per player and session when `EldoriaLoadState` reaches `Ready`; never on `Failed`
  and never on a respawn. After a death the kit lies in the ground bag; rejoin for a new one. `unavailable` is retried
  (10 tries in total, 0.5 s apart, cancelled on leave); `full` or an error skips that entry; one warning per player.
  The kit does not equip anything. It fits the 10x6 grid next to the three starter tools.
- **Hub and realm** (owner 2026-12-22, to playtest the bow in the extraction run): `BowTestKit.grantsFor` grants there
  only without a transit nonce (`TransitWorld.joinNonce`), so a player who arrived by teleport gets no second kit. The
  kit travels as carried gear instead. This is not idempotency between places: every fresh join grants a new kit
  (acceptable while save writes are OFF), and an unreadable join counts as fresh. Studio teleport is unproven; if Studio
  cannot teleport, the nonce is always nil there and the rule is only defensive.
- **Effects on a run**: carried gear blocks neither a gate nor a realm start (`CARRY_GEAR`). Only the sandbox run slice
  (off as shipped) still refuses a start with the kit (`not_empty`). In a realm everything beyond the starter kit is
  extracted, so with the kit "nothing to extract yet" does not appear; death and "Abort run" lose the kit, and the
  return to the hub brings no new one.
- **Hub chest**: it accepts the kit, which takes up to 9 of its 20 stacks. An arrival may exceed the capacity; until it
  fits again, deposits answer `stash-full`.
- **Precondition for #12**: remove the kit (`EldoriaBowTestKit.server.luau`, `BowTestKit.luau`) before save writes are
  enabled, in the sandbox, the hub and the realms. A saved kit would be granted again in every session.

Tests: `tests/shared/BowTestKitCases.luau` (14, on the real `LoadReadiness.drive`, vendor Inventory and grid gate with a
fake scheduler) and new or changed cases in `SurvivorCoreAdapterCases`, `WeaponLootCases`, `CombatBowGateCases`,
`BowConfigCases` and `CatalogCases`. The server script itself is covered by a source-text guard only.

### Slice 3c status (pose data and visible prototypes)

Implemented; evidence is Lune only. **Nothing was seen in Studio.** The client that plays the pose is slice 3d.

- **Prototypes**: `RangedWeaponParts` (pure, keyed by `weaponType`) lists the parts of the bow (about 4.1 studs tall, 0.65
  deep: grip, two angled limbs, two tips, string) and the crossbow (3 long, 2.45 wide), each with position and rotation.
  `makeToolInstance` builds them when `RangedWeapon.isRanged` is true and there is neither an approved template nor a
  code mesh. There are no `WeaponDefs` rows, because those feed loot and catalog. The string part is rigid; the client
  shows a drawn one instead, see [Drawn string](#drawn-string-and-nocked-arrow).
- **Grips**: `bow` (pitch 0, `gripPosZ` 0.2) and `crossbow` (pitch 0, `gripPosZ` 1). `byType` has no roll, so limb and string
  directions come from the part rotations.
- **Hands**: the right arm holds the bow forward, the left hand draws from the string (key at half of the draw time) to
  the left cheek, with its elbow above the shoulder. Model draw length: 1.02 studs. The Orc has its own last key, see
  [Drawn string](#drawn-string-and-nocked-arrow).
- **State machine** (`RangedPose.transition`, total over 4 states x 5 events). `pending` is a flag beside the state, set by
  a press and cleared by the answer. "set/clear" is the flag:

  | State | press | ack | release | cancel | expire |
  | --- | --- | --- | --- | --- | --- |
  | idle | idle, set | drawing if pending, else idle | idle, clear | idle, clear | idle, clear |
  | drawing | ignored | ignored | releasing | idle | idle |
  | holding | ignored | ignored | releasing | idle | idle |
  | releasing | releasing, set | drawing if pending, else releasing | releasing, clear | idle | releasing, clear |

  Time, not an event, moves drawing to holding (draw time) and releasing to idle (0.25 s): `RangedPose.settle`. The map to
  `BowState` (slice 3d): `drawing` = ack, `cancelled` = cancel, local timeout = expire.
- **Sampler**: `RangedPose.evaluate(weaponType, state, elapsed, drawTime, from, shownFor)` returns `{ supported, samples, weight }`;
  the samples have the `MeleePoseDriver` format. The draw time is floored at 0.05 s (also for NaN, infinite, 0 and negative
  values). The hold is clamped at the last draw key. `from` is the pose shown when the state began (the client keeps
  what it really showed; `RangedPose.snapshot` is its offline form over the neutral hold): the recoil turns on top of it (so an early release is allowed and does not jump to the full draw), a cancel fades it out in
  0.2 s. Release marker at 0, End at 0.25 s. The crossbow has its own sequence (#184 T10, see Crossbow pose below); any other type answers `supported = false`.
- **Shared maths**: sampling and easing moved from `MeleePoseDriver` to `PoseSample`; both drivers use it. The melee case
  files are unchanged and pass.
- **Pop guard**: the melee guard is a test (`MeleeDriverCases`), not part of `MeleePoseData.validate`.
  `RangedPoseData.validate` checks the same 60 degrees per frame and field between adjacent keys at the 0.05 s floor. The
  simulated client loop (60 fps, 66 event orders, draw times 0, 0.1, 1 and 2 s) turns no joint more than 60 degrees in one
  frame, and less than 20 at a 1 s draw.
- **Body clearance** (approximate R15 boxes, frozen in `WeaponGripCases`): the string hand touches the body at most 0.009
  studs deep. The string forearm (0.7 of the blocky width) overlaps chest or head by up to 0.24, the bow forearm by up to 0.087.
- **Crossbow pose** (#184 T10; pose data only, no timing or server change; offline FK on the approximate R15 rig, **not seen in
  Studio**): `RangedPoseData.sequences.crossbow` has three draw keys (neutral, a lift at 0.5, the aim hold at 1) and a 0.25 s
  recoil. The torso turns 64 degrees right, the right fist holds the stock grip (`gripPosZ` 1, untouched) and the left fingers
  sit on the fore-end (handle z about -0.45). Aim off the straight-ahead line at the hold: 2.0 degrees, upright 1.4. The butt is
  only 0.4 behind the fist, so it is **not shouldered**: the FK case measures it 1.05 studs from the shoulder joint and 0.45
  off the chest, in front of the chest. The stock stays at least 0.1 from head and chest. Clearance minima (frozen, tolerance
  0.02): hands -0.02 and -0.026 (touch), left forearm -0.044, right forearm -0.111 (box overlap, inner side). Pop guard
  unchanged at the 0.05 s floor: both draw segments are 0.5 of the draw, so no field moves more than 60 degrees per frame
  (an 80 degree raise needs at least 0.45). Grip, ammunition and the 2 s draw time are the item's own. Tests: 3 cases in
  `WeaponGripCases` (crossbow), 1 pop-guard case in `RangedPoseCases`, the crossbow client case in `BowClientCases`.

Tests: `tests/shared/RangedPoseCases.luau`, `tests/shared/RangedWeaponPartsCases.luau` (7, one runs the real server builder on
Lune instances) and 4 new cases in `tests/shared/WeaponGripCases.luau`.

**Not verified**: the look of the prototypes and of every pose; the grip on a real R15 hand; the bow wrist, which the data
bends 60 degrees sideways at full draw; the forearm overlap above; the bow over the Animator pose while walking; welds in the real engine. The crossbow pose is offline FK only and was not seen in Studio. Without a request id a client cannot
tell the answer to an earlier press from the answer to the current one, and a `cancelled` for the previous shot also drops
a new pending press (the draw is then not shown; the server state is unaffected).

Acceptance notes (3c): the 0.24-stud forearm overlap is the open-ended hold pose, not a transient; retune the keys after the first Studio look. The `BowState` map above lists drawing and cancelled only: the
server also sends `fired` (accepted shot) and `rejected` (refused request, rate limited, sometimes nothing at all), so
the 3d client must clear a pending press on `rejected` and on a local timeout.

### Bow, crossbow and arrow meshes

Implemented, Lune-tested, **look unverified in Studio**. Ids and sizes: `CodeWeaponMeshes`. A crossbow or staff mesh is the
`Handle` itself. A bow keeps the prototype `Handle` (invisible) and grip; the mesh is welded to it, and one `String` part stands
where that model has its string. The clients read place and length of the string from this part, so prototype and mesh bows use
the same code. Arrow and bolt meshes are copied to `ReplicatedStorage.EldoriaAmmoMeshes`; `BowShot` carries `ammoId`, and without
a mesh the plain wooden arrow is shown. Enemies carry a bow only with `EldoriaEnemyRanged` (ENEMY-AI.md).

### Drawn string and nocked arrow

Presentation only: no draw time, server rule or message changed. **The look is unverified in Studio.**

- **String**: `src/client/BowStringView.luau`. While the string is held, the `String` part of the bow is transparent and two thin
  local parts run from the limb tips (Handle (0, +-1.95, 0.45)) to the `LeftGripAttachment` of the left hand, placed at `PreRender`.
  They copy colour, material, material variant, reflectance and shadow of the `String` part. The first version used Beams: a Beam
  has no material, so it showed the plain light colour next to the textured, shaded Fabric (cause read from the code and the
  owner's picture, the fix was not seen in Studio). `RangedPose.strung` says when: from
  the nock key (`draw.nock`, half of the draw time) on and in the hold; a draw seen late first finishes its 0.1 s blend.
- **Snap back**: at once on release, cancel, unequip, Tool swap, death, respawn and at the end of the pose. The view remembers the
  Tool it changed and restores the transparency it found. In a frame in which the Animator is throttled the arm is not posed, so
  the static string is shown. A bow or hand without the needed parts keeps its static string.
- **Empty quiver**: the own string is drawn without an arrow while none is left ([section 16](#16-the-arrow-leaves-the-string-own-prediction)).
- **Arrow**: one anchored local part without collision, built by `BowArrowView.newPart` like the arrow in flight, placed at
  `PreRender` with its tail on the string and pointing past the grip, also when a short draw puts its own middle past the grip (it
  used to turn round there). On release it leaves the string ([section 16](#16-the-arrow-leaves-the-string-own-prediction)). It lies **over the bow hand**, half the depth of the hand plus 0.06 above the
  middle of the grip; it used to run through hand and forearm. That height has one source, `BowIK.arrowHeight` (`Rig.arrow`):
  `BowIK` puts the fingers there and `EldoriaBow` hands it to `BowStringView.show`. Without a fit to the body the height is 0, because the
  keys hold the fingers at the middle of the grip.
- **Other players** get both, from their posed draw. The crossbow is unchanged, and the limbs do not bend.
- **Full draw of the keys** (block body, not fitted): the fingers are at (-0.48, 1.22, -0.94) in the root frame of the model, 0.11 studs from the cheek anchor (-0.4, 1.2,
  -0.87); the elbow is 0.27 above the shoulder. A key at 0.75 of the draw lifts the elbow early, so that the forearm
  passes below the head and no joint exceeds the pop guard.
- **Orc keys**: on its body scales (width 1.25, height 1.1, depth 1.15, head 0.92) the shared key misses the anchor by 0.35, so
  `RangedPoseData.forRace` gives it its own last key ("bow/Orc"). That still misses by 0.23: closer keys put the broad
  hand or forearm into the head. At the nock its fingers are 0.35 beside the string, so the string appears bent there. Both
  only matter where the draw is not fitted (next section).

Tests: `BowClientCases` (bow string cases: endings, throttling, missing parts, other players), `RangedPoseCases`, bow block of
`WeaponGripCases`.

### Draw fitted to the body

Presentation only: no draw time, server rule or message changed. **The fitted draw is Lune only, not seen in Studio.**

The keys are joint angles for the default block body. Measured in Studio on 2026-12-24, real avatars have other joint offsets: there the
string hand missed the cheek by 0.5 to 0.63 studs and the arrow pointed 26 to 49 degrees off. `BowIK` (pure, `src/shared/Eldoria`)
therefore solves both arms for the body at hand.

- **Measuring**: `EldoriaBow` reads the joint frames, the head size, `LeftGripAttachment`, the `RightGrip` weld and its Tool grip at
  every draw, also when the pose layer of the last draw still runs; own and other characters alike. A body without one of them, a
  turned joint frame, a bow model without a `String` part and the crossbow keep the keys.
- **Targets**, by draw fraction: from `draw.solve` (0.25) to `draw.nock` (0.5) the weight of the solve rises from 0 to 1 with the
  fingers at the resting string (0.45 behind the Handle). Then they go to the cheek anchor, (-0.4, -0.4, -0.87) in a head of 1.2 studs, scaled with
  the head. The arrow lies on the line along the aim through the fingers; the bow stands square to it and lower by the height of the arrow
  over the hand (0.25 studs on the avatar, 0.56 to 0.68 on block and tall bodies). It is as far out as 98.5 % of the arm
  reaches along that line; at the nock only as far as the left hand reaches too.
- **Aim pitch, own character only**: bow, arms and arrow follow the pitch of the camera, at most 30 degrees up or down, smoothed with a time constant
  of 0.08 s (`BowIK.followPitch`) and starting level at each new pose. Torso and head stay as keyed. The pitch is not replicated, so other
  players are still seen aiming level. Bodies without a fit and the crossbow do not follow it. When aiming down the bow elbow
  turns outward, off the chest.
- **Wide hands** (wider than 0.7 studs: block, block Orc and tall body) are drawn to a point up to 0.14 studs left of the cheek anchor, so less of the hand is
  in the head. Real avatars go to the anchor itself. The way outward shortens the draw, so it is cut where less than 1.2 studs would
  be left between fingers and bow, **measured along the aim**. That happens only on the block body at the upper limit (0.11 at +30).
- **Torso and head stay as keyed.** Elbows are hinges with a fixed bend side: bow elbow down, string elbow out and a little down. The
  string wrist turns up to 50 degrees, the bow wrist takes the rest: 49 to 78 degrees at full draw and up to 84 on the way, at +-30 degrees pitch 47 to 85
  and up to 93 (keys at full draw: 64 to 72).
- **Straight ahead** means the HumanoidRootPart. No race stance turns the LowerTorso, but the Animator may (walking): the arms undo that
  turn up to 30 degrees. At 20 degrees every body still aims; at 30 to the left the left arm gets too short on the way (7 degrees off).
- **Blending**: the solved pose replaces the key sample inside a blend (`sample.target`), so a second draw and a draw seen late run
  into it. The release is not solved: its keys are offsets on the pose shown, so it recoils from the pitched pose, which does not follow the
  camera any more.

| Check (5 measured bodies, 4 races) | Limit | Result |
| --- | --- | --- |
| Fingers to cheek anchor at full draw, avatar / block and tall bodies | 0.15 | 0.00 / 0.14 |
| Arrow off the aim, nock to full draw, pitch -30, 0 and +30 | 3 degrees | below 0.1 |
| Full draw along the aim, pitch -30 to +30, shortest | 1.2 studs | avatar 1.51, Orc avatar 1.77, block 1.20, block Orc 1.25, tall 1.93 |
| Turn of a joint per 1/60 s frame, draws from 0.05 s, second and late draws, camera jumps between -90 and 90 | 60 degrees | 57 (11 to 15 at a 1 s draw) |
| String hand in head or torso, avatar / block and tall bodies | frozen 0.05 / 0.26 | 0.03 / 0.24 |
| The same at +-30 | frozen 0.05 / 0.28 | 0.04 / 0.27 |
| String forearm (0.7 of its width), avatar / block and tall bodies | frozen 0.03 / 0.21 | 0.02 / 0.18 |
| The same at +-30 | frozen 0.06 / 0.21 | 0.05 / 0.19 |
| Bow forearm (0.7 of its width) in the torso, level, then +-30 | frozen 0.14 / 0.23, then 0.17 / 0.3 | 0.13 / 0.22, then 0.16 / 0.30 |
| Middle of the arrow (0.12 thick) to the bow hand / to the bow forearm (0.7 of its width) | at least 0.05 / -0.01 | 0.06 / 0.00 |

The 1.2 studs hold for the pairs of race and body the game shows: the Orc keys on the Orc scales, the shared keys on the others. The Orc keys on the
plain block body, a pair that does not occur, leave 1.09 studs at +30 even without any way outward.

**Known costs**:

- On the block and tall bodies the string hand sinks deeper into the head box than with the keys (0.24 against 0.07 studs). Their
  hands are 1 to 1.25 studs wide and the anchor lies 0.27 before the face; the keys stayed clear because they missed the anchor.
- The forearm of real avatars is deeper than their hand, so the arrow still touches the forearm: 0.06 studs into its rounded box (0.7 of the width), its middle
  up to 0.08 into the full one.
- At +-30 degrees a limb of the bow touches the box of block bodies on the way (up to 0.13 studs); on the avatars it stays 0.24 off.

Tests: `tests/shared/BowIKCases.luau` (16) on the bodies of `tests/shared/BowRigs.luau`, three cases with the real client scripts in
`BowStanceCases`, and the string, pitch and reticle cases of `BowClientCases`. **Not verified**: everything in the engine, in particular the look of wrists and
elbows with real meshes and armour, the arrow over a real hand, the feel of the pitch and its smoothing, and the frame cost with eight archers.


### Robelior four-race bow measurements

The Lune check in `BowIKCases.luau` reads the registered Robelior kits
for the male Human and modular Orc and the registered Elf and Dwarf
figures. Every figure draws `Shortbow`, `BowElfYew` and `BowOrcHorn`
using their registered grip and resting string position. It samples 31
poses from nock to full draw at 60 Hz and 13 aim pitches from −30° to
+30°. The table takes the worst result across the three bows per race.

| Race | Max. fingers to cheek anchor (studs) | Max. arrow angle to aim | Shortest full draw (studs) | Min. arrow centre to bow hand (studs) | Min. arrow centre to full / 70% forearm box (studs) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Human | 0.0141 | 0.028° | 1.4991 | +0.0600 | −0.0520 / +0.0184 |
| Elf | 0.0000 | 0.028° | 1.4114 | +0.0600 | −0.0326 / +0.0402 |
| Dwarf | 0.1400 | 0.034° | 1.6405 | +0.0600 | −0.0884 / +0.0422 |
| Orc | 0.1400 | 0.028° | 1.3849 | +0.0600 | −0.0758 / +0.0289 |

The wide-hand offset accounts for the 0.14 studs at the Dwarf and Orc
cheek. The arrow centreline clears the bow hand and the reduced forearm
box, but enters the full forearm box for every rig. The trace measures
2.6 studs of the arrow axis at 0.05-stud intervals and does not include
the arrow radius, the visible forearm shape or armour. The test freezes
the measured full-box overlap as a regression limit. Studio is required
to judge visible clipping.

**Studio check.** Use a disposable game-enabled place with the normal
race assembly and the Studio-only bow test kit. Start with the same
Shortbow on all four figures. Confirm the equipped figure and model,
then capture side and three-quarter views from nock through release
at level, up and down aim. Compare the arrow, bow hand and arm armour
first on Dwarf and Orc. Repeat for the registered Elf and Orc bows.
With a second client, check the observer view at level aim and arrow
release separately. The existing camera pitch is local to the archer.
This check exercises the actual Tool and the running bow client.

### Slice 3d status (bow client, Studio test runs only)

Implemented; evidence is Lune only. **Nothing was seen in Studio.** SC-03 stays open.

- **Files**: `src/client/EldoriaBow.client.luau` (input, reticle, poses) and the pure modules `BowIntent` (what is sent when) and
  `BowAim` (screen centre to world point) in `src/shared/Eldoria`.
- **Inert without the remotes**: the script waits with `ChildAdded` (no yield, nothing loaded, no GUI, no input) until `BowDraw`,
  `BowRelease`, `BowState` and `BowShot` (section 12) all exist. A live server never creates them, so there it only listens. It does not read
  `BowConfig`.
- **Scope**: active only while the held Tool's `_ItemId` is a ranged item (`RangedWeapon.isRanged`). `EldoriaCombat` returns for
  such a Tool: no `CombatSwing`, no swing, no default slash.
- **Input**: left mouse button down sends one `BowDraw`; button up sends exactly one `BowRelease`, in a confirmed draw or, for a
  tap, before the answer.

  | Phase | press | button up | cancel | `drawing` | `fired`, `cancelled` | `rejected` | 1 s without answer |
  | --- | --- | --- | --- | --- | --- | --- | --- |
  | idle | `BowDraw`, requested | - | - | adopt or end | idle | idle | - |
  | requested | nothing sent | tap: shot, closing; else - | - | adopt or end | idle | idle | idle |
  | open | nothing sent | shot, closing | free release, closing | adopt or end | idle | stays open | - |
  | closing | nothing sent | - | - | after a tap: ignored once; else adopt or end | idle | idle | idle |

  **Tap** (button up while requested): the release is sent at once, with the aim of that moment, because the server handles `BowDraw` and
  `BowRelease` in order. It is a shot at about 30 % (speed and damage) that **costs one arrow** and starts the cooldown; no draw pose is shown. Exactly
  one `drawing`, that of this tap, is then ignored, also when the button is down again; `fired`, `cancelled`, `rejected` and the
  timeout end that. A tap sends **nothing**, and its `drawing` is ended for free as below, when the press was cancelled before the button
  came up (list under Cancel), when the tool cannot be used at that moment, or during the local cooldown. The crossbow does the same with bolts.

  "Adopt or end" holds for every other `drawing`, also a late one: with the button held and the tool usable the phase becomes open and the
  pose starts; otherwise a `BowRelease` without a target point is sent, which the server refuses as `invalid_aim` and which
  ends its draw without ammo or cooldown. So *press and hold again before the first answer* takes over the draw of a press
  that did not shoot (cancelled, or a tap in the cooldown); after a tap that shot, that press is lost. The pose never starts on a press. The pending flag of the client lives in `BowIntent`; `RangedPose` gets `press` and
  `ack` together when a draw is adopted.
- **Known cost**: a press while a release is unanswered (one round trip after a shot or a tap) is not sent later; the player has
  to press again.
- **Cancel** (free release): unequip, Tool swap, death, respawn, window focus lost, text box focused, a free cursor (Alt or a visible
  `EldoriaCursorPanel`; with touch and gamepad only the panel, see [CONTROLS](CONTROLS.md)), `EldoriaBlocking`, and an `EldoriaActionLockUntil` in the
  future. Checked every frame while the button is held; the button must be pressed again afterwards.
- **Aim**: a ray through the viewport centre. The raycast starts where the ray passes the character, so nothing between camera and
  character is hit; the own character is excluded. No hit gives the point at `weaponMaxRange`. A point that is not finite is
  not sent (the draw then ends for free). `Humanoid.CameraOffset` is (2, 0.5, 0) while a ranged Tool is held and zero otherwise.
  `EldoriaMovement` stays the only writer of the character's rotation.
- **Reticle**: a dot and four thin lines, visible while a ranged Tool is held, dim while a request or draw is open and during the
  weapon cooldown. The lines close in with the draw, from 9 to 5 pixels off the dot, and open again when it ends. That part follows
  the shown pose, so a body that cannot be posed keeps them open. The camera offset does not change with the draw. Not seen in Studio.
- **Pose**: one layer of order 100 on `CharacterJointWriter.forCharacter`, the order of the melee swing: over the crouched upper body
  (50), under the crouch legs (110, which the bow does not key), the block arm (150) and the roll (200). A character holds
  one Tool, so bow and melee layers do not overlap. The writer's own frame drives the pose.
- **Hand-over**: the neutral start of a draw is the pose below the layer (`RangedPose.resolve`), not the fixed neutral hold: the
  ready stance of the race, the crouch or the Animator pose. Every change of state (draw, draw again during the recoil or fade,
  release, cancel) goes on from the pose of the last frame; a release or cancel before the first frame shows nothing. Another
  player's draw that is seen late blends in on the clock of this client.
- **Ready stance**: a held bow or crossbow that is not drawn takes the race's stance, see [Ready stance per race](#ready-stance-per-race).
- **Other players**: `EldoriaBowDrawStart` on their character plus the `_ItemId` of their Tool; the time in the draw is
  `GetServerTimeNow()` minus the attribute, faded in over 0.05 s (0.1 s out of a pose still shown). At most 8 at once within 150 studs of the camera
  (`RangedPose.allowsRemote`). Limits: a draw refused by these bounds, or seen before the body has streamed in, is not
  retried until the next draw; the attribute clears alike for a shot and a cancel, so a cancelled draw also shows the recoil.
- **Crossbow**: input, reticle and, since #184 T10, its own pose (offline FK only, not seen in Studio).
- **Arrow visual**: in flight since B3 (section 12, placeholder part), on the string see
  [Drawn string](#drawn-string-and-nocked-arrow).
- **Expedition run**: the test kit is granted in the sandbox only (slice 3b). A bow in an Expedition run needs the separate kit-in-run
  change; this slice does not touch the kit.

Tests: `tests/shared/BowIntentCases.luau` (13, pure rules) and `tests/shared/BowClientCases.luau` (the `bow client` cases: the real client scripts, the real
joint writer and pose modules on fake Instances, input and clock, plus source guards).

**Not verified**: everything in the engine. In particular the camera offset (also against walls and in crouch), the reticle position
against the real aim ray, the look of the own and of other players' draws, whether a click with an equipped Tool arrives with
`gameProcessed = false`, the order of real deferred signals, streaming, the timing of `BowState` under real latency, and the
hit point compared with the gravity arc.

**Note for testers (first Studio test, not a broken aim)**: since B2 (section 11) the server raises the launch, so within reach the
reticle point is where the arrow lands. Do **not** aim higher at a distance, except beyond about 291 studs. Four things can still look like broken aim:

- **Short draws lob.** A tap leaves the Shortbow at 54 studs/s and reaches about 36 studs on the level. Anything farther is out of
  reach: the arrow goes up steeply and falls short.
- **Sky or nothing under the reticle.** The arrow flies along the camera pitch (level for a level camera), straight at the point, and drops: at full draw it lands after about 60
  studs. A real target at about 291 studs or more is treated the same way (horizon rule, section 11).
- **Far ground or background under the reticle.** The arrow is aimed at that far point and starts high, so it flies over a creature that
  stands near the line of sight, also when the reticle is only just beside it (table in section 11).
- The own arms follow the camera pitch only up to 30 degrees, those of other players not at all, and with the crossbow nobody's. The arrow in flight is
  a plain placeholder part (section 12).

With `Bow.AimCompensation` off the server shoots straight at the point and gravity pulls the arrow below it. Calculated for the
Shortbow at full draw: about 3 studs at 50 studs and about 12 studs at 100 studs.

Not in scope: production enablement, saving ammo (#12), trading, ammo loot and crafting, player-selectable ammo.

### Ready stance per race

Presentation only. No draw time, server rule, draw key or aim direction changed: at full draw every race shows the same data, except the Orc with
the bow ([Drawn string](#drawn-string-and-nocked-arrow)), fitted to its body ([Draw fitted to the body](#draw-fitted-to-the-body)).

| Race | Bow in hand | Crossbow in hand |
| --- | --- | --- |
| Human | upright, bow low in front and slightly canted, left hand beside it | across the hip, muzzle low |
| Elf | upright and side-on (torso 38 degrees), bow nearly vertical, left hand drawn back at the chest | side-on, muzzle up |
| Dwarf | bent 30 degrees, bow slanted over the lead knee, arms close | bent, level in front of the belly |
| Orc | hunched, bow off to the right, left arm wide | hunched, slung low across the body |

- Data: `RaceGuard.bows` (4 races x 2), read with `RaceGuard.bow(race, type)`. It is a table of its own: `RaceGuard.get` stays nil
  for both types, because nothing swings from it. Both hands work, so `RaceGuard.shield` is nil: a worn shield keeps no arm up.
- Client: the guard layer (40) of `EldoriaRaceGuard`; it goes by the type of the item, `SwingObserver` still ignores ranged Tools.
  The legs are the race's combat legs ([MELEE-ANIMATION](MELEE-ANIMATION.md), Combat legs). The torso turns to the side of the draw (bow
  left, crossbow right), so the same foot is ahead and the feet stay down for the whole shot while standing.
- Running: the free left hand of the bow swings along (30 % of the stance), both hands stay on the crossbow. No stance while sneaking.
- The muzzle of a ready crossbow points to the left across the body, about 53 (Elf) to 73 degrees (Dwarf), not asserted by a test: the arms cannot hold the fore-end of
  a low crossbow that points ahead. The draw turns it to the target.

Tests: `tests/shared/BowStanceCases.luau` (the real bow, guard, movement and writer scripts), standing on the combat legs, block and
Studio-measured legs, the Orc also at its body scales. In the ready stance bow and crossbow stay 0.15 studs off torso, head, legs and
floor; forearms and hands (0.8 of their block width) sink at most 0.15 into them; the left fist is within 0.1 of the fore-end (0.75
for the Orc arms without the Orc body scales, a body the game does not show). From the ready stance to the full draw and back the weapon
never enters the body, the arms sink at most 0.3 (box overlap). No joint turns more than 60 degrees per 1/60 s frame.

**Not verified in Studio**: the look and feel, other players, real meshes and armour, slopes. Not checked: arms against the weapon
or each other, the clearances while running or crouched, frames that are not 1/60 s.

## 10. Ballistics (B1): pure arc simulation and drag per ammo

Implemented; evidence is Lune only, **nothing was run in Studio**. The bow stays Studio-only (section 9) and SC-03 stays open.

**What landed**

- `src/shared/SurvivorCore/systems/Ballistics.luau`: the arc loop of `Combat.simulateArrow` as a pure module. No require, no
  Instance, no service; the raycast is passed in. It returns the raw raycast result, the impact position and the path.
  `Combat.simulateArrow` calls it and still does the Model and Humanoid lookup. The server stays the only hit authority.
- **Same flight as before without drag.** Fixed time step `step / speed` and the arithmetic order of the old loop. A test compares
  impact, waypoints and every ray exactly with a copy of the old loop over 1200 random shots.
- **Drag.** Optional ammo field `ammoDrag` (`k`, 1/stud): the speed falls by `exp(-k * distance)`. The factor is applied after each step for
  the length of that step, so the drag itself does not depend on the step size. `SurvivorCoreAdapter.ammoFields` accepts 0 to
  0.01 (`AMMO_MAX_DRAG`) and rejects the ammo, and the bow that needs it, for anything else.
- **Step cap.** Drag makes a flight need more raycasts: the time step is fixed, so a slow arrow covers less per step. Measured against the
  flat step count (`maxRange / StepSize`), straight up at 300 studs:

  | Shot | Factor |
  | --- | --- |
  | any speed, no drag (limit `1 + sqrt(2)`) | 2.41 |
  | Shortbow, no drag | 2.29 |
  | HuntingCrossbow at the drag limit 0.01 | 3.44 |
  | speed 1000 (adapter limit), gravity 80, drag 0.01 | 9.9 |
  | worst speed for drag 0.01 | about 12 |

  The cap is 16 times the flat count and at most 4800 raycasts. It is a safety stop, not a proven bound over all values the
  validator accepts, and Config can change gravity, range and step size. Every real bow with every ammo item stays below a quarter of it, also at the drag
  limit (tested). A flight that runs out of steps is a miss at its last position with a closed path.
- **Bad numbers.** A non-finite input, a zero direction or a step of 0 or less is a miss at the origin without a raycast.

**Values are open.** All ammo items have `ammoDrag = 0`, so no shot changes; values are chosen after a playtest. Estimates, not
measured: about 0.001 per stud is the order of magnitude of a real arrow. The research estimate for it is 27 % less speed and 37 % more drop at
300 studs, and next to nothing below about 80 studs. This simulation gives other figures for a level Shortbow shot at 0.001: about 5.5 % more drop at
80 studs and about 24 % more at 300 (the gap to the research figure of 37 % is probably vertical drag, which the research estimate ignored), where the horizontal speed is 29 % lower. Use the simulation when tuning.

**Lessons from other projectile libraries** (research reports only, the repositories were not opened by the implementer; no code copied, no dependency added)

- FastCast2 and Vetra: taken is the idea of short raycasts joined end to end, with the drag model as data per projectile.
  Own rules on top: no gap and no nudge between the rays, a hard limit per flight, and a simulation that is testable without the engine.
- SwiftCast is LGPL: nothing copied.
- Deliberately not taken: Mach-dependent drag tables and the Magnus effect (no use at bow speeds), parallel actors (one short loop per
  accepted shot, rate-limited by the cooldown) and skipping steps by distance (LOD; it would change what is hit).

**Next.** B2 is section 11. B3 (visible arrows) is section 12. Piercing and bouncing are
not in B1; they come with B4, when something uses them.

Tests: `tests/shared/BallisticsCases.luau` (14 cases). **Not verified**: real `Workspace:Raycast` behaviour, server cost, and how a shot with drag feels.

## 11. Aim compensation (B2): the reticle point is where the arrow lands

Implemented; evidence is Lune only, **nothing was run in Studio**. The bow stays Studio-only (section 9) and SC-03 stays open.

**What landed**

- `Ballistics.solveLaunch(origin, target, speed, gravity)`: pure, returns a unit direction and a status. The heading is always the
  direct one, only the pitch is raised.

  | Status | Meaning | Direction |
  | --- | --- | --- |
  | `exact` | an arc through the target exists | the lower of the two arcs |
  | `out_of_range` | no launch angle reaches the target at this speed | 45 degrees + half the direct pitch: the arc that gets farthest along the line to the target; it falls short |
  | `degenerate` | not finite, target at the origin, or negative gravity | the direct direction; it is NaN when the target is exactly at the origin or a point is not finite, so the caller must keep its own |

- `Combat.onBowRelease` uses it when `Bow.AimCompensation == true` (strict boolean, default `true` in `CombatConfig`), with the same
  speed (draw and ammo) and gravity (`ammoDrop`) as the flight. Validation, rate limit, cooldown and ammo spend are unchanged and come first. A
  `degenerate` result keeps the direct shot and never refuses, because the arrow is already spent.
- An aim point less than 0.01 studs from the arrow's origin has no usable direction. `Combat` then shoots along the character's `LookVector`,
  as before B2, and does not call the solver.
- **Horizon rule**: an aim point at 97 % of the bow's range or more (`HORIZON_FRACTION` in `Combat`) gets the direct shot, exactly as with the
  flag off. The distance is measured from the arrow's origin (1.5 studs above the root). The range is `weaponMaxRange`, else
  `Bow.MaxRange`, else 300; the ammo's own `ammoRange` does not count, because the client does not aim with it. For the current 300 studs the
  limit is 291 studs. Reason: with nothing under the reticle the client sends the end of its range, 298.5 to 301.5 studs from the origin,
  and such a shot should stay level, like a normal bow aimed at the horizon.
- With the flag off every ray equals the B1 shot exactly (tested). The arrow starts at the same place in both cases. The client is unchanged;
  it still sends only a point, and the server alone decides the hit.

**Limits**

- **Real targets at about 291 studs or more are not compensated.** The server cannot tell them from an empty view.
- **There is a jump at the limit.** Level, full draw: a point at 290 studs starts the arrow at 22.9 degrees and is reached; a point at
  292 studs starts it at 0 degrees and it lands after about 60 studs.
- **`maxRange` is arc length.** `exact` ignores it. A level full-draw Shortbow shot now reaches every point the compensation still covers (the old
  gap of 8 studs at 300 studs cannot occur any more, that shot flies direct). Weaker draws can still end early: at 80 % draw the
  arrow passes a point at 290 studs at a distance of about 14.5 studs.
- **Obstacles.** The arc is higher than the line of sight, so a branch or a ceiling above that line can stop the arrow.
- **Drag is not compensated (deferred).** All ammo has `ammoDrag = 0` today. A test fails as soon as an ammo item gets drag while the flag is on;
  drag compensation has to be added first.

**Nothing under the reticle.** The horizon rule applies: at every draw the arrow starts level (0.3 degrees for a level camera 3 studs above the
root), stays low and lands after 18 to 62 studs. The 45-degree lobs of the first B2 version are gone here.

**What remains: far ground or background under the reticle.** An aim point inside 97 % of the range is still compensated, also when the
player really meant a creature close to the line of sight. Simulated for the Shortbow aimed at flat ground (height 0) 200 studs away,
arrow starting at 4.5 studs:

| Draw | Launch pitch | Highest point | Height at 20 studs | Height at 50 studs | Flight ends at |
| --- | --- | --- | --- | --- | --- |
| 0 % (tap) | 44.4 | 13.4 | 13.3 | landed | 41 |
| 25 % | 44.4 | 26.8 | 19.8 | 26.6 | 96 |
| 50 % | 44.4 | 46.3 | 21.8 | 39.1 | 176 |
| 75 % | 21.7 | 23.3 | 11.6 | 19.1 | 200 |
| 100 % | 13.4 | 15.4 | 8.7 | 13.2 | 200 |

Pitch in degrees, the rest in studs. In plain words: a near miss beside a creature 20 studs away, with a hill 200 studs behind it, passes
about 9 studs above the ground at full draw and about 22 at half draw.

**Decision (proposed by the implementer, not yet confirmed by the owner)**: the default stays `true`, with the horizon rule. Remaining option after a Studio test: also limit the client's point without a
hit to a nearer distance (a later client change). That would change only the empty view, not the far ground above. Setting
`Bow.AimCompensation` to `false` still gives the direct shot everywhere.

Tests: `tests/shared/AimCompensationCases.luau` (16 cases) and the Combat case in `BallisticsCases.luau`, which runs with the flag on and off.
**Not verified**: everything in the engine, in particular the real camera ray, the feel of the lob, and arcs under trees and roofs.

## 12. Visible arrows (B3): nearby players see the flight

Implemented; evidence is Lune only, **nothing was run in Studio**. The bow stays Studio-only (section 9) and SC-03 stays open.
Presentation only: the server has decided the hit before the message is sent, and no client answers it.

**Server**

- Remote `BowShot`, server to client only, no handler. `Combat.start` creates it together with the other bow remotes and only when
  `options.bow == true`. The port asserts that all four exist exactly when the bow switch is on.
- `Combat.onBowRelease` sends it once per accepted shot and recipient, after the ammo spend and the flight, and before
  `CombatResult` and the damage. A refused release sends none.
- Payload `{ path, speed }`: the simulated waypoints (at most 48; a longer path is thinned out evenly, first and last point stay) and the launch
  speed in studs/s. It names neither the shooter nor the ammo. A path that is not finite, or a speed of 0 or less, is not sent.
- Recipients: the shooter, and every living player whose root is within `Bow.ShotBroadcastRadius` (default 250 studs; anything but a finite
  number of 0 or more counts as 250) of the first **or** the last point. A player near the middle of a long flight only is not told.
- The rules are the pure module `src/shared/SurvivorCore/systems/ShotBroadcast.luau`; `Combat` collects the positions and fires.
- The message goes out before the damage, so a player (only possible with FriendlyFire on) who dies from this arrow receives it too.

**Client**

- `src/shared/Eldoria/ShotPath.luau` (pure): `validate` checks types, finite numbers, the caps and speed > 0 and copies the payload;
  `positionAt` gives position, direction and end for a time. The speed along the path is constant and the flight takes
  `min(length / speed, 1.5 s)`.
- `src/client/BowArrowView.luau`: one anchored part per shot without collision, query or touch, moved on `Heartbeat` and turned along the
  current segment. At most 16 at once; one more takes over the part of the oldest. A part is destroyed at the end of its path and by `stop()`.
  The frame listener exists only while something flies. A shot is ignored when the camera is more than 300 studs from every waypoint
  (checked once, at the start).
- `EldoriaBow.client.luau` connects the remote to the view (since section 16 with the own prediction) and starts when all four remotes exist. Nothing calls `stop()` today: the
  script lives as long as the client.

**Honest gaps**

- **Placeholder visual**: a thin brown box of 2.6 studs. No arrow mesh, trail, impact effect or arrow that stays in the target, and the same for
  bolts.
- **Damage comes before the visible arrow.** It is applied at the release, so health bar, reaction and death of the target do not wait. Only the shooter's own
  hit effects and `arrowHit` wait for the arrival ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md#outcome-of-a-hit-attacker-and-victim)).
- **1.5 s cap.** A longer flight is shown faster than it is, so that it still ends at the impact. Gravity and drag do not change the
  shown speed.
- The server's path starts above the root, not at the bow. Section 16 hides that for the bow; the shooter of a crossbow still sees the bolt one round trip after
  the release, above the root.
- Recipients are chosen once: whoever walks into range later does not see that shot.

Tests: `tests/shared/BowShotCases.luau` (13) and four cases in `tests/shared/BowClientCases.luau` (the real view on fake Instances, plus source
guards). **Not verified**: everything in the engine, in particular the look and size, replication and latency, streaming, and the frame cost.

## 13. Thrown spears (T1): throwing a one-handed spear

Implemented; evidence is Lune only, **nothing was run in Studio**. SC-03 stays open. Requirements FR-030, FR-031 and FR-033; decisions ADR 0005,
0009, 0010, 0021 and 0022. Owner wish: throw a spear that is held in the hand.

**Gate.** The same Studio-only switch as the bow: `Port.startCombat` passes `throw = bowEnabled`, and `Combat.start` creates the `SpearThrow` remote only
for `throw == true` (strict), together with `SpearShot` (section 14). A live server has no such remote until #12, SC-03 and SC-07 allow it. The port asserts that both exist exactly when
the switch is on.

**Who decides what**

- **Client** (`src/client/EldoriaSpearThrow.client.luau`): key `X` (gamepad: D-pad up) with a one-handed spear in the hand starts the wind-up (section 15) and 0.2 s later sends one point, the world point under the screen centre
  at that moment (`BowAim`, up to the aim range). It is silent with a text box focused, a free cursor, a raised shield, an action lock or during a melee swing, and inert without `SpearThrow`, `SpearShot` and `CombatResult`.
  A dot marks the screen centre while such a spear is held.
- **Combat** (`onSpearThrow`): attempt rate, living character, finite point, held Tool by `_ItemId` and worn item (`Port.isWorn`), swing time,
  the plan of the provider, and last the attack gate (action `throw`). The flight uses `Ballistics.solveLaunch` and `simulate` with the horizon rule of section 11 for the aim range. The target rule is that of the arrow: mobs,
  other players only with `FriendlyFire` (off). The damage goes through `applyDamage` with source `throw`.
- **Provider** (`EldoriaServer`, installed with `Port.setThrowProvider`; without it every throw is refused). `prepare` changes no inventory: it checks the item
  (`SpearThrow.canThrow`), leaving or travelling, the **worn piece the held Tool stands for** (`HandTools.matches`: slot and stack id) and the bag limits, and takes
  the damage from the record of exactly that piece (`WeaponInstances` `swing`). `commit` grounds the impact and drops that piece through
  `InventoryCommands.dropWornAt` and `Port.dropWorn`, the same code as the drop command, with its limits, its restore and its reports.

**Worn spears only.** A weapon in the hand is a worn piece (slot `weapon1` or `weapon2`), not a stack of the backpack. Only the one in the hand is thrown: a better spare in the
backpack or a second worn spear stays, and a Tool that no longer matches its slot is refused (`not_owned`). After a throw the hand is empty; nothing is equipped from the backpack.

**Order and costs.** A refusal before the flight costs nothing: no swing time, and a healing use goes on, because the attack gate that ends it is asked last. An accepted throw starts the swing time that melee also uses, so a throw is no extra attack between two
swings. Then comes the flight, then the spear leaves its slot, and only then the damage. A failed commit costs the swing time and has ended a healing use,
but deals no damage. Without ground the spear stays in the hand. When only the bag could not be made, the spear goes back into the **backpack**, not into the hand, and is spilled as a ground bag when the backpack is full.
A repeated request meets the swing time and after it needs another spear in the hand. There is **no** operation id and **no** exactly-once or durability claim: inventory, bags and
records are session state, and the drop keeps its known "UNKNOWN loss" case.

**Placeholders** (`src/shared/Eldoria/SpearThrow.luau`, owner decision pending, no playtest)

| Value | Number |
| --- | --- |
| Damage | 1.0 x the melee damage of that spear (rarity, roll and wear included) |
| Swing time after a throw | 1.5 s |
| Speed, gravity | 90 studs/s, 80 studs/s^2 |
| Aim range | 60 studs; farther points (from 97 %) fly direct |
| Arc cap | 120 studs |
| Processed requests | one per 0.1 s |

The two-handed halberd cannot be thrown.

**Only a shield stops it.** Arrows, bolts and thrown spears are blocked by a raised shield only, never by a sword: also not by the directional sword guard, whatever
it guards, because a projectile has no attack direction (owner decision; test "Projectiles: ..." in `PortMovementCases`, real Combat, Movement and Port hook).

**Where the spear lands.** A thrown spear is not lost (owner decision): it sticks in the ground below the impact and can be picked up again. Arrows and bolts vanish. The spear is
a ground bag of its own kind `thrown`; the search starts one stud back along the flight, so a spear that hits a wall lands in front of it.
The search ignores the thrower, the creature that was hit and other bags; another creature under the impact can still count as ground.
Without ground within 60 studs below, nothing is thrown away (`not_thrown`). The limits (ADR 0021):

- at most **3** lying spears per owner, counted apart from the 3 ordinary drop bags, and **40** bags of all kinds; beyond that the throw is refused before the flight.
- it disappears after **300 s**. When 40 bags are reached, spill and drop bags go before it; only a new death body (or, by the rule, another thrown spear) can evict it.
- anyone may take it, with its state: rarity, damage roll and wear go to whoever picks it up (docs/WEAPON-ITEMS.md), into the backpack; it has to be equipped again.
- the item is in the bag from the throw on (nothing can get lost in the air), but the bag is hidden and refuses every pickup until the flight time is over.
- the prompt opens the loot window like every bag. The look is the model of the spear, leaning 25 degrees back towards the thrower, its point 0.15 studs deep in the ground (`STUCK_DEPTH`) so that the 0.7 stud head shows above it; if it cannot be built, a bag.

**Test it (Studio only).** The Studio-only test kit grants one `SpearHuman` (it is no loot-only item: the chests also roll spears, but rarely). Open the backpack with `B`, right-click the spear and choose "Equip", close the backpack, draw it with `1` or `2`, aim at a mob and press `X` (the cursor must be locked); the spear flies, damages the target and sticks in the ground for 300 s; take it (prompt) and equip it again. In a live server there is no `SpearThrow` remote and `X` does nothing.

**Not in T1**: a throw animation (added by T2b, section 15), the visible flight and its impact sound (added by T2a, section 14), a message for a refused throw (the reason is only in `CombatResult`), a different damage type.
Since T2b the melee client knows the 1.5 s: a click in that time shows no swing (section 15).

Tests: `tests/shared/SpearThrowCases.luau` (all but the flight cases of section 14), and cases of the throw or the worn drop in `EquipmentOwnerCases`, `InventoryCommandsCases`, `WeaponBindingCases`,
`PortMovementCases` and `BowClientCases`.

**Not verified** (all of it needs Studio): the look of the stuck spear (depth, lean, meshes, templates) and its prompt, real raycasts, the place of the bag on slopes, stairs, water and roofs, the feel of the aim without a shoulder camera, whether key `X`
arrives with `gameProcessed = false`, how the Tool leaves the hand and the hotbar refreshes after a throw, and everything under real latency.

## 14. Visible spears (T2a): nearby players see the flight

Implemented; evidence is Lune only, **nothing was run in Studio**. The same mechanism as the arrows of section 12, and the same Studio-only switch as the
throw. Presentation only: the server has decided everything before the message is sent, and no client answers it or sends a cosmetic event.

**Server**

- Remote `SpearShot`, server to client only, no handler. `Combat.start` creates it together with `SpearThrow` and only for `throw == true`. The port asserts
  that it exists exactly when the switch is on.
- `Combat.onSpearThrow` sends it once per accepted throw and recipient: after the commit (the spear left the player) and before
  `CombatResult` and the damage. A refusal and a failed commit send none.
- Payload `{ path, speed, itemId, userId, blocked }`: the simulated waypoints (at most 48), the flight speed (90 studs/s) and the item that flies. The commit removes the Tool first,
  so the item id has to come with the message. `userId` names the thrower since T2b, for the throw pose and the start at the hand (section 15).
  `blocked` (boolean, display only) is true when a shield stopped the spear, guard break included, and false for an open hit, a dodge and a miss. The hit is decided before the
  message, so nothing about the throw changes. `BowShot` has no such field.
- Point cap, finite check, recipients and radius are those of the arrows (`ShotBroadcast`, `Bow.ShotBroadcastRadius`). The rate is bounded by the swing time
  of the throw (1.5 s per player).

**Client**

- `src/client/SpearFlightView.luau`: checks the payload with `ShotPath.validate`, and the item with `SpearThrow.canThrow` and its `WeaponDefs` row; an unknown item, the halberd or
  another weapon shows nothing. It shows the real mesh of the item when `src/client/WeaponVisualCache.luau` has copied it (from a held Tool with
  `EldoriaVisualStatus` `CodeMesh`, on any player character; scripts, trail, attachments and welds removed), otherwise it builds the spear from `WeaponDefs.prototypeParts`. All parts are anchored and massless without collision, query or touch and move on
  `Heartbeat` along the path, head first.
- At most **8** at once; one more removes the oldest. A flight is ignored when the camera is more than 300 studs from every waypoint. A spear is destroyed at the end of its path,
  and all of them when the own character is removed (respawn, leaving).
- `EldoriaSpearThrow.client.luau` starts when both remotes and `CombatResult` exist. The thrower sees the same flight from the same message; the flight is not predicted, and the held spear stays until that message arrives (section 15).
- Where a spear lands, the existing cue `arrowHit` plays at the end of the flight like every `arrowHit`: silent beyond 120 studs (for the thrower beyond 450), 0.1 s gap, 4 voices, so not everyone who sees a flight hears it (no new asset). There is no sound for the throw itself.
  A flight with `blocked == true` ends without it: the shield has its own sound ([COMBAT-FEEDBACK](COMBAT-FEEDBACK.md)).

The server destroys the thrown Tool before `SpearShot` arrives. To close that gap `EldoriaSpearThrow` welds an
unanchored copy from `WeaponVisualCache` into the hand (saved `Tool.Grip`) and removes it on `SpearShot` or when the
throw ends (refusal, timeout, accept, death, character removal). No copy without a cached mesh. **Unverified in Studio.**

**Honest gaps**

- **Damage precedes the visual landing.** It happens at the throw, so a creature reacts up to 1.33 s before the spear arrives. The stuck spear appears after the flight time (section 13), on the server clock: replication can make it a little early or late.
- **Items with a mesh** fly as the plain prototype parts when this client never saw that item in a hand (and after a failed mesh preload). The mesh is taken to point to -Z like every code mesh; not seen in Studio for spears.
- **Held release.** The thrower sees the flying spear 0.2 s and one round trip after the key. For that round trip the arm holds the release pose with the spear in the hand.
  The flight then starts at the hand and joins the server's path within 12 studs, or up to 28 when the thrower was moving (section 15). The middle of the spear follows the path, so its head is 2.4 studs
  ahead: it reaches into the target for the last frames.
- A spear that ends in the air at the arc cap plays the hit sound there too, and so does a dodged one (a dodged arrow is silent).
- The flight does not depend on the thrower: when that player leaves, it ends by itself (at most 1.5 s).
- As with the arrows, a player who dies from this spear (only with FriendlyFire on) receives no `SpearShot`, and recipients are chosen once.

**A spear that stays stuck** (owner decision, done): the flying spear of the client still ends at the impact; the stuck one is the visual of the server's ground bag and is the item to pick
up (section 13). It stands on the ground below the impact, not in a wall or a body.

Tests: three cases in `tests/shared/SpearThrowCases.luau` (plus the gate and wiring cases), seven `spear flight` cases and the two spear client cases on the start and the source guards in
`tests/shared/BowClientCases.luau`. **Not verified**: everything in the engine, in particular the look, replication and latency, streaming, the sound and the frame cost.

## 15. Throw pose (T2b): wind-up, release, follow-through

Implemented; evidence is Lune only, **nothing was run in Studio**: every statement about look and feel is open. The same Studio-only switch as the throw.
Presentation only: the server decides the throw and does not know the pose. The only server change is `userId` in `SpearShot`.

**Pose data** (`src/shared/Eldoria/ThrowPoseData.luau`, pure). Overhand, right hand, upper body only: legs and `LowerTorso` go on standing or walking.
A module of its own, because `MeleePoseData` describes swings (hit delay, a weapon in the hand until the end).

| Key | Time | Pose |
| --- | --- | --- |
| start | 0 | the pose below (ready stance of the race) |
| `Windup` | 0.13 s | torso turned right, fist beside and above the head, shaft forward, left arm ahead |
| `Release` | 0.20 s | torso turned left, arm nearly straight, shaft level |
| follow-through | 0.31 s | empty hand down in front of the body |
| `End` | 0.50 s | the pose below |

All times are **placeholders**, the 0.2 s release included. The raise is Linear and needs no key between.

**Own throw** (`EldoriaSpearThrow.client.luau`, `src/client/ThrowPoseView.luau`)

- `X` starts the wind-up. At 0.2 s everything is checked again (same Tool in the hand, alive, no shield or action lock, cursor locked or, with gamepad and touch, no panel open, no text box) and the point under
  the screen centre **at that moment** is sent, once. If a check fails, or the Tool, the life or the freedom to attack is lost earlier, nothing is sent and the pose fades out in 0.15 s.
- The send does not wait for the pose. A body without the R15 joints throws without one.
- After the send the pose **holds at the release** and the spear stays in the hand. The **own `SpearShot`** starts the follow-through and hides the held spear in the same moment (`LocalTransparencyModifier` of its parts; this client only), with or without a pose.
  The follow-through is over 0.3 s later. Losing the spear after the send is the expected outcome and ends nothing.
- `CombatResult` (source `throw`) closes the throw. Accepted without a `SpearShot` ends the held pose and hides the spear too. Refused, or neither message within 0.6 s of the send, fades the pose out and the spear is still there; a timeout after the shot
  counts as accepted. The answer counts only while one is awaited. A shot that arrives after the timeout still hides the spear.
- A hidden spear stays hidden until the Tool leaves the character; answer and removal may come in either order. A refusal, death, removal of the character and putting the Tool away show it again at once.
- `X` is ignored while a throw is open, during a melee swing, and when the release would fall into the 1.5 s after an accepted throw or one that could not land (`not_thrown`), which costs the same time.
- A pose also ends on death, removal of the character, a raised shield, an action lock and when another Tool is taken.
- **Lock against melee**: from `X` to the answer the character attribute `EldoriaThrowing` is true. The own client sets it, it does not replicate, and the server never reads it. `EldoriaCombat` then starts no
  swing and drops a buffered click. For `ok` and `not_thrown` it also records the 1.5 s in the swing gate, so a click in that time shows no swing that the server would drop.

**Other players**. Joint Transforms do not replicate. `SpearShot` now carries the `userId` of the thrower; a client accepts only a whole finite number of a player it knows. That character then plays the throw
**from the wind-up key on**, blended out of its live pose in 0.1 s, while the clock runs: neither the release nor the flight is delayed. Limits as for bow draws: 8 poses, 150 studs.

**Joints**. One layer of order 100 on the shared `CharacterJointWriter`, over the ready stance and the crouched upper body, under shield arm (120), block (150) and roll (200). It is not a `swing()` for the other layers.

**Start of the flight** (`SpearFlightView.show(payload, from, released)`). The spear starts where the hand is (its middle 2 studs ahead of the fist, as held) and joins the server's path within 12 studs, counted along the path. Direction, end and duration are the
server's. The own spear starts at the hand of the moment the message arrives, still in the release pose; the first own `SpearShot` of the open throw may use the wider limit below. A hand that is missing or more than 6 studs off the path (lag, teleport) is ignored; the spear then starts above the root as before.

The own hand at the release may be up to **14 studs** off, because the root has moved on while the message was under way: 0.3 s at a sprint of 30 studs/s = 9, 2 for the grip, 3 for the reach of the hand. From an offset of 6 studs on, the spear joins the
path after twice the offset (at most 28 studs), so it never flies slower than half its speed (45 studs/s) and stays ahead of a sprinting thrower. On a path shorter than that the offset is used up at its end, and its part ahead is cut to half the
path length: the end point wins, and the spear may then start behind the hand. Above about 0.3 s of latency at a sprint the offset is over 14 studs, and the spear starts on the path, behind the thrower's back; so does one after a teleport.

**Clearance rule** (offline R15 model, `tests/shared/ThrowPoseCases.luau`). Strikes keep the weapon 0.62 studs (0.2 + model error 0.42) off torso and thighs. The ready stances hold the spear closer than that
(Dwarf 0.51, Elf 0.52, Human 0.54), so no motion out of them can. The rule is therefore: the **whole** span from the wind-up to the release keeps 0.62; the raise and every fade back stay at least as clear as
min(0.62, that stance), tolerance 0.01. Always: ground 0.72, head 0.42, handle roll at most 45 and turn below 90 degrees per 1/60 s. Checked from the neutral hold and all four stances, the Orc on both body scales.
**Not** checked there: shield, armour, real meshes, the crouch below the pose.

**Honest gaps**

- **`X` shortly after a melee swing**: once the swing pose is over, about 0.63 - 0.78 s after its start, the spear's swing time of 0.85 s still runs on the server. The wind-up is shown, the throw is shown up to the follow-through, the request is refused, the spear is back in the hand. No message. The same for every other refusal.
- There is no request id. An answer more than 0.6 s after the send is ignored; if another throw is already waiting then, it is taken for that one.
- The arm holds the release pose for one round trip (section 14). The server removes the Tool before it sends the shot, so the held spear can be gone a frame before the flying one appears. After 0.6 s without either message the pose fades; a later shot starts at the hand of that moment.
- **The arm settles twice.** After the follow-through the pose fades into the ready stance of the spear while the Tool is still in the character, so the empty hand returns to the spear guard; it drops only when the server has taken the Tool. Known, left as it is.
- For other players the Tool is removed and the flight appears in two messages; between them one frame without or with two spears is possible.
- The arms do not follow the camera pitch: the shaft points level ahead whatever the aim.
- No sound for the throw itself.

**Open owner decisions**

1. **Wind-up for others**: they see it only from the accepted throw on, so practically the blend, the release and the follow-through. A real wind-up needs a message or attribute from the server at `X`. Default: leave it out.
2. **Where the hand holds the spear**: 0.4 studs from its butt (`gripPosZ` 2, the grip of the thrust). A thrown spear is held near its middle. Default: leave it.
3. The 0.2 s release and all other times.

Tests: `tests/shared/ThrowPoseCases.luau` (8), the `spear throw` cases, four `spear flight` cases (hand, moving thrower, short paths, steep arc and limits) and the source guards in `tests/shared/BowClientCases.luau`, and the payload case in
`tests/shared/SpearThrowCases.luau`. **Not verified**: everything in the engine, in particular the look on real avatars and with race bodies, the order of Tool removal, `SpearShot` and `CombatResult`, latency, streaming, other players and the frame cost.

## 16. The arrow leaves the string (own prediction)

Implemented; evidence is Lune only, **not seen in Studio**. Presentation only: no server rule, remote, intent or hit changed. Bow only; crossbow and spear are as before.

The arrow on the string used to vanish at the release, and the flying one appeared a round trip later above the root, behind an archer who walked on.

**Own shot** (`EldoriaBow.client.luau`, `BowArrowView`, `src/client/ShotLead.luau`)

- At the release one arrow leaves the place where it lay on the string, straight toward the aim point. A draw too short for an arrow on the string starts it over the grip of the bow.
  It stops at the aim point or at the first obstacle of a client raycast and waits there. None is shown for an abort, without an aim point, during the local cooldown or without a bow model.
- Speed: `ShotPath.launchSpeed`, the server's formula (0.3 to 1.0 of the bow's speed with the draw). It is a mirror; a test compares it with the real `Combat`. The draw time counts from the moment `BowDraw` was **sent**,
  not from the answer `drawing`: the server counts from the arrival of `BowDraw` to that of `BowRelease`, so the latency cancels out. A request that is taken over keeps its first send time. Pose and reticle still start with the answer.
- **Empty quiver.** The bow connects no `SyncInventory` listener (a second one could swallow the queued join sync meant for `EldoriaClient`). `EldoriaClient`'s first listener feeds `src/client/BowAmmo.luau` with a copy of each payload; the bow reads it, and keeps a refusal "ammo" as its own local zero, cleared by the next sync, never in the UI's table. "Known" means a sync arrived, even an empty one. After the first sync a missing item means 0; before it the count is unknown and the shot is predicted. The ammo is the weapon's own
  (`weaponAmmo`, bolts too); a weapon without one needs none. `cancelled` with the reason `ammo` sets it to 0 until the next sync. At 0 the release is still sent, because the count may be out of date, but no arrow is shown and the
  release sound waits for `fired`. It then plays once; a refusal, 1 s without an answer, a new release or a new body drops it.
  The same count, asked in every frame, hides the arrow on the own string during the draw; the string itself is still drawn. The HUD says "No arrows" or "No bolts" (`Loc`
  keys `combat.no_arrows`, `combat.no_bolts`), at the press that sends `BowDraw` or, when the count was unknown or out of date, at the refusal `ammo`; the same note at most
  once in 3 s. `BowAmmo.warnEmpty` asks, `EldoriaClient` shows it (`BowAmmo.install`). It has no sound.
- **Local cooldown.** It starts with `fired`, so it ends up to a round trip after the server's, and a release in it may still be accepted. The release of an open draw is therefore sent, but silent and
  without an arrow; the sound is owed as with an empty quiver and plays on `fired`. A tap in it is not sent (section 9, slice 3d): one that the server would already accept is lost.
- The next `BowShot` after the own `fired` whose path starts within 12 studs of root + 1.5 **at the release** takes the arrow over. The tolerance covers a sprint or dodge that the server sees late.
- **Lead** = time since the release, at most the duration of the path. The path is sampled at the lead. An arrow ahead of it holds still until the path has caught up, then joins it within 0.15 s;
  it never moves backwards. The end of the path always removes it, also when it had flown past the server's impact or the path was over before the answer came.
- **One lead per shot** for the arrow, the hit effects and `arrowHit`: `ShotLead` keeps the first answer, whichever script asks first. A shot is known by first point, last point and speed, because the path in `BowShot` is
  thinned out and the one in `CombatResult` is not.
- `cancelled`, `rejected`, 1 s without an answer and a new or removed body take the arrow away without an effect. Unequipping or a cancel after the release does not: the shot is under way.

**Other players' shots** start at the nearest arrow on a string, or one that left it at most 0.5 s ago, within 10 studs of the start of the path (never the own one), and join the path in the same way. The timing is that of the path (lead 0).

**Honest gaps**

- **Phantom arrow.** Until the first `SyncInventory` a release without arrows shows one, with its sound, for a round trip, until `cancelled`. The same for every other refusal, at any time. Until then the string shows an arrow too. The quiver of other players is not known, so their string always shows one.
- **Remote viewers** see the hit effects of another player's shot at the server's hit, before the arrow they see lands, and get no `arrowHit` for it (it hangs on the shooter's `CombatResult`). Known, not changed here.
- The predicted flight is straight, the server's is an arc. On a lob (short draw, far target) the arrow swings up onto the arc when the answer comes.
- There is no request id. An own shot that is not recognised (more than 12 studs off, or later than 1 s) is drawn like any other, and the predicted arrow may stay beside it until its 1 s is over.
- `BowShot` does not name the shooter: of two archers side by side the arrow may leave the wrong bow, and a crossbow bolt may leave the string of a bow next to it.
- A creature still loses its health at the server's hit, before or after the shown arrival.

Tests: the `own arrow`, `empty quiver`, `bow shots` and `shot lead` cases in `tests/shared/BowClientCases.luau`, the launch speed in `tests/shared/BowShotCases.luau`, the timing of effects and sound in
`tests/shared/CombatFeedbackCases.luau`. **Not verified**: everything in the engine, in particular real latency, the look of the hold and the join, raycasts against real obstacles, and other players.
