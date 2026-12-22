# Test-Shop in Studio ausprobieren

Ein eigenstaendiger, nur in Studio laufender Test-Shop fuer die noch nicht angeschlossenen Module
`PolicyGate`, `ProductCatalog` und `ReceiptLedger` (ADR 0018). Er ist **nicht** Teil des Spiels:
`default.project.json` bindet nichts davon ein. In Studio angeklickt wurden Liste,
Kaufdialog, Erfolg, Besitz, offene Bestaetigung, eingeschraenktes Konto und erneute Zustellung.
**Nicht** angeklickt: "lookup fails", "unbekannt, verloren", die Kategorie-Reiter, kleine Bildschirme,
Gamepad und Touch.

## Starten

1. `rojo build shop-playtest.project.json --output builds/shop-playtest.rbxl`
2. Die Datei `builds/shop-playtest.rbxl` in Roblox Studio oeffnen (nicht veroeffentlichen).
3. **Play** druecken.
4. Taste **P** oder den Knopf **Shop [P]** unten links.

Kein Rojo-Live-Sync: [DEVELOPMENT.md](DEVELOPMENT.md) verbietet ihn, solange kein echter
Entwicklungs-Place gewaehlt und per `servePlaceIds` freigegeben ist. Nach Code-Aenderungen die Datei
neu bauen und erneut oeffnen. Server und Client bleiben ausserdem untaetig, wenn sie nicht in Studio
laufen oder `PlaceId` nicht 0 ist.

## Oberflaeche

Das Fenster **Merchant** ist die Spieleransicht (Englisch wie das Spiel), mit dem Hinweis
`TEST SHOP - no Robux, nothing is saved`:

- Reiter `All`, `Cosmetics`, `Supplies`, `Access`; links die Karten mit Icon, Name und Preis
  (`10 R$ (test)`) oder Zustand (`Owned`, `Confirming`, `Unavailable`).
- Rechts die Details der gewaehlten Karte (`You get`, `Duration`, `Uses`, `Also earnable in game`,
  Preis) und genau ein Kaufknopf. Das erste Angebot ist vorausgewaehlt.
- **Buy** oeffnet erst eine nachgestellte Kaufabfrage mit `Cancel` und `Buy`.
- Das Ergebnis erscheint als Banner unten im Fenster.
- Verbrauchsgueter lassen sich erneut kaufen; Umhang und Zugang zeigen nach dem Kauf `Owned`.

Unten rechts liegen, getrennt und eingeklappt, die **Tester-Werkzeuge** (deutsch): Policy-Modus,
Store-Modus, **Offenen/letzten Kauf erneut zustellen**, die abgelehnten Eintraege mit Grund sowie
Status und Protokoll. Die Zufallskiste ist **nur noch dort** zu sehen.

## Szenarien

Jedes Play beginnt mit Policy `erlaubt`, Store `bestaetigt` und leeren Zaehlern. Fuer jedes Szenario
am besten Play stoppen und neu starten. "Kaufen" heisst: Karte waehlen, **Buy**, in der Abfrage **Buy**.
"Wiederholen" heisst: **Offenen/letzten Kauf erneut zustellen** in den Tester-Werkzeugen.

| Klicks | Erwartet |
|---|---|
| Shop oeffnen | Drei Karten mit TEST-Preis (10, 5, 50). Keine Zufallskiste; sie steht in den Tester-Werkzeugen mit Ablehnungsgrund. |
| Trank: Kaufen | Banner `... is yours now.`; Store `committed`, Ledger `PurchaseGranted`, Gutschriften 1, `You have 3 uses.` |
| danach: Wiederholen | Store `duplicate`, Ledger `PurchaseGranted`, Gutschriften weiter 1. |
| Policy einmal klicken (`eingeschraenkt`) | Karten ohne Besitz zeigen `Unavailable` mit Erklaerung, Kaufknopf gesperrt. Wiederholen stellt vorhandene Belege trotzdem zu (bereits bezahlt). |
| Policy noch einmal (`Abfrage schlaegt fehl`) | Gleiches Verhalten: im Zweifel wird nichts verkauft. |
| Offener Kauf (Store `unbekannt ...`), Store `bestaetigt`, Policy `eingeschraenkt`, Wiederholen | Genau eine Gutschrift, Banner `... is yours now.`; neue Kaeufe bleiben gesperrt. |
| Store einmal (`unbekannt, Schreiben angekommen`), Umhang: Kaufen | Banner `still being confirmed`, Karte `Confirming`, Kauf gesperrt; Gutschriften 1. |
| danach: Wiederholen | Store `duplicate`, Banner `... is yours now.`, Karte `Owned`, Gutschriften weiter 1. |
| Store zweimal (`unbekannt, Schreiben verloren`), Zugang: Kaufen | Karte `Confirming`; Gutschriften 0. |
| danach: Store einmal (zurueck auf `bestaetigt`), Wiederholen | Store `committed`, Karte `Owned`, Gutschriften 1. |
| Zwei offene Kaeufe: Store `unbekannt ...`, Umhang und Trank kaufen, Store `bestaetigt`, zweimal Wiederholen | Beide Karten `Confirming`; jede Wiederholung stellt den jeweils aeltesten offenen Kauf zu. |

Solange ein Kauf offen ist, lehnt der Server einen weiteren Kauf desselben Angebots mit `pending`
ab. Ohne offenen Kauf wiederholt "Wiederholen" den zuletzt erzeugten Beleg (vorher etwas kaufen,
sonst `noch kein Beleg`). Zu schnelle Anfragen beantwortet der Server mit `zu schnell geklickt`.

## Grenzen

- Nicht die echte Eldoria-Welt: nur Baseplate und Spawn, ohne Inventar und Spielsysteme.
- Kein echter PolicyService, kein MarketplaceService, kein `ProcessReceipt`; Policy und Store sind
  Attrappen, Produkt-IDs und Preise sind erfunden.
- Die Eigentuemer-Freigabe eines Produkts wird als erteilt simuliert.
- Vereinfachung: Der Pass laeuft ueber denselben simulierten Belegweg wie Developer Products. Das ist
  keine Vorgabe fuer die spaetere echte Anbindung.
- Die Policy- und Verfuegbarkeitspruefung gilt nur fuer neue Kaeufe. Die Wiederholung eines
  vorhandenen (bereits bezahlten) Belegs geht ohne sie direkt an den `ReceiptLedger`.
- Nichts wird gespeichert; beim Stoppen oder Verlassen ist alles weg.
- Die serverseitige Ratenbegrenzung, die Instanzen der Oberflaeche und der Client-Code haben keine
  automatischen Tests; nur Session und Darstellungsregeln (`DevShopPresentation`) sind getestet.
