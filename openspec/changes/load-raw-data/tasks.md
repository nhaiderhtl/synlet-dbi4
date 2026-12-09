# Tasks

## 1. Oracle in Docker (D10, D11)

- [x] 1.1 `docker-compose.yml` mit `gvenzl/oracle-free`, Port 1521, benanntem Volume, Healthcheck und read-only
      eingebundenem `datenmodell/`; `.env.example` mit Platzhaltern, `.env` in `.gitignore`; verifiziert, wenn
      `docker compose up -d` den Container „healthy“ meldet und `git status` die `.env` nicht zeigt
- [x] 1.2 Im Anwendungsschema `SELECT banner FROM v$version` per `docker compose exec … sqlplus` ausführen; verifiziert,
      wenn Version ≥ 12c (schließt Task 1.1 in `setup-oracle-database`)
- [x] 1.3 `ddl.sql` → `seed.sql` → `test_constraints.sql` im Container ausführen; verifiziert, wenn nur `PASS`
      ausgegeben wird (schließt Task 5.2 in `setup-oracle-database`)
- [x] 1.4 Container stoppen und starten; verifiziert, wenn die Seed-Zeilen danach noch vorhanden sind
- [x] 1.5 `README.md`: Abschnitt „Datenbank starten“ (`.env` anlegen, `docker compose up -d`, Skripte per `sqlplus` im
      Container); verifiziert, wenn die Befehle aus dem README auf einem frischen Checkout so durchlaufen

## 2. SL-Datei fest auf 5.0.263 (D12)

- [x] 2.1 Prüfen, unter welcher Archiv-URL `BIOGRID-SYSTEM-5.0.263.tab3.zip` liegt (`curl -sI`); verifiziert, wenn die
      URL ein ZIP liefert (kein HTML)
- [x] 2.2 `install.sh`: `SYSTEM_VERSION=5.0.263`, Archiv-URL, Ordner `BIOGRID-SYSTEM-5.0.263.tab3`; Kopfkommentar
      anpassen; verifiziert, wenn `./install.sh --force` genau
      `BIOGRID-SYSTEM-Synthetic_Lethality-5.0.263.tab3.txt.csv` ablegt
- [x] 2.3 `README.md`/`ARBEITSABLAUF.md`: Pfad der SL-Datei auf den neuen Ordner ändern; verifiziert, wenn
      `grep -r "SYSTEM-LATEST"` außer in Changes nichts mehr findet

## 3. Lade-Skript: Gerüst und Vorbedingungen (D1, D9, D11)

- [x] 3.1 `oracledb` in `requirements.txt`; `load_data.py` mit Verbindungsaufbau aus `.env`/Umgebung; verifiziert, wenn
      `python3 load_data.py --check` sich verbindet und die Spezies aus dem Seed ausgibt
- [x] 3.2 Vorbedingungen: Datentabellen leer, Seed vorhanden, alle Dateien da, SL-Datei = 5.0.263, sonst Abbruch mit
      Hinweis; verifiziert durch die Spec-Szenarien „Schon geladen“, „Seed fehlt“ und „Falsche Version auf der Platte“
- [x] 3.3 Seed lesen: Taxon → `species_id` (mit Stamm-Aliasen 316407/511145/595496 → 83333), MI-Code → `type_id`;
      verifiziert durch einen Unit-Test (`unittest`, ohne Datenbank) für die Taxon-Abbildung

## 4. Lade-Skript: Parser (D4–D7)

- [x] 4.1 Parser für MITAB-Felder: Entrez-ID, offizielles Symbol, systematischer Name, UniProt-Accession, Synonyme,
      Taxon, MI-Code, Score, PubMed-ID, Autor/Jahr; verifiziert durch Unit-Tests mit echten Beispielzeilen (u.a.
      `score:-20.0000002`, `"Babu M (2011)"`, Zeile ohne UniProt)
- [x] 4.2 Parser für die SL-Datei: Symbol, Synonyme, Durchsatz (`HTP`/`LTP`/beides → `NULL`), Zelllinie aus
      `Qualifications` (`Cell Line:  HELA` → `HELA`), Score `-` → `NULL`; verifiziert durch Unit-Tests
- [x] 4.3 Parser für OMA, Essentialität und ID-Mapping (inkl. `;`-getrennter GeneIDs); verifiziert durch Unit-Tests

## 5. Lade-Skript: Gene und Aliase (D2, D4, D5)

- [x] 5.1 Gen-Verzeichnis aus allen Quellen in einem Durchlauf je Datei (MITAB alle Arten, SL-Datei, OMA, ID-Mapping,
      Essentialität), Schlüssel (Spezies, Entrez bzw. Accession), *E. coli*-OMA-Auflösung nach D4; verifiziert durch
      die Spec-Szenarien „Gen in mehreren Quellen“ und „E. coli über Stammgrenzen“ (Abfrage nach dem Laden)
- [x] 5.2 Symbol-Vorrang und Fallback nach D5, Essentialität setzen; verifiziert durch „Symbol aus BioGRID“ (TYMS),
      „Ratten-Gen ohne BioGRID-Eintrag“ (29261) und „Gen nicht in der Datei“
- [x] 5.3 Aliase ENTREZ, UNIPROT, OMA, SYNONYM, dedupliziert, zu lange Werte gezählt; verifiziert durch „Synonym“
      (HM13 → H13) und „Mehrere Entrez-IDs“

## 6. Lade-Skript: Interaktionen, Veröffentlichungen, Orthologe (D3, D6, D7)

- [x] 6.1 Interaktionen aus MITAB filtern (Art im Seed, gleiche geladene Spezies, beide Gene auflösbar), mit SL-Datei
      zusammenführen, Paare sortieren, Selbst-Interaktionen verwerfen; verifiziert durch die Szenarien von
      „Menschliche SL-Daten zusammenführen“ und „Paare passend zu den Constraints“
- [x] 6.2 Veröffentlichungen je PubMed-ID; verifiziert durch „Geteilte Veröffentlichung“ (Babu M 2011)
- [x] 6.3 Orthologe aus beiden OMA-Dateien, nach `species_id` geordnet, dedupliziert; verifiziert durch „Doppeltes
      Paar“, „E. coli über die ID-Brücke“ (THRC_ECOLI) und „Ohne Entrez“

## 7. Lade-Skript: Schreiben und Bericht (D3, D8)

- [x] 7.1 IDs in Python vergeben, INSERT in Blöcken zu 10.000 in einer Transaktion, bei Fehler `ROLLBACK`; verifiziert
      durch „Fehler mitten im Lauf“ (z.B. künstlich eine doppelte Interaktion einschleusen)
- [x] 7.2 Nach dem `COMMIT` Identity-Spalten mit `START WITH LIMIT VALUE` weitersetzen; verifiziert, wenn ein manuelles
      `INSERT INTO gene (species_id, symbol) …` ohne ID gelingt
- [x] 7.3 Bericht: Zeilen je Tabelle, verworfene Zeilen je Quelle und Grund; verifiziert durch „Ausgabe nach dem Lauf“
- [x] 7.4 `README.md` („Daten laden“: `python3 load_data.py`, erwartete Laufzeit, Bericht lesen) und Kopfkommentar im
      Skript; verifiziert, wenn ein Lauf exakt nach README gelingt

## 8. Gesamtlauf und Plausibilität

- [x] 8.1 Frischer Gesamtlauf `ddl.sql` → `seed.sql` → `load_data.py`; verifiziert, wenn die Zahlen im Bericht zu den
      Größenordnungen in `design.md` passen (~2.600 menschliche SL/SGD, ~9.600 menschl. MI:2373, ~95.000 *E. coli*
      MI:2373, ~21.000 Orthologe Mensch–Ratte, ~1.000 Mensch–*E. coli*)
- [x] 8.2 Stichproben per SQL: BRCA1–PARP1, BRCA2–PARP1, SMARCA4–SMARCA2 als menschliche MI:2370-Interaktion
      vorhanden; TYMS hat Ortholog `thyA` (*E. coli*) und ein Ratten-Ortholog; verifiziert, wenn alle Abfragen Treffer
      liefern
- [x] 8.3 `datenmodell/ERD.md`: Ablauf um den Import ergänzen, bei „Offene Punkte“ die 2 menschlichen MI:2373-Paare
      (Han K 2017) vermerken; `TODO.md`: „Lade-Skripte“ abhaken; verifiziert, wenn die Links auf die Dateien zeigen

## 9. Alle Orthologie-Daten behalten (D13, D14)

- [x] 9.1 Schema: `ORTHOLOGY.ortholog_type` mit Check in `ddl.sql`, Kommentar, `ERD.md`/`ERD.puml`, Test „ungültiger
      Typ“ in `test_constraints.sql`; verifiziert, wenn `ddl.sql` → `seed.sql` → `test_constraints.sql` nur `PASS`
      ausgibt
- [x] 9.2 `install.sh`: RefSeq-Spalte in der UniProt-Tabelle; verifiziert, wenn die neu geladene Datei eine Spalte
      `RefSeq` hat und `NP_414889` zu `P51025` führt
- [x] 9.3 Lade-Skript: Index UniProt/RefSeq → Gen aus MITAB und SL-Datei, Auflösung nach D13, Gene mit OMA-ID als
      Schlüssel, Ortholog-Typ nach D14; verifiziert durch Unit-Tests (Typ umdrehen, eindeutigster Typ, RefSeq ohne
      Version) und die Spec-Szenarien „Zuordnung über RefSeq“, „Keine Zuordnung möglich“, „Ortholog-Typ“, „Alle Paare
      erhalten“
- [x] 9.4 Gesamtlauf; `README.md`/`ERD.md`: Bericht und Ortholog-Typ beschreiben; verifiziert, wenn im Bericht unter
      OMA nur „doppeltes Paar“ steht und die Zahl der Orthologe um die vorher verlorenen Paare gestiegen ist

## Workflow follow-up

- Danach eigener Change für die Views (`v_gene_lookup` … `v_sl_target`).
- `setup-oracle-database` kann nach 1.2/1.3 abgeschlossen und archiviert werden.
- Change archivieren, wenn die Tasks erledigt sind.
