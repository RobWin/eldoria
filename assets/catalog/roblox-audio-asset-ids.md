# Roblox audio catalog

Every sound id in `src/shared/Eldoria/SoundDefs.luau` needs exactly one row here; `tests/shared/SoundCases.luau`
fails without source, author and licence. Write ids as `` `rbxassetid://<id>` ``.

Accepted licences: `Creator Store` (audio Roblox offers for use in any experience), `CC0`, `CC BY 4.0`, `OGA-BY`,
`Sonniss GDC`, `Own`. Not accepted: anything non-commercial (`NC`). `CC BY 4.0` and `OGA-BY` rows also need a line in the
in-game credits before a public release. For generated audio use `Own` and name model, version and prompt in Source.

| Cue | Id | Title | Author | Licence | Source |
|---|---|---|---|---|---|
| hitEnemy | `rbxassetid://9113514914` | Body Hits Metal Hits On Flesh 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9113514914 |
| hitEnemy | `rbxassetid://9116197520` | Knife Stab 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9116197520 |
| hitEnemy | `rbxassetid://9116197517` | Knife Stab 2 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9116197517 |
| hitSelf | `rbxassetid://9113503354` | Body Hits 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9113503354 |
| swing | `rbxassetid://9119749931` | Sword Swishes 2 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9119749931 |
| swing | `rbxassetid://9119750131` | Sword Swishes 3 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9119750131 |
| swing | `rbxassetid://9119749263` | Sword Swish 5 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9119749263 |
| bowRelease | `rbxassetid://9113166993` | Arrow Pass Bys 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9113166993 |
| enemyAttack | `rbxassetid://9119691969` | Swish Brass Rod Airy Sharp Sword 8 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9119691969 |
| chestOpen | `rbxassetid://9120833127` | Wood Creaks 7 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9120833127 |
| extractStart | `rbxassetid://9113804189` | Church Bell Single Hits Double At Head 3 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9113804189 |
| extractSuccess | `rbxassetid://83315768373322` | Conquering Heroes Link | Udi Harpaz (APM Music) | Creator Store | https://create.roblox.com/store/asset/83315768373322 |
| extractCancel | `rbxassetid://9114352428` | Evil Church Bell Twisted Bent Average 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9114352428 |
| ambienceDay | `rbxassetid://9112749254` | Birds Park 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9112749254 |
| ambienceNight | `rbxassetid://9112826701` | Malaysian Forest 2 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9112826701 |
| ambienceRain | `rbxassetid://9112794265` | Heavy Rain 1 | Pro Sound Effects | Creator Store | https://create.roblox.com/store/asset/9112794265 |
| musicHub | `rbxassetid://1843396925` | Irish Adventure (no percussion, no brass) | Justement Music (APM Music) | Creator Store | https://create.roblox.com/store/asset/1843396925 |
| musicRealm | `rbxassetid://1843397025` | Procession | François Rousselot (APM Music) | Creator Store | https://create.roblox.com/store/asset/1843397025 |
| musicCombat | `rbxassetid://1843361046` | Army of Darkness | François Rousselot (APM Music) | Creator Store | https://create.roblox.com/store/asset/1843361046 |

Looked up in the Creator Store on 2026-12-23. Uploaders are the partner accounts `@ProSoundEffects` and `@APMOfficial`;
uploads by ordinary users were left out because their origin is unclear. Chosen by title, description and length:
nobody has listened to them yet. [Roblox's rules for APM music](https://en.help.roblox.com/hc/articles/360000927163):
only on Roblox, no download, at most 250 tracks per game.
