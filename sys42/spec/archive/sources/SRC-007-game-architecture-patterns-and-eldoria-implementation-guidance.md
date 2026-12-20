---
id: "SRC-007"
type: "source"
title: "Game architecture patterns and Eldoria implementation guidance"
status: "captured"
created: "2026-12-20"
updated: "2026-12-20"
tags: ["source","architecture"]
source-type: "document"
origin: "https://github.com/RobWin/eldoria/tree/7766b8b524426afa71226edf8da95007e8afeef8"
captured: "2026-12-20"
sha256: "n/a"
captured-pages: ["[[DR-002-use-a-modular-game-monolith-with-explicit-lifecycle]]","[[DR-003-validate-commands-at-the-authoritative-server-boundary]]","[[DR-004-separate-data-driven-content-from-runtime-identity]]","[[DR-005-prefer-component-composition-before-adopting-ecs]]","[[DR-006-use-engine-scheduling-with-bounded-simulation-work]]","[[DR-007-use-a-shared-lightweight-ability-and-effect-model]]","[[DR-008-keep-transient-simulation-separate-from-durable-player-state]]","[[DR-009-replicate-authoritative-state-with-bounded-prediction]]","[[DR-010-treat-assets-as-replaceable-prefabs-with-reviewed-provenance]]","[[DR-011-use-state-machines-before-complex-npc-planners]]","[[DR-012-stream-worlds-and-profile-before-optimizing]]","[[DR-013-use-deterministic-gameplay-tests-and-isolated-engine-verification]]","[[QR-022-release-gameplay-resources-deterministically]]","[[QR-023-extend-content-without-duplicating-gameplay-rules]]","[[QR-024-bound-simulation-work-under-load]]","[[QR-025-reconcile-replicated-views-after-network-disruption]]","[[BB-038-runtime-bootstrap-and-lifecycle-composition]]","[[BB-039-authoritative-command-boundary]]","[[BB-040-component-simulation-and-npc-state-machines]]","[[BB-041-client-state-projection-and-reconciliation]]","[[BB-042-validated-content-and-asset-definition-registry]]"]
---

# Game architecture patterns and Eldoria implementation guidance

Architecture guidance derived from the prior research and the existing repository baseline. References: [Game Programming Patterns](https://gameprogrammingpatterns.com/), [Roblox client/server security](https://create.roblox.com/docs/scripting/security/client-server-boundary), [Roblox RunService](https://create.roblox.com/docs/reference/engine/classes/RunService), [Roblox instance streaming](https://create.roblox.com/docs/workspace/streaming), [Roblox Plant reference project](https://create.roblox.com/docs/resources/plant-reference-project), [Unreal Gameplay Abilities in Lyra](https://dev.epicgames.com/documentation/unreal-engine/abilities-in-lyra-in-unreal-engine). Adapt patterns to Luau and existing platform constraints; no external runtime adoption implied.
