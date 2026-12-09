# Proposal

> **Beim Merge mit `feature/load-data-and-views` ersetzt (09.12.2026):** Als Lade-Skript gilt `datenmodell/load.py`
> (Change `load-data-and-views`, Spec `sl-data-loading`); `load_data.py` und die Spalte `ORTHOLOGY.ortholog_type` wurden
> entfernt. Übernommen wurden `docker-compose.yml`, `.env.example` und der feste Ordnername `BIOGRID-SYSTEM-5.0.263.tab3`;
> die Spec `sl-database-environment` steht unter `openspec/specs/`. Archiviert ohne Spec-Sync.

## Why

Das Schema (`datenmodell/ddl.sql`, `seed.sql`) steht, ist aber leer. Die Rohdaten aus `install.sh` (BioGRID, OMA,
Essentialität, UniProt-ID-Brücke) liegen nur als Dateien vor. Ohne Lade-Skript gibt es keine Grundlage für die Views
und die Abfrage „mutiertes Gen → SL-Partner“ (`TODO.md`: „Lade-Skripte: Rohdaten → Tabellen“). Außerdem gibt es noch
keine Oracle-Instanz, auf der Schema und Daten laufen (offene Task 1.1 aus `setup-oracle-database`).

## What Changes

- Neue Oracle-Umgebung in Docker (`gvenzl/oracle-free`) mit Compose-Datei und Verbindungsdaten in einer `.env`, damit
  jeder im Team dieselbe Datenbank reproduzierbar starten kann.
- Neues Python-Lade-Skript, das nach `ddl.sql` → `seed.sql` alle Rohdaten in die 7 Tabellen lädt (Gene, Aliase,
  Essentialität, Veröffentlichungen, Interaktionen, Orthologe) und am Ende pro Tabelle die geladenen und pro Grund die
  verworfenen Zeilen meldet.
  - Welche Interaktionsarten geladen werden, bestimmt allein `INTERACTION_TYPE` (Seed); welche Spezies, allein `SPECIES`.
  - Menschliche SL-Daten werden aus SL-Datei (tab3) und Organismus-Datei (MITAB) zusammengeführt.
  - Es werden alle Gene aus allen Quellen geladen; Symbole kommen aus BioGRID bzw. der UniProt-Tabelle, sonst ist das
    Symbol die Entrez-ID.
- **Alle Orthologie-Daten Mensch ↔ Ratte / *E. coli* bleiben erhalten:** OMA-Paare, bei denen eine Seite keine
  Entrez-ID hat (27 % der Paare Mensch–Ratte), werden nicht mehr verworfen. Die Seite wird über UniProt-/RefSeq-IDs
  einem bekannten Gen zugeordnet oder als Gen mit der OMA-ID als Schlüssel angelegt. Der OMA-Ortholog-Typ
  (`1:1`, `1:n`, `m:1`, `m:n`) wird in der neuen Spalte `ORTHOLOGY.ortholog_type` gespeichert.
- `install.sh` lädt die SL-Datei fest in Version **5.0.263** (wie in der Aufgabe) statt „LATEST“; die UniProt-Tabelle
  für *E. coli* enthält zusätzlich RefSeq-IDs.
- `requirements.txt` bekommt `oracledb`.
- `README.md`, `ERD.md`, `TODO.md`: Ablauf Docker → `ddl.sql` → `seed.sql` → Laden beschreiben; in `ERD.md` bei den
  offenen Punkten die 2 menschlichen MI:2373-Paare mit Score ≤ −20 vermerken.

**Nicht** Teil dieses Changes:

- Die Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`, `v_sl_target`.
- Zusätzliche Quellen außerhalb der Aufgabe (z.B. NCBI `gene_info` für Ratten-Symbole).
- Weitere Interaktionsarten (z.B. MI:2371 positiv genetisch); sie bräuchten nur eine Seed-Zeile.
- `score_max` pro Spezies (Schemaänderung).

## Capabilities

### New Capabilities

- `sl-data-import`: Rohdaten-Import in das SL-Schema: welche Quellen und Zeilen geladen werden, wie Gene über
  Quellen hinweg identifiziert und benannt werden, wie Paare und Orthologe den Constraints genügen und was beim Laden
  verworfen und gemeldet wird.
- `sl-database-environment`: die lokale Oracle-Datenbank in Docker, auf der Schema und Import laufen.

### Modified Capabilities

(keine archivierten. `sl-database-schema` aus dem noch offenen Change `setup-oracle-database` bekommt dort die
Spalte `ortholog_type`; die Änderung steht in dessen Spec, `ddl.sql` und `test_constraints.sql`.)

## Impact

- Neue Dateien: Lade-Skript (Python), `docker-compose.yml`, `.env.example`.
- Geändert: `install.sh` (SL-Datei fest auf 5.0.263, RefSeq in der UniProt-Tabelle), `datenmodell/ddl.sql`,
  `test_constraints.sql`, `ERD.md`, `ERD.puml` (`ORTHOLOGY.ortholog_type`), `requirements.txt` (`oracledb`), `.gitignore` (`.env`),
  `README.md`, `datenmodell/ERD.md`, `TODO.md`.
- Abhängigkeiten: Docker; Python-Paket `python-oracledb` im Thin-Modus (kein Oracle Instant Client nötig).
- Voraussetzung: `setup-oracle-database` (Tabellen- und Spaltennamen, Seed). Schließt dort Task 1.1 (Instanz).
- Die SL-Datei 5.0.264 auf der Platte muss nach dem Pinnen durch 5.0.263 ersetzt werden (`./install.sh --force`).
