# Responsive inventory pilot · #637

## Ownership and scope

FR-023, FR-049, FR-136, FR-137 and QR-012/021. BB-036 owns the screen, BB-048 the snapshot projection and BB-059 the inventory gate (ADR 0022). Reuse native widgets plus UiKit, Loc, EldoriaInput and InventoryProtocol. The existing EldoriaInventoryGrid owns the remote listener, validation, state and throttle. InventoryCommands and the equipment owner remain authoritative. The pilot registers an alternate view within EldoriaUI. No server or save changes.

The #447 concepts and the private Robelior v1 design package informed the equal slots and selection/compare flow. On wide layouts show grid and compare together. On narrow screens show Items and Compare tabs, with a fixed close. Keep icons, foil, color, text and action bounds separable. Use the real item icons or UiKit's fallback. The current pilot reuses the race rig and equipment visuals already applied to the world character. A separate character portrait is an optional next pass. The Robelior mockup and browser prototype use sample state. The live pilot adopts the palette, slots, persistent gold focus and the 200/110/180 ms open/press/select timings with reduced-motion bypass. A native frame and stroke stand in for the private 9-slice art while Roblox asset IDs await approval.

The panel distinguishes carried realm inventory from the actual Hub backpack and points to the existing settlement chest. The protocol's secured flag describes a restricted stack and is not a receipt. Confirm return by inspecting the item after arrival in the Hub. Profile persistence is out of scope.

## Native review

1. Use a disposable Studio copy, sync this branch using the existing Rojo entry point and start a normal fresh play session. Document baseline from the same character, camera and inventory.
2. In Edit mode set the Boolean Workspace attribute `EldoriaInventoryPilot` to true and restart play. Open Backpack with the existing HUD control or binding after inventory loads. Studio only. Remove the attribute or set false and restart to restore the normal grid.
3. Compare desktop, 640×360, and a wide landscape device with a notch. Verify safe insets, no clipping, 48 px targets, tap and gamepad focus, and world visibility. Repeat DE and EN, a long name, large stack, empty/full, and an unmapped icon. Record screenshot and capture times. Test on a physical device separately when available.
4. Acquire actual gear, select two items with the same catalog ID, compare with the actually worn item, then equip once and verify the authoritative revision, worn visual and backpack. Try repeated activation, stale item, full backpack, close/tab switches during the transition and while a reply is pending, reduced motion and overlap with the loot panel. Confirm focus returns to a visible control and no second intent is sent.
5. For #184 use the existing Humans route, #184 A5 and Hub return. Check carried status after pickup, official extraction route, return with the same loot and storage through the real chest. Direct Studio play in the realm cannot prove transit. Do this after the coordinated release of the shared PC/Studio.

Cloud verification covers source, protocol tests and build as recorded in the PR. Baseline/pilot screenshots, video, native Studio, replication through real clients and physical device evidence are pending.
