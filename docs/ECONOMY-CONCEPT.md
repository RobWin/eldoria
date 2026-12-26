# Wirtschaftskonzept: Gold, Artefakte, Ausbau, Handel (Entwurf)

Stand 2026-12-25. **Entschieden (Owner, 2026-12-25): Sammel-Runs als vollwertige Extraction; gekauftes Gold auch im Handel und für Kampfausrüstung (zweite Fassung, geht über Variante B hinaus Richtung C); gekauftes Gold ist so teuer, dass ein paar Stunden Spielen mehr Gold bringen als der Kauf.** Alles andere ist Vorschlag. Nichts davon ist gebaut oder freigegeben. Alle Zahlen sind Beispiele.

## 1. Kurzfassung

- Seltene **Artefakte und Relikte** kommen nur aus Extraction Runs. Kein eigenes Holz-und-Stein-Farmen wie in Minecraft. Material und Zutaten zu sammeln kann der ganze Zweck eines Runs sein: Ein reiner Sammel-Run ist eine vollwertige Extraction.
- **Gold** ist die Währung im Spiel. Man verdient es, vor allem durch Verkauf von Artefakten an einen Händler. Man kann es (neu) auch für Robux kaufen.
- Zwei Goldkonten: **verdientes Gold** und **gekauftes Gold**. Gekauftes Gold bezahlt eigenen Ausbau, Händlerangebote (auch Kampfausrüstung) und darf im Handel und auf dem Markt genutzt werden. Der Owner nimmt etwas Pay-to-Win bewusst in Kauf.
- Starke Ausbauten brauchen immer zusätzlich **Relikte aus Runs**. Vorschlag: Relikte lassen sich nicht für gekauftes Gold einstellen. Robux beschleunigt, ersetzt aber nicht das Spielen; alles bleibt erspielbar.

## 2. Der Kreislauf

Run → Beute, Material, Artefakte → heil extrahieren → Truhe →
(a) an den Händler verkaufen (Gold), (b) für Ausbau/Herstellen verbrauchen, (c) später mit Spielern handeln → bessere Ausrüstung → gefährlichere Runs.

Wer im Run stirbt, verliert die ungesicherte Beute. Verlorene Ausrüstung sorgt dafür, dass immer wieder hergestellt wird.

| Beutetyp | Wofür | Handelbar |
|---|---|---|
| Baumaterial (Holz, Stein, Erz) | Ausbau, Waffen und Rüstung; Holz auch als Brennholz | ja, mit verdientem oder gekauftem Gold (Vorschlag: Richtlinienprüfung für beide Spieler) |
| Zutaten (Kräuter, rohes Fleisch, Monsterteile) | Kochen und Tränke im Hideout | ja, mit verdientem oder gekauftem Gold (Vorschlag: Richtlinienprüfung für beide Spieler) |
| Artefakt (selten) | an Händler oder Spieler verkaufen | ja, mit verdientem oder gekauftem Gold (Vorschlag: Richtlinienprüfung für beide Spieler) |
| Relikt (selten, je Reich/Boss) | Voraussetzung für Werkbank- und höhere Camp-Stufen | Vorschlag: nein, ans Konto gebunden (Kontobindung offen, §10; sonst nicht für gekauftes Gold einstellbar) |
| An der Werkbank Hergestelltes | Ausrüstung für dich | Vorschlag: ans Konto gebunden (nicht entschieden, §10) |

## 3. Ausbauten

| Ausbau | Bezahlt mit | Gekauftes Gold hilft? |
|---|---|---|
| Truhe (Stufen 1-5, mehr sicherer Platz) | Gold + Material | ja |
| Camp (Stufen 1-5, Möbel, Voraussetzung) | Gold + Material, höhere Stufen + Relikt | nur beim Gold-Anteil |
| Werkbank (Stufen 1-3, bessere Rezepte) | Material + Relikt + Gold | nur beim Gold-Anteil |
| Grundstück (Land) | Gold + Material, oder direkt Robux | ja |
| Kosmetik | Gold oder direkt Robux | ja |

Bezahlter Lagerplatz bekommt eine Obergrenze und ist immer auch erspielbar (Camp-Plan §13).

Heute im Code stehen günstige Testkosten (Stufe 2: 10 Holz + 5 Stein + 3 Gold, Stufe 3: 15 Stein + 5 Kraut + 6 Gold). Vorschlag neu: Stufe 1 Grundausrüstung; Stufe 2 bessere Waffen und Rüstung (10x Erz, 1 Relikt, 500 Gold); Stufe 3 starke Ausrüstung (30x Erz, 1 Boss-Relikt, 2000 Gold). Die einfachen Rezepte bleiben auch ohne Werkbank im Run möglich.

Regeln: feste, sichtbare Kosten und Ergebnisse. Keine Fehlschlag-Chance beim Ausbauen oder Herstellen, keine Lootboxen, keine gekauften Glücks-Boni.

## 3b. Sammeln, Kochen, Tränke

**Sammel-Runs zählen.** (Owner, 2026-12-25) Man muss nicht kämpfen und kein Artefakt finden, damit sich ein Run lohnt: reingehen, jagen, Holz hacken, Stein hauen, Kräuter sammeln, vielleicht Edelsteine wie Diamanten finden, und damit extrahieren. Das ist eine vollwertige Extraction.

Die Verlustregeln bleiben: Wer stirbt, verliert auch die gesammelten Zutaten. Einen geschützten Sammelbeutel gibt es nicht. Gesammeltes liegt im selben Inventar wie Artefakte. Am Körper Getragenes (Waffen, Schild, Helm, Rüstung, Amulett, Ring, Werkzeug) belegt dort keinen Platz; so ist es im Code bereits umgesetzt.

**Im Hideout verarbeiten.**

| Station | Aus | Wird zu | Nutzen |
|---|---|---|---|
| Feuerstelle | rohes Fleisch + Holz | Braten | stillt Hunger |
| Feuerstelle | Fleisch + Kräuter | Eintopf | stillt Hunger, kleiner Bonus für den nächsten Run |
| Räucherständer (später) | Fleisch + Holz | Räucherfleisch | stapelt sich besser, Proviant für lange Runs |
| Alchemietisch | Kräuter | Heilsalbe | heilt (gibt es schon) |
| Alchemietisch | Kräuter + Monsterteil | Mana-Trank, Ausdauertrank, Gegengift | neu |
| Werkbank | Tierhaut | Leder | Rüstung und Taschen |

Verbände, Heilsalben, Brot und Wasser gibt es im Code; Fleisch und Mana-Tränke noch nicht. Ob Hunger und Durst in jedem Modus gelten, hast du noch offengelassen.

**Markt.** Fleisch und Tränke kann man beim Händler und später bei Spielern kaufen, mit verdientem oder gekauftem Gold (es gilt die Regel aus §4). Wer lieber sammelt und kocht, verdient so Gold an denen, die lieber kämpfen. Händlerpreise liegen über den Spielerpreisen, damit sich Selbermachen lohnt.

## 4. Robux und Gold

- Robux → gekauftes Gold über Developer Products (feste Pakete). **Nie zurück**: Gold wird nicht zu Robux oder Geld.
- Händler verkaufen auch Dinge. Für gekauftes Gold gibt es (Owner, 2026-12-25) auch Kampfausrüstung; Essen, Tränke, Baumaterial und Kosmetik folgen derselben Regel. Gekauftes Gold darf auch im Spielerhandel und auf dem Markt genutzt werden, auch für Kampfausrüstung von anderen Spielern.
- Unverändert: keine Robux-Preise für Spielerangebote, kein Handel gegen echtes Geld, keine bezahlten Zufallsgegenstände, nichts nur gegen Robux erhältlich.
- Spieler können ihre Artefakte nicht gegen Robux verkaufen. "An Roblox verkaufen" heißt bei uns: im Spiel an den Händler für Gold. (Roblox hat Robux-Übertragungen für Plus-Abonnenten; ob sie für Gegenstände erlaubt sind, ist ungeklärt. Nicht verwenden.)
- Vorschlag (Entwurf, nicht vom Owner gesagt): Zwei Konten bleiben getrennt. Verkaufserlöse behalten ihre Herkunft (gekauft bleibt gekauft), und mit gekauftem Gold gekaufte Gegenstände gelten als bezahlte Gegenstände. Jeder Handel mit bezahltem Gold oder bezahlten Gegenständen verlangt per PolicyService `IsPaidItemTradingAllowed` für **beide** Spieler, im Zweifel gesperrt. Dass Spieler ohne diese Erlaubnis weiter verdientes Gold und verdiente Gegenstände handeln dürfen, ist **nicht bestätigt**: Roblox' Text nennt Gegenstände, die mit "in-experience currency" gekauft wurden, und trennt nicht zwischen verdient und gekauft. Bis zur Klärung gesperrt. Ob Roblox das Design insgesamt akzeptiert, ist ebenfalls nicht bestätigt.
- Benannte Risiken: Handel mit Gold oder Gegenständen gegen echtes Geld bei Dritten, Kontodiebstahl. Gegenmittel (Vorschlag): Marktgebühr, Preisgrenzen.
- Verbrauchsreihenfolge beim eigenen Ausbau: erst gekauftes, dann verdientes Gold (beides wird angezeigt).
- Bekannte Restlücke: Wer etwas mit gekauftem Gold bezahlt, hat mehr verdientes Gold übrig, und damit ließen sich Relikte kaufen, falls sie handelbar sind. Ein Verbot, Relikte für gekauftes Gold einzustellen, verhindert das nicht; nur eine Kontobindung der Relikte würde es (offen).
- Rückerstattungen von Robux-Käufen müssen vor dem Start geklärt sein (nicht geprüft).

## 5. Ehrliche Bewertung: Pay-to-Win

Wer Gold kauft, kommt schneller an höhere Werkbank-Stufen und kann Kampfausrüstung von Händlern und anderen Spielern kaufen. Das ist kein exklusiver Vorteil (alles bleibt erspielbar), aber ein Tempo- und Ausrüstungs-Vorteil, also teilweise echtes Pay-to-Win. In einem Spiel mit PvP spüren das andere. Der Owner nimmt das bewusst in Kauf ("Ein bisschen Pay to Win ist okay").

**Preisprinzip (Owner):** Gekauftes Gold wird so teuer gemacht, dass man über ein paar Stunden Spielen mehr Gold bekommt, als wenn man es kauft. (Auslegung: Das begrenzt den Effekt zusätzlich zu den Erlaubnissen, es ersetzt sie nicht.) Genaue Kurse, Stunden und Paketgrößen sind offen (Tuning). Vorschlag (nur Konzept): ein Wochenlimit für Käufe, denn ein hoher Preis allein hält niemanden vom Kauf vieler Pakete ab. Weitere Gegenmittel: Relikte bleiben Pflicht, Marktgebühr, Preisgrenzen.

| Variante | Robux wirkt auf | Bewertung |
|---|---|---|
| A (bisherige Regel) | nur Platz, Land, Kosmetik | am fairsten, weniger Einnahmen |
| B (Empfehlung, zuerst gewählt) | zusätzlich Gold für eigenen Ausbau und gebundenes Material, Relikte bleiben Pflicht | leichter Tempo-Vorteil |
| **Aktuell (Owner, 2026-12-25)** | B, dazu gekauftes Gold im Handel und für Kampfausrüstung; Zufallsgegenstände, Robux-Preise für Spielerangebote und Echtgeldhandel bleiben verboten | geht über B Richtung C; teilweise Pay-to-Win, bewusst akzeptiert |
| C | alles, auch Robux-Preise und Zufallsgegenstände | klar Pay-to-Win, nicht gewählt |

Diese Regeln ändern bestehende Regeln. Sie sind in diesem PR angepasst: PRD, Spieldesign, Vision, Hideout-Design, ADR 0018 (Ergänzung 2026-12-25, zweite Fassung; die erste Fassung vom selben Tag, die Handel und Kampfausrüstung ausschloss, ist ersetzt), DR-016, die Wiki-Seiten und Camp-Plan §11 Punkt 6. Noch abzugleichen: Issue 80 und Issue 133.

## 6. Umsetzung mit Roblox-APIs

| Aufgabe | API | Stand im Projekt |
|---|---|---|
| Goldpakete verkaufen | MarketplaceService, Developer Products | ProductCatalog: nur Logik, nicht angeschlossen |
| Kauf gutschreiben, nie doppelt | BindReceiptHandler (neuer) oder ProcessReceipt; Schlüssel PurchaseId; erst dauerhaft speichern, dann bestätigen | ReceiptLedger: nur Logik |
| Regionale Preise | Preisoptimierung; Preis im Client aus Roblox anzeigen | offen |
| Länder-/Altersregeln | PolicyService:GetPolicyInfoForPlayerAsync, serverseitig, im Zweifel sperren | PolicyGate: nur Logik |
| Goldkonten, Inventar dauerhaft | ein Profil (ProfileStore), Schlüssel mit UserId | Speichern ist komplett AUS (Issue 12) |
| Händler | eigener Server-Code, feste Preise, Tageslimit | fehlt |
| Direkter Handel im Hub | Server hält beide Seiten fest, beide bestätigen, eine gemeinsame Buchung | Buchung zwischen zwei Spielern fehlt noch (TransactionCore deckt sie nicht ab); SurvivorCore-Trade ungenutzt |
| Markt über Server hinweg | MemoryStore (sortierte Liste) nur als Angebotsliste, Besitz und Geld im DataStore; Gebühr als Goldsenke | fehlt |
| Auswertung | AnalyticsService:LogEconomyEvent | Issue 19 |

Vor dem Bau jede API in der aktuellen Doku prüfen (u. a. ob BindReceiptHandler der empfohlene Weg ist und wie man den Kaufdialog aufruft).

Einnahmen: Robux aus Käufen kann der Entwickler über DevEx auszahlen lassen (0,0038 USD je verdientem Robux, mindestens 30.000 Robux und weitere Bedingungen).

## 6b. Womit das Spiel Geld verdient

Ziel: Einnahmen, mit begrenztem Pay-to-Win. Vorschlag, Preise offen.

| Einnahme | Was | Wirkung auf den Kampf |
|---|---|---|
| Goldpakete (Developer Products) | Ausbau schneller, Kampfausrüstung, Handel | Tempo und Ausrüstung (Pay-to-Win, vom Owner akzeptiert) |
| Lagerplatz und Grundstück | mehr Platz, erspielbar bleibt es auch | keine |
| Kosmetik | Waffen- und Rüstungs-Aussehen, Möbel, Emotes | keine, muss im Kampf lesbar bleiben |
| Saison-Pass | feste, sichtbare Belohnungen, vor allem Kosmetik | keine Kampfausrüstung |
| Komfort-Pass (Game Pass) | z. B. mehr Ausrüstungs-Vorlagen, Deko-Budget | keine |
| Private Server | mit Freunden spielen; Beute und Handel dort prüfen (leichtes Farmen ohne Gegner) | indirekt |
| Creator Rewards | Roblox vergütet Spielzeit und neue Spieler; kein Verkauf | keine |

Nicht: Zufallskisten, Glücks-Boni, Versicherung gegen Beuteverlust, Robux-Preise für Spielerangebote. Kampfausrüstung bleibt erspielbar; mit Robux bekommt man sie nur auf dem Umweg über gekauftes Gold, nie direkt.

Preisprinzip (Owner): Gekauftes Gold ist so teuer, dass ein paar Stunden Spielen mehr Gold bringen als der Kauf; genaue Kurse offen (Tuning). Vorschlag: Wochenlimit für Käufe.

Grenzen (Vorschlag): Relikte bleiben die Hürde, und je Stufe ist der Gold-Anteil höchstens so groß, dass ein Spieler ihn in wenigen Runs selbst verdient (Zielwert im Test festlegen).

## 7. Balance

- Goldquellen: Händlerverkauf (Tageslimit), Aufträge.
- Goldsenken: Ausbau, Reparatur (Rechnung vorhanden, nicht angeschlossen), Marktgebühr (5 %, wie im Hideout-Design), Kosmetik.
- Ohne Senken verliert Gold seinen Wert; Quellen und Senken vor dem Markt messen.

## 8. Stufenplan

1. Artefakte/Relikte in Runs, verdientes Gold, Händler, Werkbank-Rezepte. Ohne Robux, gilt nur für die Sitzung.
2. Dauerhaftes Speichern (Issue 12). Voraussetzung für alles Folgende.
3. Goldkauf, zuerst nur Test-Käufe; echt erst nach deiner Freigabe und Tests.
4. Direkter Handel im Hub.
5. Markt über Server hinweg.

## 9. Arbeitsteilung (Vorschlag; mit Session Issue 6 ausgetauscht)

| Wer | Was |
|---|---|
| Session Issue 6 | Robux-Seite, Shop, Policy, Belege; zurzeit Hideout-Stufen und Lager |
| Session Issue 2 (ich) | Werkbank und Rezepte (nach deren PR); Vorschlag zusätzlich: Artefakte, Händler, Quellen/Senken |
| Session Issue 1 / Issue 12 | Goldkonto, Transaktionen, Speichern |
| offen | Handel und Markt (nach Issue 12 vergeben) |

## 10. Zu entscheiden

1. Variante: B gewählt und am 2026-12-25 erweitert (gekauftes Gold im Handel und für Kampfausrüstung, Richtung C). Die Regeltexte sind angepasst, siehe [ADR 0018, Ergänzung 2026-12-25](adr/0018-monetization-policy.md).
2. Handel mit gekauftem Gold: **entschieden** (Owner). Offen: Kontobindung (Sind Relikte und Hergestelltes ans Konto gebunden?), Preise und Kurse, Wochenlimit (Vorschlag), Richtlinienprüfung für beide Spieler (Vorschlag, bei Roblox nicht bestätigt).
3. Arbeitsteilung wie oben?
4. Sammel-Runs: **entschieden** am 2026-12-25 (vollwertige Extraction; Zutaten gehen beim Tod verloren, kein Sammelbeutel).
5. Brauchen Ausbauten weiter Holz, Stein und Erz? (Empfehlung: ja; Kräuter und Fleisch nur für Kochen und Tränke.)
