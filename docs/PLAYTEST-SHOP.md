# Test-Shop in Studio ausprobieren

Ein eigenstaendiger, nur in Studio laufender Test-Shop fuer die noch nicht angeschlossenen Module
`PolicyGate`, `ProductCatalog` und `ReceiptLedger` (ADR 0018). Er ist **nicht** Teil des Spiels:
`default.project.json` bindet nichts davon ein. Er wurde bisher **nicht in Studio ausgefuehrt**;
geprueft sind nur die Logik (Lune-Tests), die statischen Pruefungen und der Rojo-Build.

## Starten

1. `rojo build shop-playtest.project.json --output builds/shop-playtest.rbxl`
2. Die Datei `builds/shop-playtest.rbxl` in Roblox Studio oeffnen (nicht veroeffentlichen).
3. **Play** druecken.
4. Taste **P** oder den Knopf **Test-Shop (P)** unten links.

Kein Rojo-Live-Sync: [DEVELOPMENT.md](DEVELOPMENT.md) verbietet ihn, solange kein echter
Entwicklungs-Place gewaehlt und per `servePlaceIds` freigegeben ist. Nach Code-Aenderungen die Datei
neu bauen und erneut oeffnen. Server und Client bleiben ausserdem untaetig, wenn sie nicht in Studio
laufen oder `PlaceId` nicht 0 ist.

## Szenarien

Jedes Play beginnt mit Policy `erlaubt`, Store `bestaetigt` und leeren Zaehlern. Fuer jedes Szenario
am besten Play stoppen und neu starten; fuer "Wiederholen" muss vorher etwas gekauft worden sein
(sonst kommt `noch kein Beleg`). Die Zufallskiste zeigt immer `ungueltiger Eintrag`.

| Klicks | Erwartet |
|---|---|
| Shop oeffnen | Drei Eintraege `verfuegbar` mit TEST-Preis (10, 5, 50). Die Zufallskiste ist `abgelehnt: ungueltiger Eintrag`, ohne Preis. |
| Zufallskiste: Kaufen | Abgelehnt; verarbeitete Belege und Gutschriften bleiben 0. |
| Trank: Kaufen | Store `committed`, Ledger `PurchaseGranted`, Anwendungen 3, Gutschriften 1. |
| danach: Letzten Beleg wiederholen | Store `duplicate`, Ledger `PurchaseGranted`, Gutschriften weiter 1. |
| Policy einmal klicken (`eingeschraenkt`), dann Kaufen oder Wiederholen | Alle Eintraege ohne Preis; `Verkauf nicht erlaubt`; kein Beleg wird verarbeitet. |
| Policy noch einmal (`Abfrage schlaegt fehl`) | Gleiches Verhalten: im Zweifel wird nichts verkauft. |
| Store einmal (`unbekannt, Schreiben angekommen`), Umhang: Kaufen | Ledger `NotProcessedYet`, Gutschriften 1 (der Schreibvorgang kam an). |
| danach: Wiederholen | Store `duplicate`, Ledger `PurchaseGranted`, Gutschriften weiter 1. |
| Store zweimal (`unbekannt, Schreiben verloren`), Zugang: Kaufen | Ledger `NotProcessedYet`, Gutschriften 0. |
| danach: Store einmal (zurueck auf `bestaetigt`), Wiederholen | Store `committed`, Ledger `PurchaseGranted`, Gutschriften 1. |
| Zugang erneut kaufen | `bereits im Besitz`. |

"Wiederholen" bezieht sich immer auf den zuletzt erzeugten Beleg; ein neuer Kauf ersetzt ihn.
Zu schnelle Klicks beantwortet der Server mit `zu schnell geklickt`.

## Grenzen

- Nicht die echte Eldoria-Welt: nur Baseplate und Spawn, ohne Inventar und Spielsysteme.
- Kein echter PolicyService, kein MarketplaceService, kein `ProcessReceipt`; Policy und Store sind
  Attrappen, Produkt-IDs und Preise sind erfunden.
- Die Eigentuemer-Freigabe eines Produkts wird als erteilt simuliert.
- Vereinfachungen: Der Pass laeuft ueber denselben simulierten Belegweg wie Developer Products, und
  eine Wiederholung wird bei gesperrter Policy ebenfalls blockiert. Beides ist keine Vorgabe fuer die
  spaetere echte Anbindung; bereits bezahlte Kaeufe muessen dort gesondert bewertet werden.
- Nichts wird gespeichert; beim Stoppen oder Verlassen ist alles weg.
- Die serverseitige Ratenbegrenzung und die Oberflaeche haben keine automatischen Tests.
