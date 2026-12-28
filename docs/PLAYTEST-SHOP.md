# Test-Shop in Studio ausprobieren

Ein nur in Studio laufender Test-Shop fuer die noch nicht angeschlossenen Module `PolicyGate`,
`ProductCatalog` und `ReceiptLedger` (ADR 0018). Er laeuft in den echten Places (Hub und Vier Reiche)
und im eigenstaendigen Testplace. Seine Quellen liegen in `src/server` und `src/client`
(`EldoriaDevShop.server`, `DevShopSession`, `DevShopPolicy`, `DevShopCape`, `EldoriaDevShop.client`,
`DevShopView`, `DevShopPresentation`), es gibt keine zweite Kopie. Server und Client handeln nur, wenn
`RunService:IsStudio()` wahr ist; sonst legt der Server keine Remote an und der Client baut nichts.
Es ist **kein** Verkauf: kein `MarketplaceService`, kein `ProcessReceipt`, kein DataStore, kein Robux,
nichts wird gespeichert. Die Oberflaeche sagt das: `TEST SHOP - simulated approval, no Robux is spent,
nothing is saved`.

Der fruehere Testplace wurde in Studio angeklickt: Liste, Kaufdialog, Erfolg, Besitz, offene
Bestaetigung, eingeschraenktes Konto und erneute Zustellung. In einem lokalen Testplace geprueft
(2026-12-26): Knopf-Lage, Taste P, Testkauf des Umhangs und Umhang am Avatar. **Nicht** geprueft sind die
echten Places Hub und Vier Reiche, Umhang nach Respawn oder Rassenwechsel, "lookup fails", "unbekannt,
verloren", die Kategorie-Reiter, kleine Bildschirme, Gamepad und Touch.

## Starten

Im echten Place (Hub oder Vier Reiche, Rojo-Stand mit diesen Dateien) in Studio **Play** druecken.
Oder im eigenstaendigen Testplace:

1. `rojo build shop-playtest.project.json --output builds/shop-playtest.rbxl`
2. Die Datei `builds/shop-playtest.rbxl` in Roblox Studio oeffnen (nicht veroeffentlichen).
3. **Play** druecken.

Dann Taste **P** oder den Knopf **Shop [P]**. Er liegt unten rechts in einer Spalte ueber dem Knopf
der Reich-Rueckkehr (`[H]`, `EldoriaRealmExit`): ganz unten dieser Knopf, darueber **Shop [P]**, darueber
**Tester-Werkzeuge**. Mit Touch stehen beide kleiner (**Shop**, **Tester**) oben rechts unter dem Menue-Knopf (`UiLayout.touchHud`), die Schublade oeffnet links daneben. Die Reihe unten links (Inventory, Crafting) und die Hotbar bleiben frei. Fenster und
Tester-Schublade tragen den Tag `EldoriaCursorPanel`: solange eines offen ist, gibt `EldoriaMovement`
die Maus frei.

Kein Rojo-Live-Sync: [DEVELOPMENT.md](DEVELOPMENT.md) verbietet ihn, solange kein echter
Entwicklungs-Place gewaehlt und per `servePlaceIds` freigegeben ist. Nach Code-Aenderungen die Datei
neu bauen und erneut oeffnen. Server und Client bleiben ausserdem untaetig, wenn sie nicht in Studio
laufen. Die fruehere Bedingung `PlaceId == 0` gibt es nicht mehr.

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

Jedes Play beginnt mit Policy `echte Abfrage, nicht verschaerft`, Store `bestaetigt` und leeren Zaehlern. Fuer jedes Szenario
am besten Play stoppen und neu starten. "Kaufen" heisst: Karte waehlen, **Buy**, in der Abfrage **Buy**.
"Wiederholen" heisst: **Offenen/letzten Kauf erneut zustellen** in den Tester-Werkzeugen.

| Klicks | Erwartet |
|---|---|
| Shop oeffnen | Drei Karten mit TEST-Preis (10, 5, 50). Keine Zufallskiste; sie steht in den Tester-Werkzeugen mit Ablehnungsgrund. |
| Trank: Kaufen | Banner `... is yours now.`; Store `committed`, Ledger `PurchaseGranted`, Gutschriften 1, `You have 3 uses.` |
| danach: Wiederholen | Store `duplicate`, Ledger `PurchaseGranted`, Gutschriften weiter 1. |
| Policy einmal klicken (`eingeschraenkt`; verschaerft die echte Abfrage) | Karten ohne Besitz zeigen `Unavailable` mit Erklaerung, Kaufknopf gesperrt. Wiederholen stellt vorhandene Belege trotzdem zu (bereits bezahlt). |
| Policy noch einmal (`Abfrage schlaegt fehl`) | Gleiches Verhalten: im Zweifel wird nichts verkauft. |
| Umhang: Kaufen | Am Avatar erscheint ein roter Umhang (Teile `TestCape...` im Ordner `DevShopCape`, mit Weld am Oberkoerper, keine Accessory). Er bleibt nach Respawn und nach einem Rassenwechsel (Neuaufbau bei `EldoriaAppearanceRev`). |
| Umhang im Besitz: erneut kaufen | Karte `Owned`; der Server lehnt auch eine direkte Anfrage mit `already owned` ab, kein neuer Beleg, keine zweite Gutschrift. |
| Store `unbekannt, Schreiben angekommen`, Umhang: Kaufen | Karte `Confirming`, noch **kein** Umhang am Avatar; erst nach dem Wiederholen (Store `bestaetigt`) erscheint er. |
| Offener Kauf (Store `unbekannt ...`), Store `bestaetigt`, Policy `eingeschraenkt`, Wiederholen | Genau eine Gutschrift, Banner `... is yours now.`; neue Kaeufe bleiben gesperrt. |
| Store einmal (`unbekannt, Schreiben angekommen`), Umhang: Kaufen | Banner `still being confirmed`, Karte `Confirming`, Kauf gesperrt; Gutschriften 1. |
| danach: Wiederholen | Store `duplicate`, Banner `... is yours now.`, Karte `Owned`, Gutschriften weiter 1. |
| Store zweimal (`unbekannt, Schreiben verloren`), Zugang: Kaufen | Karte `Confirming`; Gutschriften 0. |
| danach: Store einmal (zurueck auf `bestaetigt`), Wiederholen | Store `committed`, Karte `Owned`, Gutschriften 1. |
| Zwei offene Kaeufe: Store `unbekannt ...`, Umhang und Trank kaufen, Store `bestaetigt`, zweimal Wiederholen | Beide Karten `Confirming`; jede Wiederholung stellt den jeweils aeltesten offenen Kauf zu. |

Die **Policy** ist die echte Abfrage `PolicyService:GetPolicyInfoForPlayerAsync` (in `pcall`, je Spieler
einmal erfolgreich zwischengespeichert; ein Fehlschlag wird nicht gespeichert und bei der naechsten Anfrage
erneut versucht; pro Spieler nur eine Abfrage gleichzeitig; nach dem Warten wird geprueft, ob der Spieler noch
da ist). Das Ergebnis geht durch `PolicyGate` und ist im Zweifel geschlossen. Die Tester-Policy darf es nur
**verschaerfen** (`eingeschraenkt`, `Abfrage schlaegt fehl`), nie lockern oder ersetzen: `erlaubt` heisst
"echtes Ergebnis unveraendert", auch ein fehlgeschlagener echter Abruf bleibt gesperrt. Der Server wartet nur
auf die Abfrage; Pruefung auf offenen Kauf, Policy-Entscheidung und Beleg laufen danach ohne Yield.

Solange ein Kauf offen ist, lehnt der Server einen weiteren Kauf desselben Angebots mit `pending`
ab. Ohne offenen Kauf wiederholt "Wiederholen" den zuletzt erzeugten Beleg (vorher etwas kaufen,
sonst `noch kein Beleg`). Zu schnelle Anfragen beantwortet der Server mit `zu schnell geklickt`.

## Grenzen

- Der Testplace ist nicht die Eldoria-Welt (nur Baseplate und Spawn). In Hub und Vier Reiche beruehrt der
  Shop das echte Inventar nicht: Gutschriften, Verbrauchsgueter und Zugang sind nur Zaehler im Speicher.
  Nur der Umhang aendert etwas Sichtbares am Avatar.
- Echt ist nur die Policy-Abfrage. Kein MarketplaceService, kein `ProcessReceipt`, kein DataStore; der
  Store ist eine Attrappe, Produkt-IDs und Preise sind erfunden.
- Die Eigentuemer-Freigabe eines Produkts wird als erteilt simuliert.
- Vereinfachung: Der Pass laeuft ueber denselben simulierten Belegweg wie Developer Products. Das ist
  keine Vorgabe fuer die spaetere echte Anbindung.
- Die Policy- und Verfuegbarkeitspruefung gilt nur fuer neue Kaeufe. Die Wiederholung eines
  vorhandenen (bereits bezahlten) Belegs geht ohne sie direkt an den `ReceiptLedger`.
- Nichts wird gespeichert; beim Stoppen oder Verlassen ist alles weg.
- Getestet (Lune) sind Session, Darstellungsregeln, Policy-Cache (`DevShopPolicy`), Umhang-Sichtbarkeit,
  Nachkauf-Sperre, die Regel "Tester-Policy nur verschaerfen" und dass die Umhang-Teilnamen nicht in
  `REMOVABLE_PARTS` der Rassenlogik stehen. Nicht getestet: Ratenbegrenzung, Instanzen der Oberflaeche,
  Aufbau des Umhangs am Avatar und der Remote-Weg; das braucht Studio.
