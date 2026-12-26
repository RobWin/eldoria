# Openable doors and window shutters

Generic system: tag a Model `EldoriaOpenable`. Server: `src/server/EldoriaDoors.server.luau`. Client animation:
`src/client/EldoriaDoors.client.luau`. Rules (pure, tested): `src/shared/Eldoria/OpenableRules.luau`.
No persistence: every openable starts as its `Open` attribute says (default closed) after a server start.

## Model contract

- Model with CollectionService tag `EldoriaOpenable`; set `ModelStreamingMode = Atomic` when streaming is on.
- One or more BaseParts named `Leaf*` (anywhere below the model). The server forces `CanCollide` and
  `CanQuery` to false on them. Leaves should be Anchored.
- Hinge: an `Attachment` named `Hinge` inside each leaf. The leaf rotates about that attachment's Y axis.
  Without it the leaf rotates about its own centre. Attribute `HingeSign = -1` on a leaf mirrors the swing.
- Attribute `SlideDistance` on a leaf (studs): it slides along the attachment's Z axis instead of turning (drawers).
- Attribute `Doorway = false` on the model: a lid or drawer, so a player beside it never keeps it from closing.
  The server must register such a model in `src/server/ContainerAccess.luau`, otherwise it stays shut (fail closed).
- Optional part `Collider` (direct child): the closed door body. Closed: `CanCollide` and `CanQuery` true;
  open: both false, always together, because SurvivorCore combat rays (`systems/Combat.luau`) ignore
  `CanCollide`. A model without `Collider` blocks nothing.
- Optional attributes on the model: `Open` (initial state), `Range` (studs, default 10, max 30),
  `Cooldown` (seconds, default 0.5), `OpenAngle` (degrees, default 90; shutters ~100), `OpenSeconds`
  (tween time, default 0.4), `Label` (prompt object text).

## Behaviour

- The server creates a ProximityPrompt (ActionText Open/Close, key E) on the first leaf and owns `Open`.
- A toggle is refused when the requester is dead, out of range, inside the cooldown, or when closing
  while a living Humanoid is in the doorway (collider box, or the model bounds without collider).
- The client tweens leaves from `Open`; on join or stream-in it applies the state without a tween,
  cancels an old tween on change and disconnects when the tag is removed. Leaf motion is client-only,
  the server view of the leaves stays closed (they never collide, so this does not matter).
- `PlayerInteract.luau` (SurvivorCore) uses its own BillboardGui and does not touch ProximityPrompts or
  this tag, so the two do not conflict.

Runtime behaviour is unverified in Studio.

## Containers in the wooden houses

At server start `src/server/HouseContainers.luau` puts containers (cupboard, chest, crate, barrel, drawers) and plain
furnishings (crockery shelf, tool rack, bucket and broom) into every house of `tools/studio/vr_woodhouses.luau`. Nothing
is saved in the place. It runs after the treasure chests of `EldoriaLootChests`, whose places and every `ChestSpot` stay
free. Places without loot chests (hub) get none.

- Layout: `src/shared/Eldoria/HouseLayout.luau` (pure, seeded): back to a wall, way in free, front reachable from the
  door. At most 3 containers per house and 150 per server; small rooms (houses e and f) mostly hold one. Shapes:
  `src/shared/Eldoria/HousePieces.luau`, at most 8 parts each, placeholders until there are meshes.
- Use: E opens and closes (this system), N searches while it is open (`src/server/LootContainerService.luau`, the same
  authority as the treasure chests: guards, grant bridge, refill after 180 s).
- Access (`src/server/ContainerAccess.luau`): opening, closing, searching and every single grant need a free line from the
  player's head to the container (characters, non-colliding parts and the container itself do not count), the player in
  the room of the house (between its walls, stricter than the footprint with its eaves) and on the front side. Treasure
  chests need the free line only. The prompts still show through walls; a refused press gives a red message.
- Loot (`src/server/HouseLootRules.luau`, placeholder numbers): 35 % empty, 55 % one common item, 9 % two, 1 % one weapon
  or armor piece. An empty one stays empty until the refill. What does not fit stays inside.
- Guards: `RealmLayout.guardOfHouse` (GuardSite of the house, its site, or a LootContainer marker in it). Opening is always
  possible, searching only after the fight. Two different guards in one house lock it for good: fix the markers.

Evidence: Lune tests only (`HouseLayoutCases`, `LootContainerCases`, `RealmLayoutCases`,
`tests/studio-tools/housecontainers.test.luau`); not run in Studio.
