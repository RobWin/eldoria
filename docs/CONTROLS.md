# Controls and the input layer

Status: keyboard, mouse, gamepad and touch, 2026-12-28. Checked with Lune tests on fake input contexts. The keyboard was smoke-tested in
Studio (menus, Back, map, sprint, sneak). **No real gamepad and no real touch screen was tried**; the touch HUD was only smoke-run in Studio's device emulator (iPhone 14, landscape: HUD shown, a tap latches sprint, the menu opens).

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
| `map` | own context of `EldoriaNavigation` | M, Tab | - |

Never bound: A (jump), X and Y (prompts), Start and Select (Roblox). `InputMapCases` fails on those, on a key used twice in contexts
that can be on together, and on a changed keyboard key.

## Touch

`EldoriaInput.mode() == "touch"` (from `PreferredInput`) is the only criterion for it. `src/client/EldoriaTouchHud.client.luau` draws the
buttons; places and sizes are in [HUD-DESIGN](HUD-DESIGN.md#7-touch-hud). Thumbstick, camera and jump button are the default ones of Roblox.

| Button | Action | How |
|---|---|---|
| Angriff | `attack` (touch-only, no key) | `Tool:Activate()`, so the same listeners as for a click; with directional combat always the first direction |
| Spannen / Schuss, in place of Angriff with a bow or crossbow | `bowDraw` | tap draws, the next tap shoots |
| Block | `block` | as long as the finger is on it |
| Sprint | `sprint` | tap on, tap off; gold while on. Ducken switches it off |
| Rolle, Ducken | `dodge`, `stance` | tap |
| Zauber or Wurf, Weiter | `special`, `nextSpell` | only with a staff (both) or a throwable spear (Wurf) |
| Heilen | `quickHeal` | tap; shows the number of healing items or the cooldown |
| Weapon button (short name of the held item, "Waffe" with an empty hand) | `hotbarNext` | tap draws the next worn weapon or tool; empty slots and the slots 4 and 5 are skipped. No button for `hotbarPrevious` and none to put the weapon away |
| Menü (also with a gamepad) | list: Inventar, Handwerk, Karte, Quests, Charakter, Erfolge, Verlassen | `trigger`; entries without a listener in this place are left out |

- **A tap on the world still swings a melee weapon.** The engine activates the held Tool for it (`Tool.Activated`), and this is kept on
  purpose: tools for harvesting work like that too. It never draws a bow. Both ways share the cooldown and the locks of `EldoriaCombat`.
- With a gamepad the button Menü is reached through the UI selection of Roblox (View/Select button).

## Contexts

`src/client/EldoriaInput.luau` creates three `InputContext`s of Roblox's Input Action System, all with `Sink = false`:

| Context | Off while |
|---|---|
| `EldoriaGameplay` | a panel tagged `EldoriaCursorPanel` or a registered panel is open, a text box has the focus, the Roblox menu is open, or a button is selected with the gamepad |
| `EldoriaMenus` | a text box has the focus or the Roblox menu is open. Its D-pad entries are also off while a button is selected: the D-pad moves the selection then |
| `EldoriaBack` | no registered panel is open, and as `EldoriaMenus` |

- A context that goes off ends what is held: the listeners get `released(true)`. The key has to be pressed again afterwards. For the
  bow that is a cancel, not a shot.
- So sprint, dodge and the hotbar keys do nothing with an open panel (before, they did).

## For scripts

- `on(name, pressed, released?)`, `trigger(name)` for on-screen buttons, `mode()` (`"mouse"`, `"gamepad"`, `"touch"` from
  `UserInputService.PreferredInput`), `panelOpen()`, `cursorLocked()`.
- `bindButton(name, button)`: an on-screen button of an action (`InputBinding.UIButton`), down while the finger is. `latch(name, button)`: tap =
  press, next tap = release. Both end as interrupted when the button is hidden, the context goes off, the window loses the focus or
  `PreferredInput` leaves touch; `interrupt(name)` does it for other reasons (Tool change, death, a refused draw).
- `isHeld(name)`, `listened(name)`, `gameplayAllowed()`, `windowOpen()`, `onChanged(fn)` for what a HUD shows.
- `aimReady()`: a cast, a throw or a shot may start. With a mouse the cursor must be locked, with gamepad and touch no panel may be
  open (`MouseAim.aimReady`). The aim is the centre of the screen in all modes.
- `registerPanel({ frame, close, first? })`: Back closes the panel, and with a gamepad its first button is selected when it opens.
  `first` names another one: the realm exit starts on "Stay". Registered: inventory, crafting, quests, character sheet, look,
  achievements, realm exit, settlement and map.
- New keys go into `InputMap`. No `ContextActionService`, no `InputAction:Fire`.

## Known limits

- Not registered for Back: loot window, race selection (has its own B), dev shop and test picker.
- The crafting, quests, character, achievements, realm exit and map windows have no gamepad button of their own, only the menu.
- A gamepad press that arrives before `PreferredInput` leaves touch counts as a touch press and is interrupted once.
- With R2 the engine also activates the Tool while the bow is drawn; `EldoriaCombat` ignores ranged Tools.
