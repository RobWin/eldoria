# Eldoria Werkzeuge (Studio-Plugin)

Ein Studio-Fenster mit austauschbaren Modulen zum Bauen der Karte. Heute gibt es ein Modul, **Berg** (Roblox Terrain,
setzt auf das vorhandene Gelände auf). Weitere Formen (Tal, See, Fluss, Plateau, Kartenrand, Bewuchs, Spielpunkte) sind
eigene Module in `tools/studio/eldoria-tools/modules/`, die dieselbe Hülle nutzen.

Code: `tools/studio/eldoria-tools/`. Tests: `tests/studio-tools/` (laufen in `lune run tests/run.luau`).

## Installieren

Nur in einem Wegwerf- oder Testplatz ausprobieren: Terrain-Module überschreiben Voxel in ihrem Bereich (rückgängig mit
**Strg+Z** oder dem Knopf *Letzten entfernen*).

```powershell
rojo build tools/studio/eldoria-tools.project.json --output "$env:LOCALAPPDATA\Roblox\Plugins\EldoriaTools.rbxm"
```

Danach Studio neu starten (oder *Plugins → Manage Plugins → Reload*). In der Leiste *Plugins* erscheint die Gruppe
**Eldoria** mit dem Knopf **Werkzeuge**; er öffnet das Fenster. Zum Entfernen die Datei `EldoriaTools.rbxm` löschen.
(Mit mise: `mise exec -- rojo build …`.)

## Bedienung

1. Modul wählen (oben).
2. Einstellungen anpassen (für den Berg: Höhe, Breite, Schroffheit, Seed, Schnee).
3. **Ort auf der Karte:** Knopf *Punkt im Fenster anklicken* (bzw. *Pfadpunkte* / *Ecken der Fläche*), dann in die 3D-Ansicht
   klicken. Ein orangefarbener Marker zeigt die Auswahl. Esc beendet die Auswahl.
4. **Erzeugen.** Es entsteht ein Undo-Schritt.
5. **Letzten entfernen** macht das zuletzt Erzeugte (egal welches Modul) wieder rückgängig, ohne Terrain zu zerstören, das
   vorher da war. Was nach dem Erzeugen von Hand geändert wurde, bleibt stehen (die Meldung zählt es).

Die Liste der erzeugten Dinge (für *Entfernen*) gilt nur für diese Studio-Sitzung. Danach hilft nur Strg+Z, solange die
Undo-Schritte noch da sind.

## Aufbau

| Datei | Aufgabe |
| --- | --- |
| `init.plugin.luau` | Fenster, Klick-Auswahl, Marker, Studio-Dienste (nur UI, keine Regeln) |
| `core/Controller.luau` | Zustand und Aktionen ohne UI: Modul wählen, Werte, Eingabe, Erzeugen, Entfernen, Undo-Schritt |
| `core/Registry.luau` | Modul-Schnittstelle prüfen, Parameter bereinigen, Module laden (ein kaputtes Modul stoppt die anderen nicht) |
| `core/InputState.luau` | gesammelte Eingabe: Punkt, Pfad oder Fläche |
| `core/TerrainIO.luau` | Voxel schreiben mit Sicherung (`paint`), Wiederherstellen (`restore`), Bodenhöhe aus den Voxeln (`groundSampler`) |
| `lib/TerrainMath.luau` | reine Berg-Mathematik (Höhe, Material, Seed), ohne Roblox-API |
| `modules/mountain.luau` | das Berg-Modul |
| `modules/solid.luau` | macht harte Objekte ohne Kollision fest, siehe „Kollision reparieren“ |

## Modul-Schnittstelle

Ein Modul ist ein ModuleScript in `modules/`, das diese Tabelle zurückgibt (geprüft von `Registry.validate`):

```lua
return {
	id = "berg",                 -- a-z, 0-9, - _
	title = "Berg",              -- deutsch, wird im Fenster gezeigt
	inputs = "point",            -- "point" | "path" | "area" | "none"
	params = {                   -- erzeugt die Eingabefelder
		{ key = "height", label = "Höhe (Studs)", type = "number", default = 240, min = 40, max = 600 },
		{ key = "snow", label = "Schnee", type = "boolean", default = true },
		-- { key = "art", label = "Art", type = "choice", default = "a", options = { "a", "b" } },
	},
	plan = function(params, input, sampleHeight) end, -- rein, bei gleichem Seed gleich; input = {point=}|{path=}|{area=}, Punkte {x,y,z}
	apply = function(plan, services) end,             -- schreibt in den Platz, gibt einen record zurück (record.summary = Text fürs Fenster)
	remove = function(record, services) end,          -- macht apply rückgängig
}
```

`services` (vom Fenster oder von Tests eingesetzt): `Terrain`, `Workspace`, `makeRegion(x0,y0,z0,x1,y1,z1)`, `newSampler()`
bzw. `sampleHeight(x, z)`, `ensureSlot(slot, materialName, {r,g,b})`, `folderFor(id)` (Ordner `Workspace.EldoriaTools/<id>`),
`yield()`, `history`, `log`. Module greifen nur darauf zu, nie auf Globals wie `Region3`; dadurch laufen sie in Lune-Tests mit
einem falschen Terrain (`tests/studio-tools/support.luau`).

Regeln für Terrain-Module: schreiben nur über `TerrainIO.paint` (sichert jedes geänderte Voxel), `remove` über
`TerrainIO.restore`; Voxel nur auf dem 4-Studs-Raster; Instanzen unter `Workspace.EldoriaTools/<id>` anlegen und im
`record` merken, damit `remove` sie wieder löscht.

## Was die Hülle den Modulen bietet (Stand 2026-12-23)

- `services.ServerStorage`, `services.AssetService` (Module dürfen auch `game:GetService` nutzen).
- `services.sampleHeight(x, z)` gilt während `apply` (derselbe Voxel-Sampler wie bei `plan`), `newSampler()` liefert pro Lauf einen frischen.
- **Doppelklick-Schutz:** Während `generate`/`remove` läuft (beide warten auf Terrain und Assets), sind Erzeugen und Entfernen gesperrt (`controller.busy`).
- `record.notes` (Liste von Texten, z. B. Gründe für Platzhalter) erscheint unter der Zusammenfassung.
- Module ohne eigenes Undo (z. B. mapedge) zeichnen die Hülle trotzdem in einem Undo-Schritt auf; Strg+Z und „Entfernen“ nicht mischen, zuerst Entfernen.
- Entfernen läuft immer vom Neuesten zum Ältesten.

Offen / nicht geprüft: Ob `require("./river")` in `lake`/`valley` auch innerhalb des geladenen Plugins funktioniert (nur zwischen Geschwister-ModuleScripts im Platz und in Lune geprüft), und ob `TerrainIO.restore` Wasser (LiquidOccupancy) unter einem darüber gebauten Berg erhält: `paint`/`restore` schreiben nur Feststoff-Kanäle; ein Studio-Test dazu fehlt noch.

## Berg-Modul

Parameter: Höhe (Gipfel in Studs, wird auf die Zielhöhe kalibriert), Breite (Rand, auf Vielfache von 8 gerundet),
Schroffheit 0–1 (Grat-Detail und Felsanteil), Seed (ändert Lage der Gipfel und das Rauschen), Schnee.
Der Berg wird auf die gemessene Bodenhöhe gesetzt (`groundSampler`), reicht 8 Studs unter den Boden und läuft am Rand auf
null aus; vorhandenes Terrain wird nie dünner gemacht. Materialslots 40–44 (Gras, Boden, Fels, Schiefer, Schnee).

## Kollision reparieren

Das Modul **Kollision** ([#588](https://github.com/RobWin/eldoria/issues/588)) findet sichtbare Teile, durch die Spieler hindurchlaufen,
nach denselben Regeln wie *Prüfung*, und macht sie fest. Zuerst in einer Kopie des Platzes ausprobieren.

1. Mit *Nur anzeigen* laufen lassen (Voreinstellung) und die Liste lesen. Die Art wird aus den Namen geraten.
2. *Nur anzeigen* ausschalten und erneut erzeugen. Bäume bekommen einen unsichtbaren `TrunkCollider`, Felsen und Gegenstände
   werden selbst fest. Pflanzen, Stoff, Licht, Wasser, Türen und flache Bodenteile bleiben unberührt. Auch flache Wurzelflächen und Pilzkappen bleiben durchlässig
   (Befund aus dem alten „Vier Reiche“ am 30.12.2026: gut die Hälfte der Treffer waren solche Bodenpflanzen). Dornenbüsche werden fest.
3. *Auch Gebäude und Mauern* nur dazuschalten, wenn danach jede Tür und jeder Raum abgelaufen wird: Die Form berechnet Roblox.
4. *Letzten entfernen* setzt alles zurück, was dieses Modul im Platz je geändert hat (Attribut `EldoriaSolid`).

Ohne Fenster, in der Befehlszeile: `solid.apply(solid.plan({ preview = true }), { Workspace = workspace, Terrain = workspace.Terrain })`.
Bäume gelten nur dann als versorgt, wenn in ihrer Mitte schon etwas Festes steht; der Stamm des Nachbarbaums zählt nicht. Steine zählen ab 0,8 Studs Höhe.
Grenzen: Andere Teile, in deren Kern schon etwas Festes liegt, gelten als versorgt. Studio-Test am 30.12.2026 in einer Kopie der
Elfen-Lichtung: Zurücknehmen stellte alle Teile wieder her, aber Pflanzen galten als hart und 68 kleine Fichten fehlten. Beides ist
seitdem geändert, bisher nur in Lune geprüft.

## Stand der Prüfung

- **Lune (automatisch):** Registry, Eingabe, Berg-Mathematik, Voxel-Sicherung und -Wiederherstellung mit einem falschen
  Terrain (inkl. 1/255-Quantisierung, nachträglich geänderte Voxel, Abbruch mitten im Schreiben), Berg auf unebenem Boden
  (nichts schwebt, nichts außerhalb des Bereichs, Entfernen stellt exakt her), Controller mit Undo-Schritt-Aufrufen.
- **Studio (lokale Wegwerf-Kopie, 2026-12-23, ohne Plugin-Fenster):** `ReadVoxelChannels`/`WriteVoxelChannels` mit dem echten Terrain:
  Berg 600 × 600 erzeugt in 1,6 s (172.525 Voxel), Entfernen stellte das Terrain Voxel für Voxel exakt wieder her (gleicher
  Hash über 551.546 Voxel). Der Boden-Sampler aus den Voxeln las 22.500 Spalten in 0,8 s und lieferte die Voxel-Höhen
  (34,0 an der Plattform). Das Raycast-Verfahren lag 2 bis 3 Studs zu hoch und ist deshalb nicht in Gebrauch.
- **Nicht in Studio geprüft:** das Fenster selbst (Layout, Klick-Auswahl, Marker, Theme) und der Undo-Schritt aus dem
  Plugin heraus. Die Studio-Plugin-API war für den Agenten gesperrt („studio.plugin:apis nicht erlaubt“); das Fenster
  muss einmal von Hand getestet werden.
