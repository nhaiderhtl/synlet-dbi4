# Proposal

## Why

Das Schema (`datenmodell/ddl.sql`, Change `setup-oracle-database`) ist geschrieben, aber leer. Um die eigentliche Frage
zu beantworten, nämlich *welche SL-Paare anderer Spezies wirklich auf menschliche Gene abbilden und welche SL-Partner
ein mutiertes menschliches Gen hat*, müssen die Rohdaten in die 7 Tabellen und die Views aus `ERD.md` existieren.
Dieser Change setzt **nur das um, was dafür nötig ist**: Laden, 5 Views, eine Funktion für „Patientin mit mutiertem
Gen X“, eine Datei mit Insight-Abfragen, dazu die Projekt-Dokumentation und das Abgabe-ZIP, die die Angabe verlangt
(„write the necessary queries/procedures“, „professional documentation … who was responsible for what“,
„upload only one zip-file per group“).

Eine Vorab-Auswertung der Rohdaten (Python, 09.12.2026) zeigt, was die Abfragen liefern werden:

| Kennzahl | Wert |
|---|---|
| Mensch: SL-Paare (MI:2370, Entrez, ungerichtet) | 2.216 Paare, 1.954 Gene |
| *E. coli*: gemessene negativ-genetische Paare (MI:2373) | 94.498, davon 25.187 mit Score ≤ −20 |
| *E. coli*-Gene mit menschlichem Ortholog (OMA) | 463 |
| *E. coli*-SL-Kandidaten, die auf ein menschliches Paar abbilden | **1.434** |
| … davon auch beim Menschen SL | **0** |
| menschliche SL-Paare, deren Ortholog-Paar in *E. coli* überhaupt gemessen wurde | **0** |
| Ratte: SL-Daten in BioGRID | keine |

Kein Paar wird von zwei Spezies gestützt. Mit dem Nenner aus dem ERD (alle Spezies) hat damit jeder Kandidat
`probability = 0.33`. Die Abfragen müssen deshalb zusätzlich nach Belegen (`n_mappings`, Anzahl Studien, Score)
sortieren. Am ERD ändert sich nichts.

## What Changes

- Neues Lade-Skript `datenmodell/load.py` (Python, `python-oracledb`): liest die Rohdaten aus `install.sh` und füllt
  `GENE`, `GENE_ALIAS`, `PUBLICATION`, `INTERACTION` und `ORTHOLOGY` für Mensch, Ratte und *E. coli* K-12.
  Wiederholbar: Es leert die Daten-Tabellen vorher, die Seed-Daten bleiben.
- Neues Skript `datenmodell/views.sql`: die 5 Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`,
  `v_sl_target` genau wie in `ERD.md` beschrieben.
- Neues Skript `datenmodell/sl_api.sql`: PL/SQL-Funktion `get_sl_partners(gene_name)`, die für ein menschliches Gen
  (Symbol, Synonym oder ID) die SL-Partner mit Wahrscheinlichkeit als Tabelle liefert:
  `SELECT * FROM TABLE(get_sl_partners('BRCA1'))`.
- Neue Datei `datenmodell/queries.sql`: kommentierte Insight-Abfragen (Überblick pro Spezies, Mapping-Bilanz,
  *E. coli* → Mensch, Ratte testbar, Gen → SL-Partner, bekannte Paare, Belegkette).
- Neues Skript `datenmodell/test_load.sql`: prüft Zeilenzahlen und bekannte Paare nach dem Laden (`PASS`/`FAIL`).
- Neue Projekt-Dokumentation `DOKUMENTATION.md`: Datenquellen mit Versionen, Annahmen, Entscheidungen, Ergebnisse
  (Insights) und wer wofür verantwortlich war.
- Neues Skript `package.sh`: baut das Abgabe-ZIP aus den versionierten Dateien (ohne Rohdaten und `.venv`).
- `requirements.txt` bekommt `oracledb`; `README.md`, `ERD.md` und `TODO.md` beschreiben die Reihenfolge
  `ddl.sql → seed.sql → load.py → views.sql`.

**Nicht** Teil dieses Changes:

- Änderungen am ERD oder an `ddl.sql` (z.B. Ortholog-Typ als Spalte, Gewichte, anderer Nenner).
- Die CSV-Tabellen `gen_mapping.csv` und `paar_mapping.csv` aus `ARBEITSABLAUF.md` Schritt 4/5: Views und
  `queries.sql` ersetzen sie. Notebook und HTML-Bericht bleiben unverändert.
- Weitere Quellen (DepMap, COSMIC, DGIdb, eggNOG), positive genetische Interaktionen (MI:2371) und weitere Spezies.

## Capabilities

### New Capabilities

- `sl-data-loading`: welche Rohdaten wie in die Tabellen kommen (Filter, ID-Abgleich, Sortierung, Wiederholbarkeit).
- `sl-analysis-views`: welche Views es gibt, was sie liefern, wie die Wahrscheinlichkeit entsteht und welche
  Insight-Abfragen mitgeliefert werden.

### Modified Capabilities

(keine; `sl-database-schema` aus `setup-oracle-database` bleibt unverändert)

## Impact

- Neue Dateien in `datenmodell/`: `load.py`, `views.sql`, `sl_api.sql`, `queries.sql`, `test_load.sql`; im
  Wurzelordner `DOKUMENTATION.md` und `package.sh`.
- Bereits außerhalb dieses Changes erledigt (Branch `feature/load-data-and-views`): `install.sh` lädt die SL-Datei
  fest in Version 5.0.263, `oma_pairs.py` schreibt den OMA-Release nach `OMA-Orthology/OMA-VERSION.txt`.
- Neue Python-Abhängigkeit `oracledb` (Thin-Modus, kein Oracle-Client nötig).
- **Voraussetzung:** eine laufende Oracle-Instanz (≥ 12c), auf der `ddl.sql` und `seed.sql` gelaufen sind (Task 1.1
  von `setup-oracle-database`). Lokal steht dafür Colima mit dem Image `gvenzl/oracle-free:23-slim-faststart` bereit.
- Laufzeit des Ladens: einmaliges Lesen der Mensch-Organismusdatei (~1 GB) für Symbole und Synonyme.
