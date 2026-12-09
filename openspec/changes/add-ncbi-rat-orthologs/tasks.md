# Tasks

## 1. Vorbereitung

- [x] 1.1 Changes `setup-oracle-database` und `load-data-and-views` archivieren (`/opsx:archive`); verifiziert, wenn
      `openspec list --specs` die Specs `sl-database-schema`, `sl-data-loading` und `sl-analysis-views` zeigt und
      `openspec validate add-ncbi-rat-orthologs --strict` keine Archiv-Hinweise mehr meldet

## 2. Daten (`install.sh`, D2)

- [x] 2.1 NCBI-Orthologe gestreamt herunterladen und auf Mensch ↔ Ratte filtern, gene_info der Ratte laden,
      `NCBI-VERSION.txt` schreiben; `clean.sh` und `.gitignore` ergänzen; verifiziert, wenn
      `NCBI-Orthologs-HUMAN-RATNO.tsv` rund 16.900 Zeilen hat, KRAS (3845) → 24525 enthält und `./install.sh` ohne
      `--force` die Dateien als vorhanden erkennt
- [x] 2.2 `ARBEITSABLAUF.md` (Schritt 0: Tabelle der Rohdaten, Versionen und Annahmen) um die NCBI-Dateien ergänzen;
      verifiziert, wenn beide Dateien mit Herkunft, Größe und Gen-ID beschrieben sind

## 3. Schema (D3)

- [x] 3.1 `ddl.sql`: `ORTHOLOGY.source` mit `NOT NULL`, `CHECK`, `UNIQUE (gene_id_1, gene_id_2, source)`, Kommentar;
      `ERD.md` und `ERD.puml` nachziehen; verifiziert, wenn `ddl.sql` zweimal fehlerfrei läuft und die Constraint-Namen
      der Namenskonvention folgen
- [x] 3.2 `test_constraints.sql`: Fälle aus der Spec (fehlende/unbekannte Quelle abgewiesen, gleiches Paar aus zwei
      Quellen erlaubt, doppelt aus derselben Quelle abgewiesen); verifiziert, wenn die Ausgabe nur `PASS` enthält

## 4. Laden (`load.py`, D4, D5)

- [x] 4.1 gene_info der Ratte lesen, Symbole und Synonyme nach D5; verifiziert, wenn Entrez 24525 → `Kras`,
      29261 → `Tyms` und weniger als 1 % der Ratten-Gene mit Entrez-ID ein ID-artiges Symbol haben
- [x] 4.2 NCBI-Orthologe mit `source = 'NCBI'` laden, OMA mit `source = 'OMA'`, Regel D4 (NCBI zuerst, OMA-Zeilen ohne
      Ratten-Entrez überspringen, wenn NCBI das Gen kennt), Zähler im Ladebericht; Schalter `--no-ncbi`; verifiziert,
      wenn KRAS → Kras (NCBI) und CSK → Csk gefunden werden, kein menschliches Gen neben einem NCBI-Ortholog ein
      OMA-ID-Ratten-Ortholog hat und `--no-ncbi` wieder den heutigen Stand ergibt (1.681 SL-Gene mit Ratten-Ortholog)
- [x] 4.3 Wiederholungslauf; verifiziert, wenn alle Zeilenzahlen gleich bleiben

## 5. Views (D6)

- [x] 5.1 `v_orthology` mit Gruppierung, `sources` und `n_orthologs` auf verschiedenen Orthologen; verifiziert, wenn
      TYMS ↔ Tyms genau eine Zeile pro Richtung mit `sources = 'NCBI, OMA'` und `n_orthologs = 1` liefert und
      `v_sl_support` für *E. coli* unverändert 1.434 Paare liefert

## 6. Tests, Abfragen, Doku

- [ ] 6.1 `test_load.sql`: neue Erwartungswerte (rund 1.850 SL-Gene mit Ratten-Ortholog, rund 2.100 abbildbare Paare,
      KRAS/CSK, Quellen von TYMS, keine doppelten Ratten-Gene); verifiziert, wenn die Ausgabe nur `PASS` enthält
- [ ] 6.2 `queries.sql`: Abfrage zu Quellen und Widersprüchen (Orthologe pro Quelle, 78 Gene mit verschiedenen
      Ratten-Entrez-IDs), Ergebnis-Kommentare von Nr. 1, 2 und 5 neu; verifiziert, wenn alle Abfragen fehlerfrei laufen
      und jede ein aktuelles Ergebnis hat
- [ ] 6.3 `DOKUMENTATION.md` (Datenquellen, Entscheidung NCBI mit Begründung und Wegen A–F, Ergebnisse, Grenzen,
      offene Frage „ist NCBI als Ergänzung erlaubt?“), `TODO.md` (Isoformen-/Symbol-Punkte erledigt bzw. auf Weg A
      verweisen); verifiziert, wenn alle Links auf existierende Dateien zeigen

## 7. Abschluss

- [ ] 7.1 Gesamtlauf auf frischer Instanz: `install.sh` (nur NCBI nachladen), `ddl.sql`, `seed.sql`,
      `test_constraints.sql`, `load.py`, `views.sql`, `sl_api.sql`, `test_load.sql`, `queries.sql`; verifiziert, wenn
      nur `PASS` ausgegeben wird und keine Abfrage einen Fehler meldet
