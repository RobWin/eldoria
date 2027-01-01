---
name: eldoria-gui-workflow
description: Design or change native Eldoria GUI screens with editable fantasy layers, live state and accessible input. Use for inventory, comparison, equipment and subsequent screen reviews.
---

# Eldoria GUI workflow

1. Read AGENTS.md, the issue and docs/UI-DESIGN.md. Use this workflow on one screen at a time. Keep the baseline and pilot available for comparison.
2. Describe the decision the player needs to make and the portion of the world they need to see. Review approved references for layout and materials. For #637, use #447's inventory, compare and latest inventory concept sheets. Keep those sheets in the private design library.
3. Build with native Roblox Instances, existing safe insets and EldoriaInput. Start with a quiet navy/slate panel, steel edges, light text and gold selection. Keep panel fill, edge, item icon, status text, focus and hit target separate. Use existing UiKit item icons with their fallback. Store adjustables in the screen's token table, and use real catalog names and values.
4. Define the inputs and outputs of each component. The grid shows item instances, the detail shows the selected instance and actual comparison slot, and the button sends a single revisioned intent. Keep EldoriaEquipmentPanel, EldoriaAvatarPortrait and CharacterStats as the sources of figure, slots and totals. The existing owner snapshot drives all inventory and equipment changes. Never infer success from an animation or modal transition.
5. Keep narrow views on Items and Compare tabs. Keep the actual figure and affected stats visible during comparison. Use keyboard, gamepad and Activated for mouse/touch, with at least 48 px for primary targets and an explicit close. Preserve focus on updates or put it on a visible control. Check German and English. Show empty, full, rejection and loading states. Give open/close and tab interruption no gameplay effects. Respect reduced motion.
6. In a disposable Studio copy, capture baseline and pilot at the same live state. Compare desktop, 640×360, and wide landscape with safe insets. Record touch emulation and physical devices separately. Capture an uninterrupted walk through tap-select, compare and equip as well as a failed action and rapid back. Record commit, state, realm and device with each screenshot/video.
7. Record actual results and limitations. Keep screenshots and footage with the approved audience. Validate any new asset's source, license and approved use before integration.

The [Yoru Game GUI source](https://github.com/yorusd1/yoruskills/blob/main/skills/yoru-game-gui/SKILL.md) informed the method of separating the concept, layers and live screen. The linked [video](https://youtu.be/H3BVzXLjwPw?t=296) is a reference for the next visual review. The repository source was readable in the cloud, but no license could be confirmed and the video could not be viewed there. No upstream code, artwork or services are used.
