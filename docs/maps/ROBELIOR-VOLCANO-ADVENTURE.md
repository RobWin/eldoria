# RobelioR-Vulkan als Abenteuer-Gebiet (Konzept)

Status: **Konzept; davon gebaut sind 20 Module und ein in Blender geprüfter erster Slice (Abschnitt 10).** Kein Spielcode; in Studio begangen am 2026-12-28, ohne zu speichern (Abschnitt 10),
Upload der Module erfolgt. Die Bilder in Abschnitt 8 sind Konzeptrenderings aus einem Blender-Skript (`tools/gen/robelior_volcano_concept.py`). Sie benutzen vorhandene Kit-Module (`tools/gen/robelior_rock.py`), die
Ork-Häuser (`tools/gen/orc_house_kit.py`) und Blockout-Teile, die selbst **keine Katalog-Assets** sind (Stand je Baustein in Abschnitt 6). Ergänzt `docs/maps/ROBELIOR-MOUNTAINS-PLAN.md`.

Leitidee: Der glatte Kegel ENV-626..663 (288 x 144 Studs) bleibt **Kulisse in der Ferne** und kommt in diesen Bildern nicht vor. Das
Abenteuer ist ein eigener, sichtbar modularer Berg: ein geschlossenes, terrassiertes Basaltmassiv aus gestapelten kantigen Blöcken,
etwa 900 Studs breit und 512 Studs hoch, mit Treppenwegen, Lavafällen, Höhlen im Fels und einem Vorposten am Fuß.

**Ein Höhenprofil für alles:** Die Funktion `height(x, y)` im Skript bestimmt Luftbild, Spielerblicke, Karte und Querschnitt.
Grundform: Radius = 445 - 0,7 x Höhe, dazu unregelmäßige Absätze; Wege, Plateaus und Lavaläufe sind hineingeschnitten.

## 1. Lage und Zugang (Vorschlag)

- **Vorschlag (nicht festgelegt): Mittelpunkt (6000, 1500)** im Ork-Reich von Vier Reiche. **Norden ist -Z**
  (`src/shared/Eldoria/NavigationMath.luau:4`), auf der Karte also oben.
- Abstände nach `ForestScatterMap.luau`: nächstes Lager `camp_63` (5086, 3074) ≈ 1820 Studs, `camp_40` (7363, 2944) ≈ 1985, nächstes Dorf
  `village_knochengrube` (6200, -500) ≈ 2010, `village_kesselstatt` (7000, 3400) ≈ 2150. Innerhalb von 1800 Studs liegt kein Lager und kein Dorf.
- Nächste Straße: die Linie x = 7000 (Klasse 28), 1000 Studs östlich der Mitte. **Zufahrtsspur** neu: von (7000, 1672) nach Westen, etwa 480 Studs
  bis zur Treppe und dem Palisadentor am Ostrand des Vorpostens. Die Spur muss **um die Entdeckungsstelle ORC-DS04 bei (6861, 1546) herumführen**
  und darf sie nicht überbauen.
- Luftlinie zum Start `start_05` (7500, -500) ≈ 2500 Studs. Das Gebiet ist ein **Ziel, das man sich erlaufen muss**, kein Nebenbei-Ort.
- Geprüft sind nur die Tabellen in `ForestScatterMap.luau`, nicht das Gelände in Studio.

## 2. Ausgänge und Rückweg

- **Kein neuer Ausgang.** Es gelten `ext_aschentor` (7700, -2200), ≈ 4072 Studs nach **Nordnordosten**, und `ext_lavafaehre` (6500, 7700),
  ≈ 6220 Studs nach **Süden**. Ein Ausgang auf der Gegenseite bleibt offene Frage (Abschnitt 9).
- Laufzeit bei Grundtempo 16 Studs/s: Luftlinie zu ext_aschentor ≈ 4:15 min, zu ext_lavafaehre ≈ 6:30 min. Mit Umwegen geschätzt 5-8 bzw. 8-11 min.
- Auf dem Rückweg: Wald-Lager und Streifen, andere Spieler, die Beute abfangen. Das Gebiet ist **riskante Hochbeute**: je tiefer, desto besser
  die Beute, der Heimweg bleibt gleich lang.
- Extraktion läuft wie bisher (`EXTRACT_CHANNEL_SECONDS` 5). In Reich-Orten ist sie **immer aktiv**: `PlaceConfig.runSliceEnabled` liefert für
  die Rolle `realm` immer `true`, für den Hub immer `false`. `ExpeditionConfig.ENABLED = false` gilt nur für die übrigen Testorte.

## 3. Ebenen und was man dort tut

| Ebene | Höhe (Studs) | Inhalt | Spielrolle |
|---|---|---|---|
| **-1 Lavakammer** | -224 bis -128 | Lavasee, Lavaschacht, Basaltstege | Gefahr und Beute: Kampf auf engen Stegen, Kiste auf dem Westsims; gedeckte Route (Treppe zur Höhle hinter dem Vorposten-Hof), **keine Abkürzung** |
| **0 Vorposten** | Boden 0, Hof +16 | Ork-Außenbasis: 4 durchsuchbare Häuser, Wachturm, Tor | Einstieg, erste Kämpfe, Häuser durchsuchen; Brücke, Gipfelpfad und Höhle beginnen hier |
| **+1 Bergwerk** | +128 bis +288 | Minenplatz +128, zwei Stollen (+128, +208) mit Stützen und Kristall | Engpässe, mittlere Beute, Weg ins Innere |
| **+2 Ruinen/Tempel** | +288 bis +448 | Plateau 96 x 96 mit Säulen, Tempelhalle im Fels | Beste Truhen, Elitewache |
| **+3 Krater** | +448 bis etwa +512 | Ring um den Lavasee, Ritualplattform, Felsrand | Boss oder Ereignis, Endtruhe |

**Jede Ebene ist ein eigenes Teilgebiet mit mindestens zwei Zugängen.** Man läuft auf gebauten Treppen und Gesimsen, nicht frei über den Hang.

## 4. Routen, Schleifen, Kampfräume

Alle Wege bestehen aus dem Treppenmodul (16 Studs hoch, 32 lang) und flachen Gesimsstücken. Längen sind aus dem Skript berechnet und gerundet; **ausgenommen** die Lavakammer-Route (türkis), deren Länge aus den Treppenmaßen geschätzt ist.

- **Gipfelpfad (gelb, offen):** Vorposten (+16), zwei Kehren an der Ostflanke, Kraterring (+448). 27 Treppen, ≈ 1150 Studs. Kürzester Weg zum
  Boss, aber ohne Deckung.
- **Minenweg (blau):** Vorposten, Holzbrücke über Lavastrom R1, 7 Treppen, Minenplatz (+128). ≈ 470 Studs. Gestrichelt weiter im Berg:
  Stollen, Treppenschacht, Kraterring.
- **Rückweg Mine - Ruinen (hellgrün):** 10 Treppen und die Brücke über R3, ≈ 520 Studs.
- **Kammweg (grün):** Ruinen, eine Kehre, Kraterring. 10 Treppen, ≈ 500 Studs.
- **Kraterring (weiß):** geschlossener Kreis mit je einer Brücke über die Ausläufe von R1, R2 und R3.
- **Großer Rundweg:** Vorposten, Mine, Ruinen, Krater, Gipfelpfad, Vorposten.
- **Lavakammer-Route (türkis, gedeckt, riskant, länger als außen):** Stollen, Lavakammer, Höhle im Hof des Vorpostens. Sie ist **keine Abkürzung**: Die Treppe
  bei 16:32 braucht für 464 Studs Höhe rund 928 Studs Weg waagerecht, der Außenweg (Minenweg) nur ≈ 470. Dafür liegt sie unter Fels (Deckung vor Spielern
  draußen), führt aber über enge Stege neben Lava zu einer Kiste (Beute) und zu einer Wache. Damit gibt es eine kleine Schleife ohne Kraterbesuch.
  Die gestrichelte Linie in der Karte und die Lage des Schachts im Schnitt sind schematisch, die Treppen im Schnitt gestaucht. Im Schnitt reicht der
  Westschacht (x = -212 bis -194) jetzt von der Lavakammer (-160) über Mine und Hof bis zu den Ruinen (288); der Westsims führt bis zum Schacht.
- **Brücken:** ENV-607 hat die Lauffläche bei 16. Sie steht deshalb am Vorposten auf z = 0, beide Ufer liegen auf 16. Oben gilt dasselbe
  relativ: Brückenfuß 16 Studs unter dem Weg (Rückweg +208, Kraterring +448).
- **Kampfräume:** Hof des Vorpostens (offene Fläche, 3-5 Gegner), Brücke (Engpass, Lava darunter; Folge eines Absturzes offen, Abschnitt 9), Minengalerie (Engpässe mit Stützen als Deckung),
  Tempelplateau (Rundum-Deckung durch Säulen, Wachen + Elite), Kraterring (Boss, Lava-Kante).
- **Beute (Risiko/Gewinn):** Häuser des Vorpostens = geringe Beute, wenig Risiko. Mine = mittlere Beute (Kristall/Erz-Hinweis). Lavakammer = mittlere bis hohe Beute: eine Kiste (`LootContainer`) auf dem Westsims bei x ≈ -160, Weg dorthin nur über Lavastege. Tempelkisten = hohe Beute, Elitewache.
  Boss-Truhe = Höchstbeute. Alle Beute-Container sind `LootContainer`-Marker, durchsuchbar nur von vorn (wie die übrigen Möbel).
- **Optionales Ereignis „Ausbruch“:** Nach X Minuten Laufzeit eines Runs eine Warnung (Rauch, Beben, Lavafall stärker); danach kurz Lava-Zonen auf den
  Kanälen und im Kraterring aktiv, Ausweichen/Deckung. Ein Timer des Runs (nicht pro Frame), rein serverseitig bestimmt.

## 5. Gegner (vorhandene Archetypen)

Aus `src/server/RealmEnemies.luau`: Goblin, Kobold, GiantRat, Skeleton, OrcRaider, DwarfOutlaw, ElfRogue, Bandit, Wolf und WildBoar. Vorhandene Bosse sind
Goblin Warlord (240 HP, 18 Schaden), Grave Knight (300 HP, 18 Schaden) und Bandit Captain (270 HP, 18 Schaden). **Es gibt keinen Troll und
kein Lavawesen**; `GuardKind = "troll"` ergibt OrcRaider.

**Böden aus Meshes brauchen handgesetzte Plätze.** Ein einfacher `EnemyCamp`-Marker berechnet seine Plätze nur auf dem Terrain. Auf Plateaus, in
Stollen und auf dem Kraterring braucht jeder Marker das Attribut `GuardSite` **und** eigene `SpawnPoint`-Teile direkt darunter; dann wird der Boden unter jedem
`SpawnPoint` gesucht. `SpawnPoint` ohne `GuardSite` wird ignoriert (`RealmPlan.luau:701`). Höchstens 5 Plätze je Lager (`MAX_SPAWNS`). Solche
Gegner laufen keine berechnete Runde, sie schlendern um ihren Platz.

| Zone | Marker | Gegner |
|---|---|---|
| Vorposten-Hof | `EnemyCamp` + `GuardSite` + `SpawnPoint`, `GuardKind = "orc"` | OrcRaider |
| Brückenwache | wie oben | 2 OrcRaider |
| Mine | wie oben, `GuardKind = "goblin"` | Goblin, Kobold (das Rudel Kobold/GiantRat gibt es, hat aber keinen festen `GuardKind`; ein eigener Wert wäre **neu**) |
| Ruinen/Tempel | wie oben, `GuardKind = "undead"`, `Boss = true` | Skeleton, Grave Knight |
| Lavakammer | wie oben, `GuardKind = "orc"`, Plätze auf den Stegen | 1 OrcRaider am Ostsims; bewacht auch die Kammerkiste (`GuardSite` der Zone) |
| Krater | wie oben, `Boss = true` | **neu:** eigener OrcRaider-Boss (Arbeitsname „Aschenkönig“) |

**Der OrcRaider-Boss ist neu.** Heute ergibt ein Boss-Lager mit `GuardKind = "orc"` den **Goblin Warlord** (`KIND_BOSSES`). Für einen Ork-Boss
braucht es einen neuen Eintrag und einen Test. Die Truhen einer Zone gehören über denselben `GuardSite` zu ihrer Wache.

## 6. Was schon da ist, was neu ist

| Baustein | Stand |
|---|---|
| Kit-Module ENV-601..625, davon hier unverändert benutzt: Basaltebene ENV-616, Lavastufe ENV-617, Lavakanal ENV-610, Holzbrücke ENV-607, Kristall ENV-612, Kiefern ENV-614 | **vorhanden** (Blender, nicht im Spiel verbaut) |
| Glatter Kegel ENV-626..663 | **vorhanden**, nur Fernkulisse |
| Ork-Häuser, durchsuchbare Möbel, LootContainer-Marker, Gegner-Archetypen | **vorhanden** |
| Lava-**Optik** (`LavaAnchor_`, `LavaFallAnchor_` in `src/shared/Eldoria/FxDefs.luau`) | **vorhanden** |
| Extraktion in Reich-Orten | **vorhanden**, immer aktiv (Abschnitt 2) |
| **Dunkle Varianten** von Treppe und Höhleneingang: ENV-670, ENV-681 | **gebaut** (Blender, Abschnitt 10) |
| Dunkle Varianten von Felsbogen ENV-606 und Felsbrocken ENV-613 (ohne Gras) | **neu** (nur im Konzeptskript umgefärbt) |
| Massivteile ENV-664..668 (Wand, Ecke, Kappe, Strebepfeiler, Terrasse) | **gebaut** (Blender, Abschnitt 10) |
| Kraterrand | **neu** |
| Lavafall über 48 Studs ENV-671, Lavaquelle ENV-672, Lavakurve ENV-673, Lavabecken ENV-674, Kanal mit Brückenpfeiler ENV-675 | **gebaut** (Blender, Abschnitt 10) |
| Gesimsweg mit Geländer ENV-669, Minentor und Tunnel-Set ENV-676..679, Minenstütze ENV-680, Hausplätze ENV-682/683 | **gebaut** (Blender, Abschnitt 10) |
| Tempelsäule, Ritualplattform | **neu** (Blockout in den Bildern) |
| Rauchfahne | **neu** (im Bild einfache Kugeln, im Spiel eher Partikel) |
| Lava-**Schaden** | **komplett neu**: in `src/` gibt es keine Schadenszone für Lava |
| OrcRaider-Boss | **neu** (Abschnitt 5) |
| Ausbruch-Ereignis (Timer und Zonen) | **neu, optional** |
| Extraktion auf Mesh-Böden | **offen**, hier nicht nötig (kein Ausgang im Gebiet) |
| Kollision, LOD, Streaming | **offen im Spiel**: die Massivteile fassen Blöcke zusammen und haben einfache Kollisionskörper, in Studio nur begangen (Abschnitt 10), LOD, Streaming und Leistung nicht gemessen |
| Zufahrtsspur, Wegenetz | **neu** |

## 7. Erster spielbarer Slice (~400 x 400 Studs)

Der Südost-Teil desselben Bergs: Vorposten (Hof, Wachturm, Palisadentor), **4 durchsuchbare Häuser** (Langhütte, Beutehütte, Rippenhütte,
Schrotthütte; Modelle gehören zur Gebäude-Session), **eine Brücke** über R1, der Treppenweg zum Minenplatz (+128) und eine **Minengalerie**.
Der Fels darüber ist im Slice nur Kulisse.
Ziel: Zufahrt laufen, Hof erkämpfen, Häuser durchsuchen, über die Brücke in die Mine, zurücklaufen. Lava zuerst nur als Optik; ein unsichtbares
Hindernis hält Spieler heraus, Schaden folgt in Schritt 2.

## 8. Bilder

![Modul-Übersicht](robelior-volcano/01-modul-uebersicht.jpg)

*Bausteine mit Spielrolle. „Kit“ = vorhandenes Modul, „neu: dunkle Variante“ = umgefärbtes Kit-Modul, „neu“ = Blockout. Nicht im gleichen Maßstab;
die blaue Figur (5,5 Studs) gilt nur ungefähr.*

![Zonenkarte](robelior-volcano/02-zonenkarte.jpg)

*Das Modell von oben, Norden (Welt -Z) oben. Zonen 1-6, Routen, Brücken, Gegner (rot), Beute (gold). Die grünen Pfeile zeigen nur die Richtung der
Ausgänge.*

![Querschnitt](robelior-volcano/03-querschnitt.jpg)

*Geknickter Schnitt durch dasselbe Höhenprofil: links von der Mitte zu den Ruinen (Westnordwest), rechts zum Vorposten (Ostsüdost). Stollen und
Lavakammer sind offen gezeigt. Figuren 3x, Boss 5x vergrößert.*

![Luftbild](robelior-volcano/04-slice-luftbild.jpg)

*Ganzer Berg von Südosten: Vorposten vorn rechts, Brücke über R1 vorn, Minenplatz links, Gipfelpfad rechts. Die Ruinen liegen auf der abgewandten
Westseite.*

![Vorposten](robelior-volcano/05-slice-vorposten.jpg)

*Hof des Vorpostens auf Spielerhöhe, Blick zum Berg. Blau = Spieler, rot = Orc-Wachen, violett = Anführer.*

![Brücke zum Minenweg](robelior-volcano/06-slice-bruecke-mine.jpg)

*Kurz vor der Holzbrücke am Fuß von R1, dahinter die Treppen zum Minenplatz.*

Neu rendern: `mise exec -- blender --background --factory-startup --disable-autoexec --python tools/gen/robelior_volcano_concept.py -- [lineup] [map] [section] [aerial] [outpost] [bridge] [--draft]`.

## 9. Offene Fragen

1. Ausgang auf der Gegenseite des Vulkans (kürzerer Heimweg, entwertet aber den Fernweg)?
2. Lava-Schaden: Tick-Schaden, Rückstoß oder sofortiger Tod? Verhalten mit Rüstung? Ein Sturz von der Brücke landet in der Lava.
3. Ausbruch-Ereignis ja/nein, Auslöser (Zeit oder Boss)?
4. Boss: neuer Eintrag „OrcRaider-Boss“ mit eigenen Werten, oder vorerst der vorhandene Goblin Warlord?
5. Genaue Position (6000, 1500) und Spur-Verlauf nach Prüfung mit der Karte in Studio.
6. 512 Studs Höhe: 27 Treppen bis zum Krater sind über eine Minute reiner Aufstieg. Reicht für das Spiel ein niedrigerer Berg?

## 10. Gebaut: Module ENV-664..683 und erster Slice

**Hauptweg und Absturzkanten in Blender geprüft** (Kollisionskörper). In Studio wurde die Korrektur auf dem stehenden ersten Aufbau ergänzt und begangen; der korrigierte Builder lief dort noch **nie als Ganzes** (siehe „Absturzkanten“). Generator: `tools/gen/robelior_volcano_kit.py` (eingehängt in
`tools/gen/robelior_rock.py`), Daten in `assets/specs/robelior-rock-kit.json`, je Modul ein Sidecar mit Asset-IDs (hochgeladen 2026-12-28, Moderation bestanden; Liste in `assets/catalog/roblox-volcano-asset-ids.md`). Per `InsertService:LoadAsset` geprüft sind nur ENV-664 und ENV-607, die übrigen 21 nicht einzeln.

Slice: `tools/gen/robelior_slice_export.py` exportiert die Platzierungen, `tools/studio/vr_volcano_slice.luau` baut daraus in einer Wegwerf-Test-Place den Ordner `VierReiche_Vulkan`. Der Export schreibt Platzierungen, `ROUTE` und `BRANCH` auch in die Luau-Datei; `tests/volcano-slice-data.test.mjs` prüft, dass beide gleich sind. Eine Studio-Begehung des ersten Aufbaus (2026-12-28) fand die unten genannten Fehler; der korrigierte Builder muss noch einmal als Ganzes laufen.

- **20 Module**, jedes höchstens 3000 Dreiecke, Grundfläche unter 64 Studs, Pivot unten in der Mitte, einfache Kollisionskörper.
  Lava ist ein eigenes `_Neon`-Mesh; ihre Gefahrenkörper heißen `lava-*`.
- Lava läuft über feste Anschlüsse (Bett 0,6 über dem Pivot, halbe Breite 6,2): Quelle ENV-672, Fall ENV-671 (alle 48 Studs stapelbar), Kanal, Becken ENV-674.
  So beginnt und endet kein Strom in der Luft.
- Wachturm und Palisadentor kommen aus `tools/gen/orc_house_kit.py`, sie wurden nicht neu gebaut.

**Slice** (`volcano_slice` in `tools/gen/robelior_rock_scenes.py`): Zugangstreppe, Tor, Hof 192 x 160 auf +16 mit vier Ork-Häusern als **Platzhalter** und
Wachturm, Brücke ENV-607 über R1, 7 Treppen, Minenplatz 96 x 64 auf +128, Stollen-Rundgang mit zwei Toren und einem blinden Gang, Aussichtspunkt.
Der Grundriss ist auf ein 32-Stud-Raster **begradigt** und stimmt nicht genau mit den Koordinaten des Höhenprofils aus den Abschnitten 3 bis 5 überein.

Prüfung gegen die Kollisionskörper, Häuser eingeschlossen, Tor offen:

| Messung | Hauptweg | Blinder Gang |
|---|---|---|
| Proben (je 0,5 Stud Weglänge, je 25 Seitenpunkte im Abstand 0,5 bis ±6 Studs) | 2012 | 85 |
| Lücken, Lava-Treffer, Körper im Fels | 0 | 0 |
| Steilste Stelle (über 3 Studs) | 30,9° | 0° |
| Größte Abweichung von der Planhöhe | 0,3 Studs | 0 |

Die Zahlen gelten für den dichten Test (Stand 2026-12-27; vorher Proben nur bei 0, ±3, ±6 Studs und je Stud, dort 1007 und 43 Proben mit gleichen Ergebnissen). Der Test kann Teile von 0,5 Studs Dicke oder dünner und Pfosten bis etwa 0,7 Studs übersehen und tastet den äußeren Keil an Kurven jenseits von ±6 Studs nicht ab. Höhenstufe je 1 Stud, Steigung über 3 Studs.

Kleinste gemessene Breite auf dem Hauptweg: 12,0 Studs (auf der Brücke, seit dem Geländer; vorher 12,5). In den Stollen misst dieser Wert die Wände nicht mit; dort belegen nur die Körperproben bis 6 Studs
links und rechts der Mitte die 12 Studs. Der Selbsttest lehnt vier absichtlich kaputte Wege ab: Brücke fehlt, Haus auf dem Weg, Treppe fehlt, Fels im Stollen; dazu zwei kaputte Aufbauten für den Kanten-Scan (unten). Der Test `selftest` prüft zusätzlich eine Kontrolle ohne Hindernis (besteht) und vier dünne Hindernisse zwischen den alten Proben (Wand 0,5 dick, Pfosten 2 x 2 bei 4,5, dünne Wand neben der Mitte, Lavastreifen bei 3,5 bis 5,5); jedes wird über das erwartete Feld abgelehnt.

### Absturzkanten (2026-12-28)

Fehler im ersten Aufbau: sechs Massivzellen waren offene Schächte bis z = 0 (einer direkt am Minenplatz, 128 Studs tief, ohne Ausweg), im Osten lag eine offene
Bucht (x 224..288, y 192..288), und an vielen Kanten fehlte ein Schutz. In Studio gemessen: 71 Studs Sturz vom Absatz +96 zum Lavafall, 32 Studs von der
Südkante des Minenplatzes. Behoben **nur mit vorhandenen, hochgeladenen Modulen**: jede Säule hat jetzt ihr Deckstück, die Bucht ist mit vier Wandblöcken gefüllt,
Geländer ENV-669 stehen an offenen Kanten, die Brücke hat ein Geländer aus Minenstützen ENV-680, und Fels ENV-664/667/668 schließt die Übergänge vom Weg auf den
Berghang. Der Kristall am Minenplatz ist 6,6 Studs tiefer gesetzt. Zufallsfolge und Höhen des Berges sind unverändert.

Der **Kanten-Scan** (`tools/gen/robelior_edge_scan.py`, Aufruf `slice-edges`) sucht vom Weg aus alle erreichbaren Standplätze, ohne Ork-Häuser wie im
Studio-Aufbau, mit Körperradius 1. Er meldet Stürze über 16,5 Studs, Stürze in Lava und Stellen ohne Rückweg. 16-Stud-Stufen bleiben offen.

| Gemeldete Standplätze (1-Stud-Raster) | Erster Aufbau | Jetzt |
|---|---|---|
| Sturz über 16,5 Studs | 8681 | 0 |
| Sturz in Lava | 227 | 0 |
| Weg in eine Falle ohne Rückweg | 1449 | 0 |

Der Selbsttest muss die beiden in Studio gemessenen Stürze und den Schacht im ersten Aufbau melden, ebenso ein einzelnes entferntes Geländer.
**Grenzen:** Geländer (4 Studs) halten Gehende auf, keine Springenden; wer absichtlich darüber springt, fällt. Dass es von dort einen Rückweg gibt, sagt nur der Blender-Scan. Auch in die Lava kann man
absichtlich springen. Flächen über 80° gelten als nicht begehbar, Oberkanten von Geländern, Lavabänken und Brückenpfeiler zählen selbst als Schutz. Das ist eine
Annahme des Scans, kein Studio-Ergebnis.

**Studio-Begehung der Korrektur (2026-12-28, nicht gespeichertes Testfenster):** 97 Module ergänzt und der Kristall auf dem ersten Aufbau tiefer gesetzt.
Die Strecke R01..R27 wurde in 63 s gelaufen, 11 Kanten ohne Sturz; die Bucht endet bei Roblox x = -289. Mit Sprung (JumpHeight 7,2) kommt man über
Geländer: 80 Studs tiefer am Westabsatz, 48 an Ecke und Weg, 16 an Brücke, Außenposten und Höhlendach. An der Ecke nennt der Scan als erste Landung
32 Studs tiefer, gemessen wurden 48; nicht geklärt. **Nicht geprüft:** ob man von den Landestellen wieder hinaufkommt.

Die folgenden Bilder zeigen noch den **ersten** Aufbau.

![Slice Luftbild](robelior-volcano/slice-luftbild.jpg)

![Slice von Südwesten](robelior-volcano/slice-westen.jpg)

![Hof auf Spielerhöhe](robelior-volcano/slice-vorposten.jpg)

![Brücke und erste Treppe](robelior-volcano/slice-bruecke.jpg)

![Minenplatz](robelior-volcano/slice-minenplatz.jpg)

![Stollen](robelior-volcano/slice-stollen.jpg)

Bodenfläche, Himmel, Figuren und Lichtschein in den Bildern gehören nicht zu den Modulen.

**Offen:** Lava-Schaden, Gegner, Beute, Türen und Tor als bewegliche Teile, Hausgestaltung (anderes Team), Kraterrand,
Zahl der Teile und Dreiecke im Spiel, Lauf des korrigierten Slice-Builders als Ganzes und Rückwege nach Sprüngen in Roblox.

Neu rendern und prüfen: `mise exec -- blender --background --factory-startup --disable-autoexec --python tools/gen/robelior_rock_preview.py -- <Ordner> slice`,
Kanten-Scan mit `slice-edges` (Exit-Code 0 = nichts gemeldet), Selbsttest mit `slice-selftest` (Exit-Code 2 = alle Fälle wie erwartet abgelehnt).
