# Controls and the input layer

Status: keyboard, mouse and gamepad, 2026-12-28. Checked with Lune tests on fake input contexts only; **nothing of it was run in Studio** (that includes the gamepad use of the inventory).
On-screen touch buttons are a later slice and use `EldoriaInput.trigger`.

## Key map

Source: `src/shared/Eldoria/InputMap.luau`. Mouse buttons are not in it: they need the `gameProcessed` flag of `UserInputService`.

| Action | Context | Keyboard and mouse | Gamepad |
|---|---|---|---|
| attack, use | - | left mouse button (`Tool.Activated`) | R2 (the engine activates the Tool) |
| `bowDraw` | Gameplay | left mouse button (in `EldoriaBow`) | R2, hold and let go |
| `block` | Gameplay | right mouse button (in `EldoriaBlock`) | L2 |
| `sprint` | Gameplay | LeftShift | L3 |
| `stance` (crouch) | Gameplay | LeftControl | R3 |
| `dodge` | Gameplay | V | B |
| `throwSpear` | Gameplay | X | `special` |
| `castSpell` | Gameplay | Q | `special` |
| `special`: cast with a staff, throw with a spear | Gameplay | - | D-pad up |
| `nextSpell` | Gameplay | T | D-pad right |
| `hotbar1` to `hotbar9` | Gameplay | 1 to 9 | - |
| `hotbarPrevious`, `hotbarNext` | Gameplay | R, F | L1, R1 |
| `inventory` | Menus | B | D-pad down |
| `quickHeal` | Menus | G | D-pad left |
| `crafting`, `quests`, `character` | Menus | C, L, K | - |
| `tutorial`: switch of the mission tutorial (only acts while the starter mission runs) | Menus | Y | - (the selectable card button: Select, then A) |
| world prompts (not in `InputMap`) | - | E (ProximityPrompt default) | X (default) |
| `achievements`, `realmExit` | Menus | J, H | - |
| `back`: close the panel opened last | Back | - | B |
| `itemsUse`: use or equip the selected stack; loot window: take one of the selected entry | Items | - | X |
| `itemsRotate`: rotate the selected stack; loot window: take all | Items | - | Y |
| `itemsPrevious`, `itemsNext`: selection to the previous or next open items window | Items | - | L1, R1 |
| `map` | own context of `EldoriaNavigation` | M, Tab | - |

Never bound: A (jump), X and Y (prompts), Start and Select (Roblox). The one exception is the context Items for X and Y, because the
prompts are off while it is on. `InputMapCases` fails on those, on a key used twice in contexts
that can be on together, and on a changed keyboard key.

## Contexts

`src/client/EldoriaInput.luau` creates four `InputContext`s of Roblox's Input Action System, all with `Sink = false`:

| Context | Off while |
|---|---|
| `EldoriaGameplay` | a panel tagged `EldoriaCursorPanel` or a registered panel is open, a text box has the focus, the Roblox menu is open, or a button is selected with the gamepad |
| `EldoriaMenus` | a text box has the focus or the Roblox menu is open. Its D-pad entries are also off while a button is selected: the D-pad moves the selection then |
| `EldoriaBack` | no registered panel is open, and as `EldoriaMenus` |
| `EldoriaItems` | no items window (inventory grid, equipment, loot) is open, and as `EldoriaMenus`. Never on together with Gameplay |

- A context that goes off ends what is held: the listeners get `released(true)`. The key has to be pressed again afterwards. For the
  bow that is a cancel, not a shot.
- So sprint, dodge and the hotbar keys do nothing with an open panel (before, they did).

## Inventory, equipment and loot with a gamepad

On a PlayStation pad A, B, X, Y are cross, circle, square, triangle.

| Button | Inventory and equipment | Loot window |
|---|---|---|
| D-pad, left stick | move the selection (Roblox), cell by cell in the grid | entry by entry |
| A | what a left click does: select, move, merge, deselect; on an equipment slot equip or take off | take the stack |
| X | use or equip the selected stack | take one |
| Y | rotate the selected stack | take all |
| L1, R1 | previous or next open window, left to right | the same |
| B | close inventory and equipment | ask the server to close |

- With the loot window beside the open grid, X and Y act on the grid while the selection is in it, otherwise on the loot window.
- Opening a window does not take the selection out of another items window. The redraws of the equipment and loot windows build their
  buttons anew and select the same slot or place again.
- Prompts: `EldoriaInput` is the only writer of `ProximityPromptService.Enabled`. It is false while the input is a gamepad and an
  items window is open; the old value comes back when the last one closes or is destroyed and when the player takes another device.
- On a small screen the grid moves off the view while the loot window is open; nothing in it can be selected meanwhile.
- A hint line with the PlayStation symbols shows only with a gamepad: one more row in the grid window, the existing hint line in the
  loot window. Mouse and touch layouts are unchanged.

## For scripts

- `on(name, pressed, released?)`, `trigger(name)` for on-screen buttons, `mode()` (`"mouse"`, `"gamepad"`, `"touch"` from
  `UserInputService.PreferredInput`), `panelOpen()`, `cursorLocked()`.
- `aimReady()`: a cast, a throw or a shot may start. With a mouse the cursor must be locked, with gamepad and touch no panel may be
  open (`MouseAim.aimReady`). The aim is the centre of the screen in all modes.
- `registerPanel({ frame, close, first?, items? })`: Back closes the panel, and with a gamepad its first button is selected when it opens.
  `first` names another one: the realm exit starts on "Stay". `items = true` marks the inventory, equipment and loot windows (context
  Items, L1/R1, prompts). Registered: inventory, equipment, loot, crafting, quests, character sheet, look,
  achievements, realm exit, settlement and map.
- New keys go into `InputMap`. No `ContextActionService`, no `InputAction:Fire`.

## Known limits

- Not registered for Back: race selection (has its own B), dev shop and test picker.
- The crafting, quests, character, achievements, realm exit and map windows have no gamepad button yet; the menu comes with the
  on-screen buttons.
- No gamepad button drops a stack; the Drop button of the grid can be selected. The hint lines show PlayStation symbols on every pad,
  and a switch between gamepad and mouse while the grid is open changes its hint row at the next open, resize or snapshot.
- With R2 the engine also activates the Tool while the bow is drawn; `EldoriaCombat` ignores ranged Tools.
