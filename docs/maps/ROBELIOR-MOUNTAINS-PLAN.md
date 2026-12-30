# RobelioR Berge und Vulkan: Plan

Bezug: GitHub-Issue #139 (Realm Dwarves: Bergflanken, walkbar) und #149 (Weltbau, Landschaft). Beides bleibt offen; dieses Dokument ist nur der Rahmen fuer die Stein-Module. Quelle der Optik: private Konzeptblaetter (landscape-mountain/-volcano/-overview, nur lokal, nicht im Repo).

## Massstab (Entscheidung)
- 1 Einheit auf dem Konzeptblatt = 4 Studs, Raster 16 Studs. R15 ca. 5,5 Studs. Begehbare Oeffnungen mindestens 12 Studs, Rampen/Treppen hoechstens 45 Grad.
- Das Bergblatt sagt 1 m = 1 Stud, das Vulkanblatt 1,6 Studs pro m: Widerspruch. Gewaehlt wird ein Wert fuer beide, damit Module mischbar sind und der R15 in jede Oeffnung passt.
- Die Karte wurde um 30 % Flaeche verkleinert: ganzer Berg ca. 560 breit x 320 hoch, Vulkan ca. 860 x 430 Studs.
- Meshes unter 64 Studs je Achse und hoechstens 3000 Dreiecke je Mesh (grosse Module sind in mehrere Meshes geteilt).

## Abgrenzung und Wiederverwendung
- Dieses Paket: Fels, Hoehlen, Bruecken/Stuetzen, Vulkan, Berg-Huelle. Zwergenfestung, Hallen, Ruinen, Tuerme gehoeren zur Gebaeude-Session.
- Wiederverwendet: tools/gen/common.py (Farben, Asset-/QA-Helfer), Kiefer-Baustein aus ironpeak.py. Keine neue Abhaengigkeit.

## A. Muster (dieses Paket, erledigt)
Generator `tools/gen/robelior_rock.py`, Vorschau `robelior_rock_preview.py`, Szenen `robelior_rock_scenes.py`, 63 Module ENV-601..663 (Spec `assets/specs/robelior-rock-kit.json`, Quelle `assets/source/eldoria-robelior-rock-kit.blend`).
ID-Bereich: ENV-500.. bleibt fuer Shadowmarsh reserviert (environment-library-v2.json, WORLD-DESIGN.md); dieses Paket nutzt ENV-600.. (auf allen Branch-Spitzen kein Treffer fuer ENV-6xx, Stichprobe, nicht erschoepfend). Frueher ENV-501..514, jetzt ENV-601..614.
Module: 601 Felsblock, 602 Felswand, 603 Gras-Terrassenplatte, 604 Felstreppe (13 Studs breit, 13,0 klar, 26,6 Grad), 605 Hoehleneingang (Basalt-Variante ohne Gras per Palette), 606 Felsbogen, 607 Holzbruecke (Deck 16 Studs hoch, passt auf Terrassen), 608 Wasserfall (32 hoch, breit), 609 Basaltfels, 610 Lavakanal (14 breit), 611 Lavafall (breit), 612 Kristalle, 613 Felsbrocken, 614 Kiefern; neu: 615 Terrassenstufe (Gras, 32x48x16, stapelbar), 616 Basaltstufe, 617 Lavastufe (offener, ca. 18 Studs breiter Lavastrom ueber die Stufe; die Box-Proxy `body-low` endet bei z=14,4 (die Seitenplatten bei z=16); der Lavastrom ist als Gefahrenvolumen `lava-stream` (z 14,4 bis 17,6) hinterlegt, Spieler laufen also nicht darueber, sondern muessen auf den Seitenplatten bleiben), 618 Felsgipfel (ca. 58x46x39 Studs), 619 Gipfelspitze (Schnee), 620 Kegelabschnitt (echter Kegel, Fuss-Radius 29, oben 17, Lavafluesse mit Verzweigung und Lavaseen am Fuss), 621 Kraterrand (Lavasee mit Ueberlauf, verschachtelte Flammen). Neu (Schritt 3): 622 Felsmassiv (ein Schneegipfel), 623 organische Klippe mit Moos (Hull-Proxy), 624 unebener Boden (Hull-Proxys), 625 Bach mit Pool.
Felsfarbe dunkles neutrales Blaugrau, kantige gestapelte Bloecke; Basalt anthrazit.
Lava neu (2026-12-26): Fluesse aus drei verschachtelten geschlossenen Baendern (Rand rot-orange, Koerper orange, Kern gelb-weiss, je eigenes _Neon-Mesh), unregelmaessige Raender, Wellen, abgerundete Lippe, Faelle, Splash-Pools, Lavasee am Fuss, dunkle Krustenplatten (nicht Neon), Tropfen; Lava-Gefahrenvolumen als Hull-Proxys (lava-*), Wasser ohne Proxy. NUR RENDER, nicht im Modul: warmes Licht auf Nachbarfels, Rauch, Glut (in Studio spaeter als PointLight/ParticleEmitter anlegen). Generator ist reproduzierbar (kanonische Reihenfolge, Geometrie-Hash je Modul, zwei Blender-Laeufe gleich).
Status A ehrlich: Module und Renders vorhanden, Kit-Validator 63/63 (Stand 2026-12-27, siehe Abschnitt F fuer ENV-626..663); Abweichungen zum Blatt: die Szene `volcano` ist jetzt der echte Kegel aus Ringsektoren (ENV-626..663, Abschnitt F); die gestufte Basaltstufen-Szene bleibt nur als Vergleich (`volcano_tiers`), Felsen weiter kantig-glatt statt Blatt-Detail, Ruecken/Seiten nicht gegen das Blatt geprueft, keine Architektur. Nicht erledigt: Studio-Test, Upload, Besitzer-Freigabe (nur Agent-Review 2026-12-26).
Fertig wenn: Render geprueft (Vergleich mit Blatt), Katalog (built), committet. Laufweg in den Szenen nur per Raycast auf Kollisionsproxys geprueft ("im Render begehbar"; Ausnahme: die Routen Berg-Bruecke und `volcano_tiers` FAILEN den Test, siehe Abschnitt F). Nicht erledigt: Studio-Test, Upload.

## B. Voller Modulkasten
Weitere Felsvarianten, Hang/Pfad/Kante/Ecke, Seilbruecke, Plattform, Saeule, Lava-Kruste, mehr Kristalle, LOD1/LOD2 als echte Meshes.
Fertig wenn: Render geprueft, mit R15 in Studio begangen, katalogisiert (built/uploaded mit ID/usable), committet.

## C. Berg-Montage
Schalen-Chunks unter 64 Studs, Hoehlenpfade (Ebenen Talzone bis Gipfel), Wasserfall-Kaskade, LOD-Wechsel, Kollisionsproxys je Chunk.
Fertig wenn: Render, R15-Lauf in Studio durch Hoehlen und ueber Bruecken, katalogisiert, committet.

## D. Vulkan
Ebenen -1..+3 (Lavakammer, Basis, Bergwerk, Ruinen, Krater), Lavafaelle und Kanaele, Kristalle als Neon, Gefahrenzonen serverseitig.
Fertig wenn: Render, R15-Lauf, katalogisiert, committet.

## E. R15-Lauftest (erst nach Freigabe des Uploads durch den Besitzer)
Wegwerf-Studio-Place, GLB-Import (Einheit 1 = 1 Stud noch ungeprueft), Neon-Material fuer *_Neon, Vertexfarben pruefen, Proxys als Kollision, Laufen durch Hoehle/Bogen/Treppe/Bruecke.
Fertig wenn: Ergebnis dokumentiert, IDs im Katalog eingetragen.

## F. Vulkan-Muster als echter Kegel (2026-12-27)
Stichprobe ca. 1/3 des geplanten Vulkans (geplant 860 x 430, Muster 288 Durchmesser x 144 hoch). Gerade Kegelflanke aus Ringsektoren (Ringe A..D, Radius 144/112/82/56/34, Sektoren 24/24/42-39/48-36 Grad), Krater aus vier 90-Grad-Sektoren (ca. 56 Studs), drei Lavafluesse bei 90/210/330 Grad mit festen Anschlusspunkten an den Ringnaehten (Position, Breite, Normale), Fusslavaseen, ein Serpentinenpfad (15 Studs breit, Hoehenfeld-Bank mit Einschnitt und Stuetzwand) im 120-Grad-Sektor zwischen den Fluessen bei 210 und 330 Grad bis zum Kraterrand. Hoehenfeld `tools/gen/robelior_cone_field.py` (reines Python), Module `robelior_cone.py`, ENV-626..663. Szene `volcano` (Route gegen Kollisionsproxys, +-6 Studs seitlich, Lava als Gefahr).
Pfad neu geplant (2026-12-27): eine Mittellinie (`WAYPOINTS`, zwei Haarnadeln, Radius 16 bis 17, 357 Studs lang) steuert Bank, Waende, sichtbares Mesh, Kollision und Routentest. Eine Haarnadel, die dem Kegel folgt, steigt 2,62 R; an der inneren Bankkante sind bei 45 Grad nur pi (R - 7,5) erlaubt. Die Haarnadeln steigen deshalb flacher, die Geraden nehmen den Rest als Einschnitt und Aufschuettung (Mittellinie hoechstens ca. 10 Studs vom Kegel entfernt). `path_stats` prueft vor jedem Mesh-Bau Mitte, +-6 und +-7,5 Studs: hoechstens 43,5 Grad. Neue Module 661..663: Flusssektoren, in die der Rand der Pfadwand reicht (626..660 behalten ihre Bedeutung).
Kollision des Pfads: ein Rampenprisma je Mittellinien-Abschnitt, Wandstreifen, Landeplatte am Kraterrand, je Sektor zugeschnitten; Hang-Huellen lassen den Pfadkorridor frei. Geprueft beim Bau: Abweichung Bild zu Kollision auf der Bank hoechstens 0,25 Studs (gemessen 0,22), auf den Wandstreifen hoechstens 3,0 (gemessen 2,96, am Wandfuss neben dem Pfad).
Routentest (nur Raycast auf Proxys, 716 Proben bei Abstand höchstens 0,5 Studs und 25 Seitenpunkten je 0,5 Studs bis ±6 Studs (Stand 2026-12-27, vorher 359 Proben, Seitenpunkte nur 0, ±3, ±6), Start auf ebenem Boden vor dem Fuss): bestanden; Steigung hoechstens 43,5 Grad, Hoehenstufe 1,23 Studs je Stud, freie Breite mindestens 15,5, keine Luecke, keine Seitenfehler, kein Lava- und kein Koerpertreffer. Der Test tastet jetzt gleichmaessig je hoechstens 0,5 Studs ab (vorher bis 1,5 Studs bei einer Rechnung mit 1 Stud) und prueft zusaetzlich eine Koerpersaeule (0,5 bis 5,5 Studs) gegen alle festen Huellen; acht absichtlich falsche Faelle werden abgelehnt (dazu eine Kontrolle ohne Hindernis, die bestehen muss) (`selftest`: Route durch Lava, Route in einer festen Huelle, vier duenne Hindernisse (Wand 0,5 dick ueber die ganze Breite, 2x2-Pfosten seitlich, kurze duenne Wand neben der Mittellinie, Lavastreifen seitlich), nur Koerpersaeule schlaegt an, Kegel entfernt (nur Boden), alle Rampenproxys entfernt (nur Pfadwand/Landeplatte und Boden); Exit 2 = wie erwartet abgelehnt, 3 = Selbsttest kaputt). Ausserdem wird jede Probe mit der geplanten Pfadhoehe (`CF.PATH`, gleiche Segment-Interpolation) verglichen: Abweichung hoechstens 0,5 Studs (gemessen 0,22), Endhoehe 144 erreicht. Die Anfahrt auf dem ebenen Boden vor dem Fuss (r >= 143) hat keine geplante Hoehe und wird nur auf Luecken, Seiten, Gefahr, Koerper und Steigung geprueft. Ohne Kegel weichen 695 von 716 Proben ab. Grenzen des Tests: Teile von 0,5 Studs Dicke oder duenner und Pfosten bis etwa 0,7 Studs koennen uebersehen werden; der aeussere Keil an Kurven jenseits von 6 Studs werden nicht abgetastet.
Offen: Pfadmodule haben bis zu 199 Kollisionshuellen (Kosten in Roblox nicht gemessen); Pfad ist mit 43,5 Grad steil und hat keine Gelaender; die Pfadwaende sind glatter als das Blatt. Der Hang ist ueber 45 Grad steil; Spieler koennten ihn mit der Standard-MaxSlopeAngle ersteigen (serverseitig zu begrenzen). Bergszene (dichter Test 2026-12-27): `mountain` Aufstieg bestanden (265 Proben, 30,6 Grad, Breite 12,8); der Brueckentest FAELLT DURCH (128 Seitenproben ohne Boden bzw. falsche Hoehe, vorher 32 bei grobem Raster; das Bruecken-Deck ENV-607 liegt 0,93 Studs neben dem Modul-Mittelpunkt), schon vor dieser Aenderung. Szene `tiers` (volcano_tiers, Terrassen) FAELLT DURCH im dichten Test: 4 Seitenproben ohne Boden bzw. falsche Hoehe (265 Proben, 30,6 Grad, Breite 12,2); keine Toleranz geaendert, Ursache offen.
Nicht in Studio geprueft, nicht hochgeladen.
ENV-625: Bodenplatte und Boden-Proxy decken jetzt beide 28 x 40 Studs (vorher durch die Einpassung auf ca. 25 x 35 geschrumpft).

## G. Bergketten: Gratmodule ENV-684..691 (2026-12-28)
Für die Ketten des Masterplans (9 Ketten, rund 34.500 Studs, 18 Pässe). Generator `tools/gen/robelior_ridge_kit.py`, Szene und Tests `tools/gen/robelior_ridge_scenes.py`.

| Stück | Stein (Schnee, Gras) | Basalt | Größe in Studs |
|---|---|---|---|
| Grat gerade A (ein Gipfel) | ENV-684 | ENV-688 | 56 x 56 x 57 |
| Grat gerade B (zwei Gipfel) | ENV-685 | ENV-689 | 56 x 56 x 53 |
| Gratbogen 24 Grad | ENV-686 | ENV-690 | 59 x 58,4 x 53 |
| Passflanke (Kettenende) | ENV-687 | ENV-691 | 56 x 56 x 39 bis 41 |

- **Fuge:** gleiches, zur Mittellinie gespiegeltes Profil an allen Enden; Teile dürfen um 180 Grad gedreht und Stein mit Basalt gemischt werden. Fugenebenen gerader Teile 48 Studs auseinander (bis 42 zum Einpassen), Überlappung 4 Studs je Ende. Der Bogen hat 40 Studs Bogenlänge, bei 48 wäre er breiter als 64.
- **Winkel:** jede Fuge darf bis 8 Grad nach beiden Seiten knicken, der Bogen dreht 24 Grad nach rechts, um 180 Grad gedreht nach links. `compose(winkel)`: bis 8 Grad kein Bogen, bis 40 einer, bis 72 zwei; der Rest verteilt sich auf die Fugen.
- **Pass:** Passbreite = Abstand der beiden Füße (x = +28 der Flanke). Die zweite Seite ist dieselbe Flanke, um 180 Grad gedreht.
- **Sperre:** nur senkrechte Kollisionskörper, niedrigste Oberkante 16 Studs, also auch bei MaxSlopeAngle 89 nicht begehbar. Auf unebenem Boden höchstens 6 Studs einsenken.
- **Farbe:** die Vertexfarben enthalten nur Licht von oben, damit ein gedrehtes Teil neben seinem Nachbarn nicht dunkler wirkt.
- **Hoher Gipfel:** kein neues Teil; ENV-622 passt 14 Studs angehoben auf ein gerades Steinteil, ist aber glatter als die Gratteile. Für Basalt gibt es kein Gegenstück.
- **Geprüft (Blender, nur Kollisionskörper):** `robelior_rock_preview.py -- <ordner> ridge`, Kette aus neun Teilen mit einem 168 Studs breiten Pass, Stein und Basalt. Ein kurzer Teil davon läuft im `selftest` mit. Keine Freigabe des Besitzers für einzelne Teile.
- **Upload (Stand 2026-12-29):** Bild- und Kollisionsmodelle von ENV-684..691 sind hochgeladen und von der Moderation freigegeben (IDs in `assets/catalog/roblox-ridge-asset-ids.md`). Aktuell sind die Bildmodelle c2 mit korrigierten Farben, die zu dunklen rim1-Bildmodelle sind abgelöst; die Kollision ist unverändert. Von c2 wurden nur die Vertexfarben von ENV-684 in Roblox geprüft, das Aussehen nicht. In keinem Live-Platz, nicht begangen.
