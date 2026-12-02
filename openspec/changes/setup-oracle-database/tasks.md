# Tasks

## 1. Umgebung

- [ ] 1.1 Oracle-Instanz und Schema festlegen (Schulserver oder lokal) und Version prüfen; verifiziert, wenn
      `SELECT banner FROM v$version` eine Version ≥ 12c liefert und das Schema `CREATE TABLE` darf

## 2. DDL (`datenmodell/ddl.sql`)

- [ ] 2.1 Kopf mit Warnung („löscht alle Daten“) und Lösch-Block (D2) für die 7 Tabellen; verifiziert, wenn der Block
      in einem leeren Schema ohne Fehler durchläuft
- [ ] 2.2 Stammdaten-Tabellen `SPECIES`, `GENE` (inkl. `UNIQUE (gene_id, species_id)`), `GENE_ALIAS` mit IDENTITY,
      Constraints nach D4–D8; verifiziert durch `SELECT table_name FROM user_tables`
- [ ] 2.3 Beleg-Tabellen `INTERACTION_TYPE`, `PUBLICATION`, `INTERACTION` mit zusammengesetzten Fremdschlüsseln auf
      `GENE` und `CHECK (gene_a_id < gene_b_id)`; verifiziert durch `user_constraints` (alle Namen nach D6 vorhanden)
- [ ] 2.4 `ORTHOLOGY` mit zusammengesetzten Fremdschlüsseln, `CHECK (species_id_1 < species_id_2)` und
      `UNIQUE (gene_id_1, gene_id_2)`; verifiziert durch `user_constraints`
- [ ] 2.5 Indizes nach D7; verifiziert durch `SELECT index_name FROM user_indexes`
- [ ] 2.6 `COMMENT ON TABLE/COLUMN` nach D9; verifiziert durch `user_tab_comments`
- [ ] 2.7 `ddl.sql` zweimal hintereinander ausführen; verifiziert, wenn beide Läufe ohne Fehler enden

## 3. Referenzdaten (`datenmodell/seed.sql`)

- [ ] 3.1 3 Spezies (9606 Homo sapiens/Mensch, 10116 Rattus norvegicus/Ratte, 83333 Escherichia coli K-12/E. coli)
      und 3 Interaktionsarten (MI:2370, MI:2369, MI:2373 mit `score_max = -20`) einfügen, `COMMIT`; verifiziert durch
      Szenario „Seed nach DDL“ (genau 3 bzw. 3 Zeilen)

## 4. Constraint-Tests (`datenmodell/test_constraints.sql`)

- [ ] 4.1 Gültige Testdaten (je 2 Gene Mensch/*E. coli*, Aliase, 1 Publikation, 1 Interaktion, 1 Ortholog) einfügen
      und Automatische IDs prüfen; verifiziert, wenn alle Inserts gelingen und IDs vergeben sind
- [ ] 4.2 Für jedes Abweis-Szenario der Spec einen PASS/FAIL-Block (D10), inkl. Kaskade beim Löschen eines Gens;
      verifiziert, wenn die Ausgabe nur `PASS` enthält
- [ ] 4.3 `ROLLBACK` am Ende; verifiziert, wenn danach nur die Seed-Daten in den Tabellen stehen

## 5. Dokumentation

- [x] 5.1 In `datenmodell/ERD.md` und `README.md` die Skripte und die Reihenfolge `ddl.sql` → `seed.sql` →
      `test_constraints.sql` beschreiben; in `TODO.md` den Punkt „DDL“ abhaken; verifiziert, wenn die Links auf die
      Dateien zeigen
- [ ] 5.2 Gesamtlauf auf der Instanz aus 1.1: `ddl.sql`, `seed.sql`, `test_constraints.sql` nacheinander; verifiziert,
      wenn keine Fehler und nur `PASS` ausgegeben werden

## Workflow follow-up

- Danach eigene Changes für die Lade-Skripte (Paare sortiert einfügen, siehe Risiko in `design.md`) und für die Views.
- Change archivieren, wenn die Tasks erledigt sind.
