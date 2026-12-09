# Tasks

## 1. Umgebung (setzt `setup-oracle-database` voraus)

- [x] 1.1 Oracle-Instanz bereitstellen (D11: `gvenzl/oracle-free:23-slim-faststart` über Colima, sonst Schulserver) und
      `ddl.sql`, `seed.sql`, `test_constraints.sql` ausführen (Tasks 1.1 und 5.2 von `setup-oracle-database`);
      verifiziert, wenn `test_constraints.sql` nur `PASS` ausgibt
- [x] 1.2 `oracledb` in `requirements.txt` aufnehmen, `.env` in `.gitignore`, Verbindung über `SYNLET_DB_*` (D10);
      verifiziert, wenn ein Python-Einzeiler mit `oracledb.connect(...)` `SELECT COUNT(*) FROM species` = 3 liefert

## 2. Lade-Skript `datenmodell/load.py`

- [x] 2.1 Grundgerüst: Dateien prüfen (Abbruch mit Hinweis auf `./install.sh`), Verbindung, Ablauf parsen → schreiben
      in einer Transaktion mit `DELETE` vorher und `ROLLBACK` bei Fehler (D2), Zähler für geladene/übersprungene
      Zeilen pro Datei; verifiziert, wenn ein Lauf mit umbenannter Rohdatei ohne Schreibzugriff abbricht
- [x] 2.2 Gene und Aliase Mensch: Symbole und Synonyme aus Mensch-MITAB und SL-Datei, Essentialität (D3); verifiziert
      durch Zählung: rund 1.511 `Y` / 17.017 `N`, Alias `H13` gehört zu HM13
- [x] 2.3 Gene und Aliase *E. coli* (UniProt-Schlüssel, Stämme zusammengeführt, D4) und Ratte (D3); verifiziert, wenn
      es genau ein Gen mit Alias `P0A884` (thyA) gibt und keine doppelten Entrez-/UniProt-IDs pro Spezies
- [x] 2.4 Veröffentlichungen (D6) und Interaktionen Mensch MI:2370 + MI:2369 mit Zelllinie und Throughput (D5);
      verifiziert, wenn 2.216 (± 1 %) ungerichtete MI:2370-Paare vorhanden sind und BRCA1–PARP1, BRCA2–PARP1,
      SMARCA4–SMARCA2 gefunden werden
- [x] 2.5 Interaktionen *E. coli* MI:2373, alle Scores (D5); verifiziert, wenn rund 94.500 Paare insgesamt und rund
      25.200 mit Score ≤ −20 vorhanden sind
- [x] 2.6 Orthologe aus beiden OMA-Dateien (D7); verifiziert, wenn rund 1.680 der menschlichen SL-Gene ein
      Ratten- und rund 65 ein *E. coli*-Ortholog haben und rund 460 *E. coli*-Gene ein menschliches Ortholog
- [x] 2.7 Zweiten Lauf ausführen; verifiziert, wenn alle Zeilenzahlen gleich bleiben und SPECIES/INTERACTION_TYPE
      unverändert sind

## 3. Views `datenmodell/views.sql`

- [x] 3.1 `v_gene_lookup` und `v_orthology` mit `n_orthologs` (D8); verifiziert, wenn `H13` → HM13, `7298` → TYMS und
      TYMS ↔ thyA in beiden Richtungen geliefert werden
- [x] 3.2 `v_sl_pair` (D8); verifiziert, wenn kein *E. coli*-Paar mit `min_score > -20` enthalten ist und die Zahl der
      menschlichen Paare zu 2.4 passt
- [x] 3.3 `v_sl_support` (D8); verifiziert, wenn rund 1.430 menschliche Paare von *E. coli* gestützt werden und kein
      Paar zwei gleiche Gene hat
- [x] 3.4 `v_sl_target` mit Zusatzspalten zum Sortieren (D8, D9); verifiziert, wenn BRCA1 → PARP1 mit
      `support_species = 'Mensch'` und `probability = 1/3` geliefert wird
- [x] 3.5 `datenmodell/sl_api.sql`: Typen und `get_sl_partners` (D12); verifiziert, wenn
      `SELECT * FROM TABLE(get_sl_partners('BRCA1'))` PARP1 liefert, `'h13'` auf HM13 auflöst und `'GIBTESNICHT'`
      mit ORA-20001 und dem Namen abbricht
- [x] 3.6 `datenmodell/test_load.sql` mit `PASS`/`FAIL`-Blöcken für die Prüfungen aus 2.x, 3.x und der Funktion (D10);
      verifiziert, wenn die Ausgabe nur `PASS` enthält

## 4. Insight-Abfragen `datenmodell/queries.sql`

- [x] 4.1 Abfragen 1–2: Überblick pro Spezies und Mapping-Bilanz; verifiziert, wenn die Zahlen zu 2.x passen
- [x] 4.2 Abfragen 3–5: *E. coli* → Mensch (neue Hypothesen), Konserviert + *E. coli*-Status je menschlichem
      SL-Paar, Ratte testbar; verifiziert, wenn jedes menschliche SL-Paar genau einen der vier Status hat
- [x] 4.3 Abfragen 6–8: Gen → SL-Partner über `get_sl_partners` (BRCA1, KRAS, H13), Plausibilität, Belegkette; verifiziert, wenn Abfrage 7
      alle drei bekannten Paare liefert und Abfrage 8 für BRCA1–PARP1 bis zur PubMed-ID führt
- [x] 4.4 Zu jeder Abfrage das Ergebnis vom ersten Lauf als Kommentar notieren (Zeilenzahl, Auffälligkeiten);
      verifiziert, wenn jede Abfrage einen solchen Kommentar hat

## 5. Dokumentation und Abschluss

- [x] 5.1 `README.md` (Reihenfolge `ddl.sql → seed.sql → load.py → views.sql → sl_api.sql → test_load.sql`, Umgebungsvariablen),
      `datenmodell/ERD.md` (Abschnitt „Einrichten“, Views verlinken) und `TODO.md` (Lade-Skripte, Views, Abfrage-Test
      abhaken; Schritte 4/5 aus `ARBEITSABLAUF.md` als durch Views ersetzt markieren); verifiziert, wenn die Befehle
      aus dem README auf einer frischen Instanz ohne weitere Schritte durchlaufen
- [x] 5.2 `DOKUMENTATION.md` nach D13 mit den Ergebnissen aus 4.4 und vorbefüllter Verantwortlichkeiten-Tabelle;
      verifiziert, wenn alle 8 Abschnitte vorhanden sind, jeder Link auf eine existierende Datei zeigt und die
      Verantwortlichkeiten als „vom Team zu bestätigen“ markiert sind
- [x] 5.3 `package.sh` nach D14; verifiziert, wenn `unzip -l synlet-dbi4-abgabe.zip` `DOKUMENTATION.md`,
      `install.sh` und alle Dateien aus `datenmodell/` enthält, aber keine Rohdaten, `.venv` oder `openspec/`, und das
      Skript bei nicht committeten Änderungen abbricht
- [x] 5.4 Gesamtlauf auf frischer Instanz: `ddl.sql`, `seed.sql`, `load.py`, `views.sql`, `sl_api.sql`,
      `test_load.sql`, `queries.sql`; verifiziert, wenn nur `PASS` ausgegeben wird und alle Abfragen fehlerfrei
      laufen
