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
