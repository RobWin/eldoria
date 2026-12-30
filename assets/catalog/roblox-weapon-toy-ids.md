# Roblox ids of traced toy-style weapons (swords, bandit weapons, axes, spears, bows, crossbows, rarity/wear variants)

Uploaded 2026-12-27 (52 assets) and 2026-12-28 (19 assets: 7 axes, 7 spears, 3 bows, 2 crossbows) as Model assets with the owner's yes (the 2026-12-28 batch: "Dann alle Waffen hochladen", in chat); all moderation `Approved`, all viewed in Studio. 28 base meshes are wired in code since 2026-12-28 (`src/shared/Eldoria/WeaponDefs.luau`, 23 rows; `src/server_storage/EldoriaAssets/CodeWeaponMeshes.luau`, 5 bows and crossbows; last column), none is walk-tested; the other 43 are not wired. Each FBX sha256 was checked against the local export (`assets/export/handoff/<id>/` for base weapons, `assets/export/variants/<base id>/<Rarity>-<wear>.fbx` for variants). 71 rows: 11 swords, 11 bandit weapons, 19 axes/spears/bows/crossbows (uploaded 2026-12-28, listed after the variants), 30 variants (Common to Legendary, good/used/broken, of the longsword v2 and the elf leaf blade v2). Variant ids are `<base id>--<Rarity>-<wear>`. Variants have no sidecar of their own; see `assets/variants/<base id>.json`.

| Kind | Asset id (name) | Model asset id | Mesh id | Wired in code |
|---|---|---|---|---|
| base | eldoria-weapon-toy-longsword-v2 | `131762208971188` | `93859809440532` | no (IronSword keeps its v3 mesh) |
| base | eldoria-weapon-toy-human-arming-v2 | `74276609095720` | `90265833407184` | yes: SwordHumanArming, not walk-tested |
| base | eldoria-weapon-toy-human-bastard-v2 | `107087790692028` | `80167699514992` | yes: SwordHumanBastard, not walk-tested |
| base | eldoria-weapon-toy-dwarf-broadsword-v2 | `91941339002007` | `130047241190209` | yes: SwordDwarfBroad, not walk-tested |
| base | eldoria-weapon-toy-dwarf-shortsword-v2 | `102633498812031` | `82653095443093` | yes: SwordDwarfShort, not walk-tested |
| base | eldoria-weapon-toy-elf-leafblade-v2 | `129303971742029` | `102387510343328` | no: SwordElfLeafBlade keeps the old mesh, clearance test |
| base | eldoria-weapon-toy-orc-slab-v2 | `81079078042057` | `100519249490668` | yes: SwordOrcSlab, not walk-tested |
| base | eldoria-weapon-toy-goblin-rusty-v2 | `113945233293743` | `115373134828941` | yes: SwordGoblinRusty, not walk-tested |
| base | eldoria-weapon-toy-undead-grave-v2 | `113646464863903` | `93301131512579` | yes: SwordUndeadGrave, not walk-tested |
| base | eldoria-weapon-toy-elf-shortsword-v2 | `77519634456869` | `98271213582761` | yes: SwordElfShort, not walk-tested |
| base | eldoria-weapon-toy-goblin-scrap-v2 | `126571445830347` | `87487633275180` | yes: SwordGoblinScrap, not walk-tested |
| base | eldoria-weapon-toy-bandit-dagger-v1 | `96664692876975` | `87320044679011` | yes: DaggerBandit, not walk-tested |
| base | eldoria-weapon-toy-bandit-dagger-short-v1 | `122525923489379` | `117488722548547` | yes: DaggerBanditShort, not walk-tested |
| base | eldoria-weapon-toy-bandit-dagger-boot-v1 | `106799670892226` | `130868081452247` | yes: DaggerBanditBoot, not walk-tested |
| base | eldoria-weapon-toy-bandit-dagger-stiletto-v1 | `137817589570716` | `83309734517784` | yes: DaggerBanditStiletto, not walk-tested |
| base | eldoria-weapon-toy-bandit-mace-v1 | `100823786460640` | `103332170271677` | yes: HammerBanditMace, not walk-tested |
| base | eldoria-weapon-toy-bandit-spear-v1 | `97423753266354` | `75115300339500` | yes: SpearBandit, not walk-tested |
| base | eldoria-weapon-toy-human-hatchet-v1 | `120487439219707` | `82283571916480` | yes: AxeHumanHatchet, not walk-tested |
| base | eldoria-weapon-toy-bandit-cutlass-v1 | `140700234627353` | `76647596827429` | no (no item) |
| base | eldoria-weapon-toy-bandit-notched-sword-v1 | `113572634658394` | `135430598091254` | no (no item) |
| base | eldoria-weapon-toy-bandit-duelling-blade-v1 | `91852337116066` | `86926459428435` | no (no item) |
| base | eldoria-weapon-toy-bandit-cudgel-v1 | `105759687393544` | `106064599152400` | no (no item) |
| variant | eldoria-weapon-toy-longsword-v2--Common-good | `112211665499567` | `85180504035755` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Common-used | `112753942149049` | `87860575081403` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Common-broken | `103868854978600` | `74200136361545` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Uncommon-good | `105408663510601` | `122761733112709` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Uncommon-used | `92107470241996` | `94017515153196` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Uncommon-broken | `124984322456016` | `94827284633907` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Rare-good | `91516818602963` | `84295706353480` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Rare-used | `139543468962871` | `116264829370306` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Rare-broken | `124981989276135` | `91424711288044` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Epic-good | `130379491813263` | `133630042557007` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Epic-used | `87349090837655` | `103901627658550` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Epic-broken | `96387929486278` | `135898363348288` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Legendary-good | `101406550972610` | `87085921112661` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Legendary-used | `110222430683262` | `136467926214290` | no (variant, no item) |
| variant | eldoria-weapon-toy-longsword-v2--Legendary-broken | `105447711354487` | `126153572955362` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Common-good | `97715484930729` | `110950262601309` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Common-used | `90684688767059` | `82898749875559` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Common-broken | `136337994314783` | `93828748482580` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Uncommon-good | `140215248342359` | `76293872069847` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Uncommon-used | `80306189424967` | `105714517910774` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Uncommon-broken | `133719447334775` | `83511209015367` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Rare-good | `92861636095973` | `84274503058798` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Rare-used | `92056411491644` | `127754230929915` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Rare-broken | `124125600255350` | `121600342327234` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Epic-good | `135971922833213` | `127607985280874` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Epic-used | `101936097526873` | `98577255633021` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Epic-broken | `92408964975162` | `127254145852356` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Legendary-good | `134891813820483` | `127226100225205` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Legendary-used | `135845401968036` | `123708533382205` | no (variant, no item) |
| variant | eldoria-weapon-toy-elf-leafblade-v2--Legendary-broken | `100158471285710` | `129157492440023` | no (variant, no item) |
| base | eldoria-weapon-toy-dwarf-bearded-axe-v2 | `110362433064473` | `89177451852020` | yes: AxeDwarfBearded, not walk-tested |
| base | eldoria-weapon-toy-orc-war-axe-v2 | `84926998417667` | `94692605938802` | no: AxeOrcWar keeps the old mesh, clearance test |
| base | eldoria-weapon-toy-orc-cleaver-v2 | `123597728671055` | `104501273540087` | no: AxeOrcCleaver keeps the old mesh, clearance test |
| base | eldoria-weapon-toy-human-battle-axe-v2 | `105770309838857` | `114625438770616` | no (no item) |
| base | eldoria-weapon-toy-elf-glade-axe-v2 | `111729443008225` | `132302587826544` | no (no item) |
| base | eldoria-weapon-toy-dwarf-great-bearded-axe-v2 | `83227299345085` | `129294051281325` | no (no item) |
| base | eldoria-weapon-toy-orc-skull-axe-v2 | `105282268076966` | `122863122239110` | no (no item) |
| base | eldoria-weapon-toy-dwarf-spear-v2 | `118009318115935` | `85551577056076` | yes: SpearDwarf, not walk-tested |
| base | eldoria-weapon-toy-elf-spear-v2 | `70947740917219` | `113604223448285` | yes: SpearElf, not walk-tested |
| base | eldoria-weapon-toy-goblin-bone-spear-v2 | `88564546249142` | `87515535951946` | yes: SpearGoblin, not walk-tested |
| base | eldoria-weapon-toy-dwarf-halberd-v2 | `127775227062079` | `127916630460852` | no: SpearHalberd keeps the old mesh, clearance test |
| base | eldoria-weapon-toy-human-spear-v2 | `72694547739370` | `134042512999666` | yes: SpearHuman, not walk-tested |
| base | eldoria-weapon-toy-orc-barbed-spear-v2 | `116055091475193` | `103472668227896` | yes: SpearOrc, not walk-tested |
| base | eldoria-weapon-toy-wraith-spear-v2 | `73637113546071` | `126305319718890` | yes: SpearWraith, not walk-tested |
| base | eldoria-weapon-toy-bandit-shortbow-v2 | `132159558719132` | `126748859605488` | yes: Shortbow, not walk-tested |
| base | eldoria-weapon-toy-elf-yew-bow-v2 | `74128190269856` | `93324688373121` | yes: BowElfYew, not walk-tested |
| base | eldoria-weapon-toy-orc-horn-bow-v2 | `118615900234206` | `76009897685836` | yes: BowOrcHorn, not walk-tested |
| base | eldoria-weapon-toy-human-hunting-crossbow-v2 | `113249148150194` | `85559600990099` | yes: HuntingCrossbow, not walk-tested |
| base | eldoria-weapon-toy-dwarf-heavy-crossbow-v2 | `96379487873054` | `85236081743735` | yes: CrossbowDwarfHeavy, not walk-tested |

Not wired because the new size fails an offline clearance test (the old mesh stays until pose or model changes):

- AxeOrcCleaver: toy width 1.279 studs reaches y -0.50..0.78 about the grip, tested one-handed axe envelope is -0.45..0.79 (RaceGuardCases), and the crouched axe_1 swing reaches -0.030 studs below the floor (MovementPoseCases).
- AxeOrcWar: toy head reaches y +0.68 about the grip, tested axe2h envelope ends at +0.56 (WeaponGripCases).
- SpearHalberd: toy width 1.079 studs: prototype blade limit is 1 (WeaponDefsCases), head reaches y +0.64, tested spear2h envelope ends at +0.43 (WeaponGripCases).
- SwordElfLeafBlade: toy width 1.585 studs: the crouched sword_1 swing reaches -0.058 studs below the floor (MovementPoseCases).
