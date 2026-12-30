# Alte Felsmodule und ihre Nachfolger im Fels-Baukasten

Status: Zuordnung, keine Aenderung. Es wurde nichts geloescht, keine Sidecar-Datei, kein Asset und kein Place angefasst; die Spalte "Urteil" nutzt die Idee von `supersededBy` im Katalog, ohne es dort einzutragen. Stand: origin/main (070d239a), Zweige siehe Spalte "Quelle".

## Zweck

Alle alten Felsmodule, die nicht zur verbindlichen Gestaltung passen, sollen ersetzt werden. Verbindlich ist der modulare Fels-/Gebirgs-Baukasten ENV-601..691 (`assets/specs/robelior-rock-kit.json`, Generator `tools/gen/robelior_rock.py` und `robelior_*.py`): facettierter grauer Fels mit Gras- oder Schneekappe fuer Zwerge, dunkler Basalt fuer Orks. Mass in Studs, Reihenfolge x y z (z oben) wie in den Specs; Kit-Raster 16/32/48.

Kit-Eckdaten zum Pruefen: ENV-601 Block 16^3; 602 Klippe 32x16x32; 605 Hoehleneingang 36x26x27 (Oeffnung 14,6x14,7); 609 Basaltfels 24x20x18 (Lavanaehte); 612 Kristalle 16x16x24; 613 Felsbrocken 24x20x10; 615/616 Terrassenstufe 32x48x16; 618 Gipfel 58x46x39; 619 Spitze 24x20x28; 620 Kegelabschnitt 63x61x33; 622 Massiv 58x48x59; 623 Klippe 32x16x32; 626..655 Kegelringe; 656..659 Kraterviertel; 664..667 Basalt-Massivteile (32er, Pfeiler 16x16x48); 676 Minenportal 32x16x31; 681 Basalthoehle 35x27x25; 684..687 graue und 688..691 Basalt-Gebirgskette (56x56, 48er Teilung). Wichtig: ENV-664..667 sind dunkler Basalt, nicht grau; fuer Zwergen-Flanken fehlt die graue Variante.

## Verwendung der alten IDs

- Der Vier-Reiche-Place enthaelt nur ein verworfenes Muster mit toypeak (backdrop_a..d, flank-a/b, shoulder, brow, talus). Die neue kompakte Karte nutzt keine Felsmodule.
- `tools/studio/vr_kit_manifest.luau` nennt env-peak-a..d (je 4 Teile) und die dwarfkit-rock-* Module (brow, flank-a/b, shoulder, talus, postern); `vr_kit_manifest_house.luau` die dwarfhouse-rock*-Module; `vr_kit_manifest2.luau` markkit-cliff-niche und -plinth-a/b; `vr_kitplace.luau` schliesst nur den Namenspraefix env-peak- vom Schattenwurf aus.
- `toy_orc_landscape_data.luau` referenziert die toyorc-Felsmodule (ash-boulder, ash-cave-mouth, basalt-columns, crystal-red-a/b/c, ground-mound, lava-crust-end/-rock, lava-tee, obsidian-ring/-shards, rock-small, rock-spikes, spire-base/-shaft/-crown, sulfur-vent) und zugleich Kit-Module ENV-610, 672, 673, 674 (external).
- `eldoria-tools/modules/vegetation.luau` nennt env-ashlands-ash-boulder und -lava-crust-rock; `linebuild.luau` nur env-ashlands-bone-spike-fence (Zaun, kein Fels); `vr_kit_collision.luau` nur env-ashlands-fortress-spike-row (kein Fels).
- Ohne Fund von Felsmodulen: `vr_realmplace.luau`, `race_props_data.luau`, `toy_orc_buildings_data.luau`. Auf origin/main kein Treffer fuer toypeak in tools/studio; toypeak-Verweise liegen nur auf dem Zweig claude/hopeful-jennings-cb1670 (tools/gen, docs/maps).

## A. Ashlands und Toy-Orc (Orks, dunkler Basalt)

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-ashlands-ash-boulder` | 19x16x8 | Farbvariante vom Kit noetig | Kit: ENV-613 (24x20x10, grau-blau, Gras). Aschefels braucht Basalt-Variante von 613 ohne Gras. | origin/main |
| `env-toyorc-ash-boulder` | 19x15,5x7,4 | Farbvariante vom Kit noetig | Wie oben: ENV-613 in Basalt (+ Aschestaub als Farbe). | origin/main |
| `env-ashlands-basalt-columns` | 29x32x24 | fehlt: neu zu bauen | Kein Saeulenbuendel im Kit (ENV-609 hat Lavanaehte, ENV-667 ist ein einzelner Pfeiler 16x16x48). Neu: Form A. | origin/main |
| `env-toyorc-basalt-columns` | 28x30x21 | fehlt: neu zu bauen | Wie oben, Form A. | origin/main |
| `env-toyorc-rock-spikes` | 10x8x11 | fehlt: neu zu bauen | Hindernis-Faecher; Kit-Mindestgroesse 16. Neu: Form B. | origin/main |
| `env-ashlands-obsidian-shards` | 18x21x19 | fehlt: neu zu bauen | Obsidian-Klingen; Form B als Obsidian-Farbvariante. | origin/main |
| `env-toyorc-obsidian-shards` | 16x19x18 | fehlt: neu zu bauen | Wie oben, Form B. | origin/main |
| `env-ashlands-obsidian-spire` | 40x45x117 | fehlt: neu zu bauen | Hoeher als jedes Kit-Teil (hoechstens ENV-667 mit 48). Neu: Form D (Sockel + Schaft, stapelbar). | origin/main |
| `env-toyorc-spire-base` | 39x42x36 | fehlt: neu zu bauen | Sitz 32 hoch fuer den Schaft; Funktion: Lava-Adern am Sockel. Form D Sockel. | origin/main |
| `env-toyorc-spire-shaft` | 17x16x48 | fehlt: neu zu bauen | Footprint passt zu ENV-667 (16x16x48), aber kein Schmiedeplattform-Sitz und Basaltpfeiler statt Obsidian; Notbehelf moeglich, Urteil unsicher. Form D Schaft. | origin/main |
| `env-toyorc-spire-crown` | 20x23x36 | bleibt | Holz-/Eisen-Schmiedeplattform, kein Fels. Sitzmass an Form D anpassen. | origin/main |
| `env-toyorc-rock-small` | 8x6x4 | fehlt: neu zu bauen | Kleinfels-Cluster unter Kit-Raster. Neu: Form C (Set, grau + Basalt). | origin/main |
| `env-toyorc-sulfur-vent` | 10x9x4 | fehlt: neu zu bauen | Basaltkegel mit Schwefelkruste; Form C Variante. Funktion: Schwefel-Rauch-Anker erhalten. | origin/main |
| `env-toyorc-crystal-red-a / -b / -c` | 6x6x5 / 6x4x5 / 6x4x3 | fehlt: neu zu bauen | ENV-612 ist 16x16x24, zu gross fuer Akzente. Laut Spec leuchten die alten roten Kristalle nicht und kollidieren. Neu: Form H (3 Formen). | origin/main |
| `env-ashlands-lava-crust-rock` | 22x17x4 | fehlt: neu zu bauen | Flache Krustenhuegel; Form C Variante (Basalt, rote Naehte). | origin/main |
| `env-toyorc-lava-crust-rock` | 23x17x4 | fehlt: neu zu bauen | Wie oben, Form C. | origin/main |
| `env-toyorc-lava-crust-end` | 31x17x6 | ersetzt durch ENV-674 | ENV-674 Lavabecken (32x32x8): Kanalende. Abgekuehlte Kruste geht verloren; Anschluss-Port erhalten. | origin/main |
| `env-ashlands-lava-bank` | 16x18x7 | ersetzt durch ENV-610/673 | ENV-610/673 (Basaltufer am Kanal 14 breit). Einzelstueck entfaellt. | origin/main |
| `env-toyorc-lava-tee` | 32x33x10 | fehlt: neu zu bauen | T-Stueck, Ports vorn/hinten/rechts. Kit hat gerade (610), Kurve (673), Becken (674), Quelle (672), Pier (675), kein T. Neu: Form E. | origin/main |
| `env-ashlands-volcano-cone` | 115x114x60 (9 Module) | ersetzt durch ENV-626..655 | ENV-626..655 Kegelringe + ENV-656..659 Krater + ENV-660 Fusssee (ganzer Kegel Radius 144, deutlich groesser als 115). Alternativ ENV-620/621 einzeln. Lavarinne und Kratersee im Kit. | origin/main |
| `env-ashlands-volcano-rim` | 51x31x17 | ersetzt durch ENV-656..659 | ENV-656..659 (Kratervierte 34x48x35) oder ENV-621 (36x43x33). Vorschlag 684-691 verworfen: das sind 48er-Gebirgsketten (56x56x56), kein Kraterrand. | origin/main |
| `env-toyorc-ground-mound` | 14x14x2 | bleibt | Begehbarer Aschehuegel mit Knochen, Bodenelement, keine Felsform. | origin/main |
| `env-toyorc-ash-cave-mouth` | 49x29x25 | ersetzt durch ENV-681 | ENV-681 Basalthoehle (35x27x25, Oeffnung 14,6x14,7, hinten zu). Alkoven 12 breit/17 tief liegt in der Oeffnung; Stosszahn-Tor und Geysir als Props erhalten; Breite 14 Studs schmaler, Flanken noetig. | origin/main |
| `env-surprise-orc-ash-cave-mouth` | 47x29x25 | ersetzt durch ENV-681 | ENV-681 wie oben; Geysir-Vent und Kiefer-Tor sind Surprise-Props, bleiben. | origin/main |
| `env-toyorc-obsidian-ring / env-surprise-orc-obsidian-ring` | 36x35x17 / 39x35x17 | bleibt | Ritualring mit Glutkern, Prop/Struktur. | origin/main |

## B. Zwergenfestung am Berg: dwarfkit, toypeak, env-peak, Kulisse

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-peak-a` | 1501x1003x618 | ersetzt durch Montage (ENV-Liste im Hinweis) | Kulissenzug. ENV-684..687 (grau, Kette 48er-Raster, Passflanke) plus ENV-622/619 fuer Gipfel; Montage aus ca. 25 Stueck, nicht 1:1. Die neue kompakte Karte nutzt keinen Kulissenfels. | origin/main |
| `env-peak-b` | 1343x861x486 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie env-peak-a. | origin/main |
| `env-peak-c` | 1243x864x691 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie env-peak-a (zwei Horn-Gipfel: ENV-618/619). | origin/main |
| `env-peak-d` | 1398x703x290 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie env-peak-a (Huegelkette: ENV-687 + 613). | origin/main |
| `env-toypeak-backdrop-a .. -d` | wie env-peak-a .. -d | ersetzt durch Montage (ENV-Liste im Hinweis) | Ersatz-Kulissen der Toy-Session; selbst alt, gleiche Antwort wie env-peak: ENV-684..687/618/619/622. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-rock-brow` | 161x70x59 | fehlt: neu zu bauen | Ueberhang 150 breit; Kit hat keinen Ueberhang (ENV-623 ist 32 breit). Neu: Form J (48x32x32, 3-4 mal reihen). Fassadenanschluss pruefen. | origin/main |
| `env-toypeak-crag-brow / env-toypeak-brow-a` | 161x69x59 / 48x32x32 | fehlt: neu zu bauen | Wie oben, Form J. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-rock-flank-a` | 98x66x130 | ersetzt durch Montage (ENV-Liste im Hinweis) | Montage ENV-622 (Schneegipfel) + ENV-684/687 (grau) stapeln; ENV-664..667 sind Basalt, nicht fuer Zwerge (siehe Farbvariante unten). Nicht 1:1. | origin/main |
| `env-dwarfkit-rock-flank-b` | 82x61x109 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie flank-a. | origin/main |
| `env-toypeak-crag-flank-a / -b, env-toypeak-flank-a / -b` | wie dwarfkit / 48x48x48 | ersetzt durch Montage (ENV-Liste im Hinweis) | Gleiche Antwort; 48-Flanken: ENV-687 (56x56x39). | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-rock-shoulder` | 73x49x76 | ersetzt durch Montage (ENV-Liste im Hinweis) | ENV-687 Passflanke (56x56x39) plus ENV-623; Stufen der Fassadenebenen nachmessen. | origin/main |
| `env-toypeak-crag-shoulder` | 73x49x76 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie oben. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-rock-talus` | 47x26x17 | ersetzt durch Montage (ENV-Liste im Hinweis) | ENV-613 Felsbrockengruppe (24x20x10) zweimal, mit ENV-601; Schneekappen siehe Farbvariante. | origin/main |
| `env-toypeak-crag-talus` | 47x26x17 | ersetzt durch Montage (ENV-Liste im Hinweis) | Wie oben. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-rock-postern` | 48x27x62 | fehlt: neu zu bauen | Klippe um 10x12 Seitentuer, Durchgang frei, Mauerrahmen. Kit-Oeffnungen sind 13-15 Studs (605, 676, 681), Tuer 10x12 passt nicht. Neu: Form K. | origin/main |
| `env-toypeak-crag-postern` | 48x27x62 | fehlt: neu zu bauen | Wie oben, Form K. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-toypeak-massif-a / -b` | 48x48x48 | ersetzt durch ENV-622 | ENV-622 Felsmassiv (58x48x59, Schneekamm); 48er-Raster weicht ab. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-toypeak-peak-a` | 48x48x48 | ersetzt durch ENV-618 | ENV-618 Felsgipfel (58x46x39) + ENV-619 Gipfelspitze. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-toypeak-gate-slot-a, -castle-tower-a, -castle-wall-a, -battlement-ledge-a, -crown-gable-a, -hall-bay-a, -turret-a` | verschieden | bleibt | Mauerwerk/Festung, keine Felsformen. | claude/hopeful-jennings-cb1670 (b98b68fd) |
| `env-dwarfkit-battlement-ledge, -buttress, -niche, -gate-portal, -face-relief u. a.` | verschieden | bleibt | Gehauenes Mauerwerk, Tore, Props. | origin/main |

## C. Zwergen-Landschaft (toydwarf, Zweig dwarf-landscape-kit)

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-toydwarf-cliff-wall-a / -b / rockwall-a` | 32x16x16 | fehlt: neu zu bauen | Kit-Klippen sind 32 hoch (ENV-602, 623) oder 16 tief gestuft (ENV-615 ist 32x48x16, Tiefe passt nicht). Neu: Form I (Wand 32x16x16). | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-cliff-wall-c, rockwall-b, cliff-end-l / -r, cliff-corner-in / -out` | 16x16x16 | fehlt: neu zu bauen | Kurze Wand und Ende/Ecken zur 16er-Klippe. ENV-601 (16er Block) nur als Fuellung. Form I. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-cliff-mine-gate` | 32x16x32 | ersetzt durch ENV-676 | ENV-676 Minenportal (32x16x31, 13,2 frei). Gleiche Grundflaeche. Farbe: Zwergenstein pruefen. Offen: ENV-676 ist Vulkanfels, das mischt die Familien; noetig ist eine graue Variante aus dem Kit. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-cliff-hall-gate, -rune, -window, -face-relief, rockwall door` | 32x16x32 u. a. | bleibt | Gehauene Tore, Reliefs, Fenster. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-rock-door-frame` | 16x16x32 | bleibt | Gehauener Tuerrahmen, Funktion Durchgang. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-rock-snow-large` | 15x11x12 | Farbvariante vom Kit noetig | ENV-613/601 in grau mit Schneekappe, Variante fehlt. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-rock-snow-small` | 6x4x4 | fehlt: neu zu bauen | Kleinfels, Form C (mit Schnee). | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-cliff-cap-snow` | 18x16x6 | Farbvariante vom Kit noetig | Schneekappe fuer Klippenkronen; Kit hat Schnee nur auf Gipfeln (618/619/622). Variante von ENV-602/623 oder Aufsatz. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-snow-mound, tile-rock, tile-snow` | verschieden | bleibt | Bodenkacheln/Schneehaufen, keine Felsmodule. | claude/dwarf-landscape-kit (78a92d05) |
| `env-toydwarf-ore-* , stairs-*, statue-guardian, viaduct-*, pillar-*, parapet-*, rail-*, crane, brazier, lamp-post` | verschieden | bleibt | Erz, Treppen, Mauerwerk, Props. | claude/dwarf-landscape-kit (78a92d05) |

## D. Zwergenhaus, Surprises, Markkit (Zwerge)

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-dwarfhouse-rockwall-a / -b / -c / -calm` | 22x5x57 | zurueckgestellt | Hoehlenwand-Platten 22x57, warten auf das Ironpeak-Redesign. Kit hat kein 22x57-Paneel; falls noetig: Form G. | origin/main |
| `env-dwarfhouse-rockwall-door-frame` | 18x4x21 | zurueckgestellt | Rahmen um 10x14 Hallen-Seitentuer, wie oben. | origin/main |
| `env-dwarfhouse-rock-outcrop` | 14x7x18 | zurueckgestellt | Felssporn im Hoehlenboden, wie oben. | origin/main |
| `env-surprise-dwa-ice-cave-mouth` | 33x24x27 | Farbvariante vom Kit noetig | ENV-605 Hoehleneingang (36x26x27); Schnee/Eis-Variante fehlt (Eiszapfen als Props). | origin/main |
| `env-surprise-dwa-ore-outcrop` | 29x17x15 | bleibt | Erzfelsen mit Adern und Bernstein-Kristallen, Beute-Prop. | origin/main |
| `env-surprise-dwa-vent-face, -collapsed-rubble, -rune-stone, -rock-stair, -cliff-facade, -cliff-hut` | verschieden | bleibt | Props/Mauerwerk, keine reinen Felsformen. | origin/main |
| `env-markkit-cliff-niche` | 375x126x415 | bleibt | Klippe mit Bogennische (130 breit) fuer die Waechter; gehauene Nische. Felswangen koennten spaeter durch Massiv-Teile ersetzt werden (unsicher). | origin/main |
| `env-markkit-plinth-a / -b` | 158x134x53 | bleibt | Gehauener Sockel, Funktion Standflaeche der Waechter. | origin/main |

## E. Menhire, Kleinfels (neutral/Mensch)

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-toy-rock-boulder-a` | 11,7x7,5x4,5 | fehlt: neu zu bauen | Rundfels mit Moosoberseite und zwei Begleitsteinen; unter Kit-Raster (ENV-613 ist 24x20x10). Form C. | origin/main |
| `env-toy-rock-chunk-a` | 5,1x4x3 | fehlt: neu zu bauen | Flacher Felsklotz, Form C. | origin/main |
| `env-toy-rock-group-a` | 4,3x2,9x1,3 | fehlt: neu zu bauen | Drei Kleinfelsen und zwei Kiesel, Form C. | origin/main |
| `env-toy-rock-outcrop-a` | 10,8x6,8x3,2 | fehlt: neu zu bauen | Geschichteter Felsaufschluss aus zwei Platten, Form C. | origin/main |
| `env-toy-rock-standing-a` | 7,7x5,8x9 | fehlt: neu zu bauen | Standstein fehlt im Kit (ENV-667 ist Basaltpfeiler 16x16x48). Neu: Form F (grau + Basalt). | origin/main |
| `env-toy-rock-stepping-a` | 13,2x3,8x0,7 | fehlt: neu zu bauen | Vier flache Trittsteine; Form C (flache Variante). | origin/main |
| `env-toy-pebbles-a` | 3,3x2,9x0,3 | fehlt: neu zu bauen | Sechs Kiesel, Form C. | origin/main |
| `env-surprise-hum-standing-stones` | 38x38x12 | bleibt | Ring aus sieben Menhiren, Struktur (Mensch). | origin/main |

## F. Kristalle, Krusten und Steinpilze

Die env-veg-Sidecars haben leere `realms`; das Volk ergibt sich aus Name und Spec (Eis = Zwerge, Glut/Ember = Orks). Mass aus `assets/specs/<id>.json`.

| alte ID | Studs (x y z) | Urteil | Hinweis | Quelle |
| --- | --- | --- | --- | --- |
| `env-veg-ice-crystal-a` | 7x6,4x4,1 | fehlt: neu zu bauen | Zwerge: Eiskristall-Haufen, ohne Leuchten und ohne Kollision; ENV-612 (16x16x24) ist zu gross. Form H (blau/Eis). | origin/main |
| `env-veg-ice-crystal-b` | 6,8x6,3x4,3 | fehlt: neu zu bauen | Wie oben, Form H. | origin/main |
| `env-veg-ember-crystal` | 6,6x6,5x4,7 | fehlt: neu zu bauen | Orks: Glutkristalle auf dunklem Felshuegel, trotz des Namens nicht leuchtend, ohne Kollision; Form H (orange/Gold/Bernstein). | origin/main |
| `env-veg-ember-crust` | 10,9x10,3x0,6 | fehlt: neu zu bauen | Orks: flache Glutkruste mit leuchtenden Rissen; Form C (Krustenvariante). | origin/main |
| `env-toy-orc-ember-crust-a` | 13,9x13,1x0,6 | fehlt: neu zu bauen | Orks: Zwilling von ember-crust, sechs Krustenplatten; Form C. | origin/main |
| `env-veg-stone-cap` | 5x4,5x1,8 | bleibt | Zwerge: Steinhut-Pilze, Vegetation, kein Fels. | origin/main |
| `env-veg-giant-mushroom-stone` | 19,8x12,6x11,2 | bleibt | Zwerge: Riesenpilze, Vegetation, kein Fels. | origin/main |

## Neu zu bauende Formen (Form A bis K)

| Form | Beschreibung | Mass (Studs) | Farben | ersetzt |
| --- | --- | --- | --- | --- |
| Form A | Basaltsaeulen-Buendel | ca. 28x30x22 | Basalt | ashlands/toyorc basalt-columns |
| Form B | Felsspitzen-Faecher (auch Obsidian-Klingen) | ca. 10x8x11 und 17x19x18 | Basalt, Obsidian | rock-spikes, obsidian-shards |
| Form C | Kleinfels-Set (Brocken, Aufschluss, Trittsteine, Kiesel, Krustenhuegel, Schwefel-Vent, Schnee-Kleinfels) | 3..23 x 3..17 x 0,3..5 | grau, Basalt, Schnee | rock-small, lava-crust-rock, sulfur-vent, rock-snow-small, toy-rock-boulder/chunk/group/outcrop/stepping, toy-pebbles, veg-ember-crust, toy-orc-ember-crust-a |
| Form D | Felsnadel hoch: Sockel (Sitz 32) + Schaft (Sitz 48) | 40x42x36 und 17x16x48 | Basalt (Obsidian-Spitze) | obsidian-spire, spire-base/-shaft |
| Form E | Lava-T-Stueck, Ports vorn/hinten/rechts | 32x32x10 | Basalt + Lava | lava-tee |
| Form F | Standstein/Menhir | ca. 8x6x9 | grau, Basalt | toy-rock-standing-a |
| Form G | Hoehlenwand-Platte (nur falls Ironpeak sie braucht) | 22x5x57 | grau | dwarfhouse-rockwall-* |
| Form H | Kleinkristalle (3 Formen, plus Eis und Glut) | ca. 6x6x5 | rot, blau/Eis, orange/Bernstein | crystal-red-a/b/c, veg-ice-crystal-a/b, veg-ember-crystal |
| Form I | 16 hohe Klippe: Wand, Ende L/R, Ecke innen/aussen | 32x16x16 und 16x16x16 | grau mit Gras/Schnee | toydwarf cliff-wall/-end/-corner/rockwall |
| Form J | Felsueberhang (Reihung fuer Fassaden) | 48x32x32 | grau | dwarfkit/toypeak brow |
| Form K | Klippe mit Seitentuer-Durchgang 10x12 | 48x26x62 | grau | dwarfkit/toypeak postern |

### Gebaute Teile (2026-12-29, Aussehen ueberarbeitet 2026-12-30)

Die Formen tragen keine festen IDs; eine ENV-ID wird erst beim Bau vergeben. ENV-770..813 sind vergeben, weitere ab ENV-814. ENV-692..760 sind fuer die Kit-Sitzung reserviert. Generator `tools/gen/kit_rock_successors.py`, Spec `assets/specs/robelior-rock-successors.json`. Stand: hochgeladen, nicht platziert. Sichtbare Netze und Kollisions-GLB sind nach Roblox hochgeladen (Ids: `assets/catalog/roblox-rock-successor-asset-ids.md`; ENV-793, 796-798 und 808-810 haben keine Kollision). Am 2026-12-30 wurden alle 44 sichtbaren Netze und die 7 geaenderten Kollisionen (ENV-770, 788, 789, 801, 802, 811, 812) unter denselben Ids auf den Quellstand dieses Tages ueberschrieben. Ladeprobe dieser Fassungen in Studio (2026-12-30, neues unveroeffentlichtes Baseplate, `InsertService:LoadAsset`): alle 44 sichtbaren Netze und alle 37 Kollisionen laden, Masse wie in der Spec; nicht platziert, nicht begangen. Danach wurde die Quelle noch einmal geaendert (siehe unten "Zweite Aenderung"); diese 18 sichtbaren Netze und die Kollisionen von ENV-811 und 812 wurden am selben Tag ein zweites Mal unter denselben Ids ueberschrieben (Revision 3) und in Studio geprueft (alle 20 laden, Masse wie in der Spec). Danach wurde nur noch die Schwefelkruste von ENV-788 in der Quelle orange gefaerbt (siehe unten "Dritte Aenderung"): das sichtbare Netz von ENV-788 auf Roblox ist aelter als die Quelle; alle anderen Dateien auf Roblox stimmen mit der Quelle ueberein (SHA256). Die alten Module sind weiter im Einsatz.

| Form | gebaute ID | Teil | offen |
| --- | --- | --- | --- |
| Form A | ENV-770 | Basaltsaeulen-Buendel | - |
| Form F | ENV-771 / ENV-772 | Standstein grau / Basalt | - |
| Form I | ENV-773 / ENV-778 | Klippe 16 hoch, Wand A / Wand B, 32x16x16; im Wechsel setzen, damit sich lange Zuege nicht wiederholen | - |
| Form I | ENV-779 | kurze Wand 16x16x16 fuer 16er-Luecken (toydwarf cliff-wall-c, rockwall-b) | - |
| Form I | ENV-774 / ENV-775 | Ende links / rechts, 16x16x16 | - |
| Form I | ENV-776 / ENV-777 | Ecke innen / aussen, 16x16x16 | - |
| Form I | ENV-780 / ENV-785 | Wand A / Wand B mit Schnee (wie ENV-773 / ENV-778) | - |
| Form I | ENV-786 | kurze Wand mit Schnee (wie ENV-779) | - |
| Form I | ENV-781 / ENV-782 | Ende links / rechts mit Schnee (wie ENV-774 / ENV-775) | - |
| Form I | ENV-783 / ENV-784 | Ecke innen / aussen mit Schnee (wie ENV-776 / ENV-777) | - |

Einzelteile (alte ID -> neue ID). Masse und Funktion wie das alte Modul, ausser beim Felsueberhang (ein Zug ist 32 hoch statt 59), bei der Klippe mit Seitentuer (der gemauerte Rahmen ist verloren) und beim Lava-T (nicht mehr ueberquerbar). Drehpunkt Mitte unten, Kollision als Huellen genau um die sichtbaren Felsen; Form nach dem Vorbild der Gebirgsketten ENV-684..691 (gruppierte, aufrechte Facettenfelsen):

| Form | alte ID | neue ID | Kollision / Funktion |
| --- | --- | --- | --- |
| Form F | `env-toy-rock-standing-a` | ENV-771 grau, ENV-772 Basalt | fest |
| Form C | `env-toyorc-rock-small` | ENV-787 | fest |
| Form C | `env-toyorc-sulfur-vent` | ENV-788 | fest; offenes Loch, Rauch-Anker bei (0, 0, 3), im Spiel dort den Partikel-Emitter setzen |
| Form C | `env-ashlands-lava-crust-rock`, `env-toyorc-lava-crust-rock` | ENV-789 (ein Teil fuer beide, die alten Masse weichen nur um 1 Stud ab) | fest, begehbar; Glut als eigenes Neon-Netz |
| Form C | `env-toydwarf-rock-snow-small` | ENV-790 | fest |
| Form C | `env-toy-rock-boulder-a` | ENV-791 | fest |
| Form C | `env-toy-rock-chunk-a` | ENV-792 | fest |
| Form C | `env-toy-rock-group-a` | ENV-793 | keine, wie bisher |
| Form C | `env-toy-rock-outcrop-a` | ENV-794 | fest |
| Form C | `env-toy-rock-stepping-a` | ENV-795 | fest, vier Trittsteine einzeln begehbar |
| Form C | `env-toy-pebbles-a` | ENV-796 | keine, wie bisher |
| Form C | `env-veg-ember-crust` | ENV-797 | keine, wie bisher; Glut als eigenes Neon-Netz |
| Form C | `env-toy-orc-ember-crust-a` | ENV-798 | keine, wie bisher; Glut als eigenes Neon-Netz |
| Form B | `env-toyorc-rock-spikes` | ENV-799 Basalt | fest, Hindernis; zusammengewachsene stumpfe Gipfel statt einzelner Dornen |
| Form B | `env-ashlands-obsidian-shards`, `env-toyorc-obsidian-shards` | ENV-800 Obsidian (ein Teil fuer beide, die alten Masse weichen um hoechstens 2 Studs ab) | fest, Hindernis |
| Form D | `env-ashlands-obsidian-spire` | ENV-801 + ENV-802 + ENV-803 | fest; Sockel, Schaft und Spitze gestapelt, zusammen 116 hoch (alt 117,5) |
| Form D | `env-toyorc-spire-base` | ENV-801 | fest; ebener Sitz auf 32, Lava-Adern als eigenes Neon-Netz |
| Form D | `env-toyorc-spire-shaft` | ENV-802 | fest; ebener Sitz auf 48, traegt ENV-803 oder die alte Schmiedekrone `env-toyorc-spire-crown` (Hals 7,2) |
| Form E | `env-toyorc-lava-tee` | ENV-804 | Ufer und Boden fest; zwei Lava-Gefahrenkoerper (lava-hazard-1/-2, CanCollide aus); Lava als drei Neon-Netze wie im Kit |
| Form H | `env-toyorc-crystal-red-a` | ENV-805 | fest, nicht leuchtend, wie bisher |
| Form H | `env-toyorc-crystal-red-b` | ENV-806 | fest, nicht leuchtend, wie bisher |
| Form H | `env-toyorc-crystal-red-c` | ENV-807 | fest, nicht leuchtend, wie bisher |
| Form H | `env-veg-ice-crystal-a` | ENV-808 | keine, nicht leuchtend, wie bisher |
| Form H | `env-veg-ice-crystal-b` | ENV-809 | keine, nicht leuchtend, wie bisher |
| Form H | `env-veg-ember-crystal` | ENV-810 | keine, nicht leuchtend, wie bisher |
| Form J | `env-toypeak-brow-a`, `env-toypeak-crag-brow`, `env-dwarfkit-rock-brow` | ENV-811 (Variante A) + ENV-812 (Variante B) | fest; Reihe im 48er-Schritt |
| Form K | `env-dwarfkit-rock-postern`, `env-toypeak-crag-postern` | ENV-813 | fest links, rechts und darueber; Durchgang 10x14x12 frei; nur Schneekappen, kein Gras |

Felsueberhang (Form J): Teile im Abstand 48 nebeneinander setzen, gleiche Hoehe und Drehung, ENV-811 und ENV-812 im Wechsel. Ein Teil ist eine durchgehende Felsbank aus drei gebrochenen Lagen, jede ragt ueber die darunter hinaus. Auf jeder Fugenebene liegt in beiden Varianten derselbe Riss; dahinter laeuft eine gerundete Nase 4 Studs in den Nachbarn (Teilbreite 56 statt 48). Drei Teile sind damit 152 breit (alt etwa 150 ohne Auslaeufer), freie Enden brauchen kein Endstueck. Ebener Fuss, 2 Studs einsenken. Der Generator prueft jede Reihenfolge beider Varianten auf Loecher an der Fuge. Abweichung: ein Zug ist 32 hoch, `env-dwarfkit-rock-brow` war 59 hoch und 70 tief; wer die alte Hoehe braucht, setzt eine zweite Reihe dahinter und darueber (nicht erprobt).

Klippe mit Seitentuer (Form K): Der Drehpunkt ist die Tuermitte auf der Wandflaeche (x = 0, y = 0, Boden) und zugleich die Mitte der Grundflaeche. Frei ist 10x14x12 bei (0, -7, 6); die Oeffnung geht durch die ganze Tiefe. Ragt ein Fels oder eine Kollisionshuelle hinein, bricht der Generator ab. Der gemauerte Tuerrahmen mit Goldband und Raute ist verloren; ENV-813 ist reiner Fels. Wer den Rahmen braucht, stellt ihn als eigenes Prop in die Oeffnung, einen Nachfolger dafuer gibt es noch nicht.

Lava-T: Anschluesse vorn (0, -16), hinten (0, 16) und rechts (16, 0), Bett auf 0,6, halbe Breite 6,2. Der Generator vergleicht den Lavaquerschnitt jedes Anschlusses mit dem Kit-Kanal ENV-673 und bricht bei Abweichung ab. Zwei Marken fuer die Lava-Effekte (`LavaAnchor_main`, `LavaAnchor_arm`) stehen in Spec und Sidecar mit Lage, Groesse und Fliessrichtung nach `docs/FX-KIT.md`; ihre Oberseite liegt ueber dem Relief der Lava. Im Place noch nicht gesetzt, die Wirkung ist nicht geprueft. Die alten Krustenplatten hatten eigene Kollisionskaesten (Trittsteine ueber die Lava); die neuen Platten sind nur Bild, das T-Stueck ist also nicht mehr ueberquerbar.

Felsnadel: alle Teile auf derselben Achse (0, 0) mit gleicher Drehung setzen, Fusshoehen 0 / 32 / 80 wie bisher. Der Generator prueft Achse, Sitze, Standflaeche und dass kein Netz in das naechste ragt. Verloren gegenueber den alten Modulen: Schmiedeherd mit Feuer, Schaedelpfosten, Eisenbaender und Ketten; das sind Props, keine Felsformen, und es gibt dafuer noch keinen Nachfolger.

Die Saeulen des Schafts laufen ueber die Fuge auf 80 in die Spitze weiter: ENV-802 und ENV-803 benutzen dort dieselben sechs Umrisse (`seat_columns()` im Generator). Deshalb beide nur zusammen aendern und nie gegeneinander drehen.

Erste Aenderung vom 2026-12-30 (seit demselben Tag auch in den hochgeladenen Fassungen):

- Alle Teile: Die Eckenfarben werden als sRGB geschrieben. Die ersten hochgeladenen Fassungen (2026-12-29) enthielten lineare Werte, die Roblox viel zu dunkel zeigt; das war die Hauptursache fuer den fast schwarzen Basalt.
- Basalt und Obsidian: eine Farbe je Facette, deutlichere Unterschiede, helle Fasen. Lava-Risse breiter und heller (ENV-789, 797, 798, 801, 802).
- ENV-770: Die lose Saeulentrommel liegt jetzt an den Saeulen an.
- ENV-773..786: Die Kappenstuecke sind entlang gemeinsamer Linien geteilt, statt ineinander zu stecken; an den Ecken treffen sie sich auf Gehrung.
- ENV-788: einzelne gebrochene Schwefelplatten statt einer geschlossenen Haube.
- ENV-801 / ENV-802: Der Fuss des Schafts ist eben geschnitten (keine Fase), die sieben Seitenfelsen laufen mit gleichem Umriss und gleicher Farbe im Sockel weiter.
- ENV-804: drei klare Farbtoene je Lavaschicht, Wellen im Relief, drei Krustenfloesse statt fuenf Platten, Ufersteine.
- ENV-811 / ENV-812: neu als durchgehende Felsbank mit gegliederter Rueckseite. ENV-813: Schnee statt Gras.

Zweite Aenderung vom 2026-12-30 (am selben Tag erneut ueberschrieben, Revision 3):

- Glutrisse von ENV-789, 797, 798, 801 und 802: dunkles Glutorange (`#D93C0E` bis `#F2651A`) statt Gelborange; heller als `#F57416` wirkt auf Neon gelb. Die Lava von ENV-804 bleibt, weil sie an die Kit-Kanaele ENV-610/673 mit gelbweissem Kern anschliesst; auch ihre Ufer behalten den Kit-Ton.
- Schwefelkruste von ENV-788: Ocker und gebranntes Orange statt Gelb.
- Basalt aller uebrigen Ork-Teile: dunkler und fast ohne Blau. Er ist damit dunkler als die Kit-Gebirgskette ENV-688..691 mit ihrem blaugrauen Ton; der Obsidian von ENV-800 ist unveraendert.
- ENV-811 / ENV-812: Die Enden sind gerundet und geschlossen und in beiden Varianten Punkt fuer Punkt gleich (der Generator prueft das); die Schneelippe laeuft ruhiger durch. Pfeiler, Fuss und Bauch der Lagen haben ihre Form behalten, die Huellen der Endbloecke und der obersten Lage sind neu.
- Die `_Neon`-Teile der Risse brauchen wie alle Teile `MeshPart.Color` Weiss. Der fruehere Notbehelf mit getoenter Teilfarbe ist hinfaellig und wird nicht mehr angewendet.

Dritte Aenderung vom 2026-12-30 (nur in der Quelle, nicht hochgeladen, in Studio nicht geladen und nicht geprueft):

- Schwefelkruste von ENV-788: Orange, gebranntes Orange und helles Sandorange; alle neun Toene mit Farbwinkel hoechstens 25 Grad, unterschieden durch die Helligkeit. Netz und Kollision sind unveraendert.

Bekannte Schwaechen (Stand 2026-12-30, Blender-Bilder und Studio-Bilder ohne Platzierung im Spiel):

- Die alte Schmiedekrone `env-toyorc-spire-crown` ist lila, mit hellem Holz; das beisst sich mit dem neuen dunklen Basalt. Unter ihr bleibt ausserdem der ebene Sitz von ENV-802 als Kante sichtbar (Sitz 10,4 breit, Hals 7,2). Sie braucht eine Umfaerbung oder einen Nachfolger im neuen Stil; bis dahin passt nur die Spitze ENV-803 sauber.
- Der Sitz von ENV-801 besteht aus sieben Saeulen, den Verlaengerungen der sieben Seitenfelsen des Schafts; an der Fuge auf 32 bleibt aus der Naehe eine haarfeine waagrechte Linie. Aendert sich ENV-802, muss ENV-801 mit gebaut werden, sein Umriss kommt von dort.
- Die Risse zwischen den Lagen von ENV-811/812 wiederholen sich alle 96 Studs; ein freies Ende ist als gerundete, etwas schmalere Nase zu sehen.
- Die Glutrisse (ENV-789, 797, 798, 801, 802) wirken am hochgeladenen Teil in Studio mit Neon und Weiss glutorange bis rotorange, nicht gelb (neues Baseplate, Standardbeleuchtung). Unter der Beleuchtung und dem Bloom der Spielwelt nicht geprueft.
- Die Schwefelkruste der hochgeladenen Fassung von ENV-788 wirkt in Studio ueberwiegend senfgelb, nur einzelne Platten orange. Sie ist kein Neon-Teil, das Gelb kommt aus den Eckenfarben. Die Quelle ist seither orange gefaerbt (dritte Aenderung); wie das in Studio wirkt, ist bis zum naechsten Upload ungeprueft.
- Unter der Standardbeleuchtung eines Baseplate wirkt auch der dunklere Basalt in Studio blaugrau mit hellen Fasen.
- Zwischen den Deckbloecken von ENV-811/812 bleiben kleine Stufen; bei flachem Blick erscheinen sie als dunklere Streifen im Schnee.
- Die Lava von ENV-804 ist im Modell unbewegt; Bewegung kommt nur ueber die Effektmarken.
- Die Schwefelkruste von ENV-788 hat keine eigene Kollision; die Huelle umfasst nur den Felsring. Sie ist geschlossen, das Loch ist also optisch offen, aber nicht betretbar.

Die Schneefassungen haben dasselbe Netz und dieselbe Kollision wie ihr Grasteil (ID + 7), nur die Kappenfarbe ist anders.

Der neue Klippensatz ENV-773..786 schliesst nicht an die alten Module `env-toydwarf-cliff-*` und `env-toydwarf-rockwall-*` an: Raster, Zellmass und Kollisionskaesten sind gleich, aber Felsflucht, Graskante und Fugenbild passen nicht zusammen. Deshalb nur ganze Klippenzuege ersetzen, nie einzelne Module in einem alten Zug. Mit der kurzen Wand ENV-779 sind alle geraden Laengen im 16er-Raster und beide Ecken gedeckt.

Fugen: Auf jeder Fugenebene liegt in allen Modulen dieselbe Gruppe (ein Kappenstueck, ein Fussstein, zwei Felskeile), sonst nichts; eigene Felsen halten 0,12 Studs Abstand. Der Generator prueft das vom Boden bis zur Oberkante. Ein einzeln stehendes Modul zeigt an der Fugenseite die gerade Schnittflaeche des Kappenstuecks; offene Zugenden deshalb immer mit ENV-774/775 (Schnee ENV-781/782) schliessen.

Gras und Schnee mischen: Die Fugen passen geometrisch zusammen, aber das Kappenstueck auf der Fuge waere halb gruen und halb weiss mit gerader Farbkante. Deshalb innerhalb eines Zugs nicht mischen. Verschiedene Zuege oder Stufen uebereinander duerfen verschieden sein.

Verloren gegenueber den alten Modulen: Mauerwerk mit goldenem Runenband (cliff-wall-a, -c, Ecken), Strebepfeiler und blaues Hammerbanner (cliff-wall-c), geschnitzte Fassade mit Pilastern und Goldraute (cliff-wall-b), Laternen (cliff-wall-a, Ende links, Ecken), Runentafel (Ecke innen), Eiszapfen (rockwall-b, cliff-cap-snow). Die neuen Module sind reiner Fels; wer den Zwergenschmuck braucht, stellt ihn als eigenes Prop davor (Laternen auch als Lichtquelle). Dafuer gibt es noch keinen Nachfolger im neuen Stil. Die Schneefassungen haben die Kappe schon; `env-toydwarf-cliff-cap-snow` entfaellt auf ihnen.

Familien: Vulkan- und Bergfels sind getrennte Familien und werden nicht gemischt.

- Vulkan (Tag `volcano`): ENV-770, ENV-772, ENV-787, ENV-788, ENV-789, ENV-797, ENV-798, ENV-799, ENV-800, ENV-801, ENV-802, ENV-803, ENV-804, ENV-805, ENV-806, ENV-807, ENV-810.
- Berg (Tag `mountain`): ENV-771, ENV-773, ENV-774, ENV-775, ENV-776, ENV-777, ENV-778, ENV-779, ENV-780, ENV-781, ENV-782, ENV-783, ENV-784, ENV-785, ENV-786, ENV-790, ENV-791, ENV-792, ENV-793, ENV-794, ENV-795, ENV-796, ENV-808, ENV-809, ENV-811, ENV-812, ENV-813.

Basaltfarbe (Entscheidung des Eigentuemers vom 30.12.2026): Der dunklere Basalt der Nachfolger bleibt; Vulkan und Berg muessen nicht denselben Farbton haben. Ausnahme: ENV-804 behaelt den Kit-Ton (`RK.DARK`), weil er zwischen den Kit-Kanaelen steht.

## Farbvarianten, die die Kit-Sitzung bauen muss

- ENV-613 Felsbrocken in Basalt ohne Gras (Aschefelsen); ENV-613/601 in grau mit Schneekappe (rock-snow-large, Talus).
- ENV-664..667 Massivteile in grau mit Gras-/Schneekappe fuer Zwergen-Flanken (heute nur Basalt); Schneekappe als Aufsatz fuer ENV-602/623 (cliff-cap-snow).
- ENV-605 Hoehleneingang in Schnee/Eis fuer die Zwergen-Hoehle (ENV-681 deckt die Orks).
- ENV-676 Minenportal: graue Zwergen-Variante noetig (offen); das Vulkan-Teil am toydwarf-Minentor mischt die Familien Vulkan und Berg.

## Zusammenfassung

Stand 2026-12-30, kurz fuer den Eigentuemer. Welche neue ID welches alte Modul ersetzt, steht oben unter "Gebaute Teile".

| Thema | Stand |
| --- | --- |
| Formen A, B, C, D, E, F, H, I, J, K | gebaut; damit hat jede Zeile "fehlt: neu zu bauen" einen Nachfolger |
| Form G (Hoehlenwand-Platte 22x57) | zurueckgestellt bis zum Ironpeak-Redesign, ebenso die drei Zeilen dwarfhouse-rock* |
| Farbvarianten vom Kit | offen, Aufgabe der Kit-Sitzung: Aschefels (613 in Basalt), grosser Schneefels, graue Massivteile, Hoehle in Schnee/Eis; Liste im Abschnitt davor |
| Montagen aus Kit-Teilen (Kulissen, Flanken, Schulter, Talus) | offen, kein Testaufbau gemacht |
| Freigabe der neuen Teile durch den Eigentuemer | offen |
| Farbe des Nachfolger-Basalts (Entscheidung des Eigentuemers) | entschieden am 30.12.2026: der dunklere Basalt bleibt, siehe "Gebaute Teile" |
| Hochladen nach Roblox | sichtbare Netze und Kollisions-GLB der neuen Teile hochgeladen (2026-12-29) und am 2026-12-30 zweimal mit ueberarbeiteten Fassungen unter denselben Ids ueberschrieben (zuletzt 18 Netze und 2 Kollisionen, Revision 3); Ladeprobe in Studio am 2026-12-30 fuer alle 44 Netze und 37 Kollisionen bestanden; die 20 neuen Fassungen sind in Studio geladen und gemessen; danach nur in der Quelle: orange Schwefelkruste des Schwefel-Vents, nicht hochgeladen (dessen sichtbares Netz auf Roblox ist aelter als die Quelle, alles andere stimmt ueberein); nicht platziert, nicht begangen |
| Tausch in den Places und in den Studio-Listen | offen, die alten Module sind weiter im Einsatz |
| Schmuck an den alten Modulen (Mauerwerk, Runen, Laternen, Tuerrahmen, Schmiedeherd, Ketten) | faellt weg, noch kein Nachfolger als eigenes Prop |

Zeilen je Urteil aus der Zuordnung vor dem Bau (Gruppenzeilen zaehlen einmal, 78 Zeilen in den Tabellen A bis F): ersetzt durch ENV-nnn 9, ersetzt durch Montage 12, fehlt: neu zu bauen 33, Farbvariante vom Kit noetig 5, bleibt 16, zurueckgestellt 3. Neu zu bauende Formen: Form A..K (11 Formen).

Ersetzt: 1:1 in der Grundflaeche passt nur ENV-676 (Minenportal) zum toydwarf-Minentor (offen: Vulkan-Teil am Bergfels, graue Kit-Variante noetig); bei Hoehlen, Gipfeln und Kulissen weichen die Masse ab (Montage, nicht 1:1); die Spalte Hinweis nennt jeweils die Abweichung.

Bestaetigt/verworfen aus dem Vorab-Lauf: 613 fuer Aschefelsen nur als Basalt-Variante (nicht direkt); 605/606 fuer Hoehlenmuende: 605 nur fuer Zwerge, Orks 681; 602/623 fuer 32 hohe Klippen ja, aber nicht fuer die 16 hohen toydwarf-Klippen (neu Form I); 618/619 fuer Gipfel ja; 620/621/616 fuer den Vulkankegel: besser 626..663; 684..691 fuer den Vulkanrand verworfen (Gebirgsketten, kein Kraterrand), dafuer als Kulissen-Ersatz; fehlend bestaetigt: Basaltsaeulen, Felsspitzen, hoher Felsnadel, 16 hohe Klippen, Standstein, 22x57-Platten (nur bedingt).

## Ausserhalb des Auftrags (Mensch/Elf)

Nur Namen, nicht bewertet: env-greenvale-rock-a .. -g (Mensch, kleine Props), env-veg-moonstone-crystal, die Elfen-Kits (env-elfkit-*, env-elfland-*, env-surprise-elf-*, z. B. glow-cave-mouth, crystal-vault-door, ruined-moon-arch), env-townkit-*, env-crown* (Haus/Mauer/Zaun/Turm), env-surprise-hum-*.

## Unsicherheiten

- Annahme: alle env-toy-rock-* und env-toy-pebbles-* sind neutrale Bodenfelsen ohne Volkszuordnung und liegen deshalb im Auftrag (Tabelle E); die Sidecar-`realms` sind dort leer oder fehlen. Auch bei env-veg-* ist `realms` leer, das Volk stammt aus Name und Spec.
- Die kleinen toy-rock-Formen (boulder, outcrop) koennten alternativ ENV-613/601 nutzen; als Form C gefuehrt, weil sie unter dem Kit-Raster liegen.
- Kit-Masse stammen aus der Spec (Bounding Box, Studs); Oeffnungen und Ports wurden nicht in Studio gegen die alten Anschluesse gelegt.
- Zeilen mit "Montage" (Kulissen, Flanken, Schulter, Talus) sind Naeherungen; sie brauchen einen Testaufbau.
- toydwarf-Dimensionen stammen von den Specs auf dem Zweig dwarf-landscape-kit; toypeak von hopeful-jennings; die Zweige wurden nicht gemerged.
- markkit und die toy-orc-Gebaeude/Surprises wurden als "bleibt" eingestuft, weil sie gehauenes Mauerwerk oder Props sind; die Felswangen der markkit-Nische koennen anders entschieden werden.
