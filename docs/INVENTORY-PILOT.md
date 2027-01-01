# Responsive inventory pilot · #637

## Ownership and scope

FR-023, FR-049, FR-136, FR-137 and QR-012/021. BB-036 owns the screen, BB-048 the snapshot projection and BB-059 the inventory gate (ADR 0022). Reuse native widgets plus UiKit, Loc, EldoriaInput and InventoryProtocol. The existing EldoriaInventoryGrid owns the remote listener, validation, state and throttle. InventoryCommands and the equipment owner remain authoritative. The pilot registers an alternate view within EldoriaUI. No changes to server decisions, persistence or remotes. The opt-in Studio visual applier stamps the existing armor folder with its exact equipment-view identity.

The #447 concepts and the private Robelior v1 design package informed the square grid cells and selection/compare flow. Stacks use UiLayout.footprintRect over the authoritative x/y and already-rotated width and height. Both grid axes can scroll, and the comparison and Equip action stay independent. The landscape panel uses up to 60% of its safe width. On wide layouts the backpack, character/equipment and selected comparison are side by side. On narrow layouts the Equipment tab shows the R15 figure and totals alongside the selected item and fixed action. Equipment slot rails scroll independently with 48 px buttons. Keep icons, foil, color, text and action bounds separable. Use the real item icons or UiKit's fallback. The Robelior mockup and browser prototype use sample state. The live pilot adopts the palette, slots, persistent gold focus and the 200/110/180 ms open/press/select timings with reduced-motion bypass. A native frame and stroke stand in for the private 9-slice art while Roblox asset IDs await approval.

The panel distinguishes carried realm inventory from the actual Hub backpack and points to the existing settlement chest. The protocol's secured flag describes a restricted stack and is not a receipt. Confirm return by inspecting the item after arrival in the Hub. Profile persistence is out of scope.

## Figure and values

The existing EldoriaEquipmentPanel is hosted inside the same inventory modal. It presents CharacterStats values for the current weapon in hand, defense and mitigation, MaxHealth, maximum Energy and race walk speed. Attack previews for weapons assume the selected weapon is drawn. Equip assigns the approved hand slot; use the existing hotbar to draw it. Unknown per-instance damage stays unknown until its exact WeaponCondition entry arrives. Armor previews use the compared slot and the same equipment rules. The current values only use confirmed equipment, never the candidate plan.

The existing EldoriaAvatarPortrait clones the actual player appearance. For the pilot, visible parts from the actual held Tool are kept in the detached clone with meshes and surfaces only. Tools, scripts and interactive parts are stripped. The shield and mapped armor come from the character's existing armor folder. Race models keep their existing visual mapping and limitations. Hiding or closing the view cancels updates and destroys the portrait. Character removal and race change close the view. Slot taps inspect; Equip is the single inventory intent.

The pilot freezes the visible gear while awaiting equip. On acceptance, worn slots and values use the server snapshot. The portrait waits for the same equipment-view key on the replicated armor folder and a matching active Tool instance; it can briefly show “Updating equipment…” while Roblox replication catches up. Rejection leaves the confirmed gear in place. Confirm actual timing and visual parity in Studio.

## Native review

1. Use a disposable Studio copy, sync this branch using the existing Rojo entry point and start a normal fresh play session. Document baseline from the same character, camera and inventory.
2. In Edit mode set the Boolean Workspace attribute `EldoriaInventoryPilot` to true and restart play. Open Backpack with the existing HUD control or binding after inventory loads. Studio only. Remove the attribute or set false and restart to restore the normal grid.
3. Compare desktop, 640×360, and 780×360 with safe insets. Repeat for Human, Elf, Dwarf and Orc. Record baseline and pilot from matching states. Verify safe insets, no clipping, 48 px targets, tap and gamepad focus, and world visibility. Repeat DE and EN, a long name, large stack, empty/full, and an unmapped icon. Record screenshot and capture times. Test on a physical device separately when available.
4. Acquire a real different sword and armor piece. Select two swords with the same catalog ID and different conditions. Compare and equip once. Draw the newly equipped sword with the normal hotbar. Record the revision, exact item instance, world and portrait models, slots, and values before and after. Confirm the pending placeholder if character replication arrives late. Try repeated activation, stale item, full backpack, close/tab switches during the transition and while a reply is pending, reduced motion and overlap with the loot panel. Confirm focus returns to a visible control and no second intent is sent.
5. For #184 use the existing Humans route, #184 A5 and Hub return. Check carried status after pickup, official extraction route, return with the same loot and storage through the real chest. Direct Studio play in the realm cannot prove transit. Do this after the coordinated release of the shared PC/Studio and the preflight below.

Cloud verification covers source, protocol tests and build as recorded in the PR. Baseline/pilot screenshots, video, native Studio, replication through real clients and physical device evidence are pending.

## #184 Studio transit preflight

[Roblox Creator Hub documents Test and Team Test support for TeleportAsync](https://create.roblox.com/docs/projects/teleport#test-teleports-in-studio). The code path in TransitWorld uses server TeleportAsync with a nonce and MemoryStore. TravelRules permits a Studio departure from the hub and permits the realm's return only when there is a transit nonce.

Before running after the device is released:

- Check the actual Studio build and test mode. Record both place IDs, the common GameId and the role reported by PlaceConfig. On the audited main, the Hub return target is 139294693100935, the Humans realm is 75514499572181, the combined realm is 76842038277632, and the mapped universe is 10791440766. An arbitrary copy has sandbox behavior. Verify the actual gate destination to Humans for #184. A gate to the combined realm is a different test.
- Use an authorized, isolated experience and test identities/stores. Confirm both the temporary transit MemoryStore namespace and the Studio Hub test save backend. The shipped Studio Hub activates StudioTestSave (separate DataStore EldoriaStudioTest_v1) and suppresses ordinary Hub transit adoption while that test save is active. Check isolation and actual arrival handling before travel. Do not enable shared API access, modify production places, or switch save settings for this pilot.
- If the authorized setup cannot satisfy the place mapping and backend isolation, record transit NOT RUN. Use a disposable local copy for inventory layout and input without counting it as a route run.

Cloud result: code and documentation reviewed. Studio version, live gate and destination, test backends, arrival, and loot retention are NOT RUN.
