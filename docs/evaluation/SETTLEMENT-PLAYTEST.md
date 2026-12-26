# Playtest: Siedlungstruhe und Werkbank (#2)

Status: vorbereitet. **Tatsächlich ausgeführt** wurde nur ein Teil (siehe "Was wirklich gelaufen ist"); die Schritte unten sind weiterhin nicht durchgespielt. Die Regeln sind mit Lune gegen einen simulierten Port getestet; Truhe, Prompt, Panel und Remotes sind in Studio ungeprüft.

Es wird nichts gespeichert. Truheninhalt und Werkbankstufe gelten nur, solange der Spieler auf dem Server ist.

## Was wirklich gelaufen ist

2026-12-26, Studio, Hub, Materialien und Gold per Skript vergeben: beide Werkbank-Upgrades, Lagerfeuer, Zelt, Haus sowie die Herstellung von LeatherCap, IronHelm und WardAmulet. Nichts davon betrifft Sammeln, Extraktion oder Reisen; diese Teile sind nicht geprüft. Die Quests leather_cap und make_camp, das Ausblenden des Lager-Prompts für andere Spieler und ein Test mit zwei Konten (#134) sind in Studio nicht gelaufen.

## Sitzung-only: Migration und Rollback

Nichts wird gespeichert, es gibt keine Migration. Der Stand (Truhe, Werkbankstufe, Hideout-Stufe, Quest-Log) liegt nur im Serverspeicher und reist nur über den Transit zwischen Hub und Reich. Rollback: die Änderung zurücknehmen und den Server neu starten; es bleiben keine Daten übrig. Quests starten auf jedem Server neu, daher werden ihre Belohnungen (leather_cap, make_camp: je 2 Bandage) pro Server erneut gezahlt, einmal pro Spieler und Quest innerhalb eines Servers.

## Vorbereitung

1. Eine Entwicklungskopie des Places in Studio öffnen. Nicht `Eldoria-original.rbxl` überschreiben, keinen Produktions-Place verwenden, nicht veröffentlichen.
2. Vorsichtsmaßnahme aus [DEVELOPMENT.md](../DEVELOPMENT.md) beachten: Rojo Live-Sync erst starten, wenn ein echter Entwicklungs-Place ausgewählt und seine ID in `servePlaceIds` eingetragen ist. `default.project.json` enthält diesen Eintrag derzeit **nicht**.
3. Im Worktree `rojo serve default.project.json` starten und das Rojo-Plugin in Studio verbinden. Den Sync im Plugin vor dem Bestätigen prüfen.
4. **Play** starten (nicht **Run**, dort gibt es keinen Spieler) und das Output-Fenster öffnen.

**Voraussetzungen und bekannte Effekte:**

- Das Profil muss laden. In einem veröffentlichten Cloud-Place ohne Studio-API-Zugriff schlägt `GetAsync` fehl, der Ladezustand wird `Failed` und jede Aktion meldet "not loaded". Eine lokale, unveröffentlichte Datei verwenden oder den API-Zugriff aktivieren.
- An der Truhe nimmt der Prompt die Taste `E` an sich. Das Inventar öffnet `B`, auch bei noch offenem Truhenfenster; das Truhenfenster schließt sich dann.
- Ist das Inventar schon offen, wenn die Truhe geöffnet wird, bleibt das Truhenfenster offen und überlappt das Inventar.

## Schritte

| # | Schritt | Erwartetes Ergebnis | Ergebnis |
| --- | --- | --- | --- |
| 1 | Output prüfen | `[Eldoria] Settlement chest online at ...`, keine roten Fehler. Ohne `GreenvalePOIs` erscheint die Zeile erst nach etwa 10 Sekunden | |
| 2 | Truhe suchen: am Teil mit dem Tag `SettlementChestAnchor`, sonst neben `GreenvalePOIs.HomeBase.StashChest`, sonst neben einer SpawnLocation, sonst bei (0, 10, 0) | Eine Holztruhe `SettlementChest` steht sichtbar und erreichbar auf dem Boden | |
| 3 | Mindestens 25 Wood, 15 Stone und 3 Gold sammeln (Gold lassen Banditen fallen) | Die Materialien stehen im normalen Inventar | |
| 4 | An der Truhe den Prompt "Open" halten | Das Panel "Settlement Chest" öffnet sich mit dem Hinweis "Testmodus: wird nicht gespeichert", Truhe 0/20, Werkbank 1/3 | |
| 5 | Menge 10 wählen, bei Wood "Store" drücken | Wood im Inventar -10, in der Truhe +10, Meldung "Stored in the chest." | |
| 6 | "All" wählen, bei Wood "Take" drücken | Wood ist vollständig zurück, die Truhe ist leer. Pro Klick werden höchstens 99 Stück bewegt | |
| 7 | Einen Gegenstand außerhalb der Testliste suchen, zum Beispiel Wolf Pelt | Er erscheint nicht unter "Inventory (can be stored)" | |
| 8 | Etwas einlagern, das Inventar füllen, dann entnehmen | Meldung "Inventory full. Nothing was taken.", Truheninhalt unverändert | |
| 9 | Mit mindestens 10 Wood, 5 Stone und 3 Gold **im Inventar** "Upgrade" drücken | Genau 10 Wood, 5 Stone und 3 Gold weniger, Werkbank 2/3, neue Kosten: 15 Stone, 5 Glowfern und 6 Gold | |
| 10 | Ohne genug Material das Panel ansehen und "Upgrade" drücken | Der Knopf ist ausgegraut und reagiert nicht, nichts wird abgezogen | |
| 11 | Panel offen lassen und mehr als 14 Studs weggehen | Das Panel schließt sich von selbst, nichts ändert sich | |
| 12 | Etwas einlagern und sterben | Das Panel schließt sich. Das Inventar fällt wie bisher in einen Beutel; Truheninhalt und Werkbankstufe bleiben nach dem Respawn erhalten | |
| 13 | Play beenden und neu starten (entspricht einem Rejoin) | Truhe leer, Werkbank wieder 1/3. Eingelagerte Gegenstände sind verloren; das ist in diesem Testmodus so gewollt | |
| 14 | Im Device Emulator (Telefon) die Schritte 4 bis 6 wiederholen | Panel passt auf den Bildschirm, Knöpfe reagieren auf Tippen | |
| 15 | Mit zwei Spielern (lokaler Server) beide die Truhe öffnen lassen | Jeder sieht nur seinen eigenen Inhalt | |

Bei Abweichungen den Output-Auszug, die Schrittnummer und die Mengen vorher und nachher notieren. Besonders wichtig: jede Verdopplung, jeder Verlust und jede Warnung mit `[Eldoria] settlement:`.

## Abweichung von den Anforderungen

Eigentlich darf nur gesicherte Beute eingelagert werden. Da es noch keinen Extraktionsablauf gibt, gelten Wood, Stone, Herb (Anzeigename Glowfern), IronOre, Moonpetal und Glowcap als gesichert, und zwar **nur in Studio** (`STUDIO_TEST_SECURED_ITEMS` in `SettlementSession.luau`). Auf einem veröffentlichten Server wird jedes Einlagern abgelehnt. Ausnahme ist der Hub-Place (`PlaceConfig`, Rolle `hub`): dort nimmt die Truhe jeden Gegenstand außer den Starterwerkzeugen an, und der Inhalt reist mit dem Spieler in ein Reich und zurück ([ADR 0024](../adr/0024-temporary-transit-store-between-places.md)).

## Nicht abgedeckt

- Speicherung über die Sitzung hinaus (#12)
- Extraktion und die echte Kennzeichnung gesicherter Beute (#1, #3)
- Gemeinsame Siedlung für mehrere Spieler
- Rezepte, die von der Werkbankstufe abhängen: gebaut (Stufe 2: LeatherCap, LeatherJerkin, IronHelm; Stufe 3: CopperRing, WardAmulet), in Studio noch nicht geprüft
