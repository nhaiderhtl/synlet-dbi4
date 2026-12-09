# synlet-dbi4: Synthetische Letalität bei Mensch, Ratte und *E. coli*

Welche Genpaare sind synthetisch letal (SL), wie lassen sie sich über Orthologe zwischen Mensch, Ratte und *E. coli* K-12
abbilden, und welche kommen als Angriffspunkt gegen Krebs in Frage? Datenbasis: BioGRID, OMA (+ NCBI Orthologs für die Ratte), Essentialitätsdaten.

**Ziel:** ein Oracle-Datenmodell für beliebige Spezies und eine Abfrage *mutiertes menschliches Gen → Liste möglicher
SL-Partner mit Wahrscheinlichkeit*.

## Loslegen

```bash
./install.sh                                        # Daten laden (~530 MB, wird nicht committet)
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

`./clean.sh` löscht die geladenen Daten wieder.

### Datenbank

Oracle ≥ 12c, eigenes Schema. Lokal am einfachsten mit Docker (unter macOS z.B. über Colima):

```bash
docker run -d --name synlet-oracle -p 1521:1521 \
  -e ORACLE_PASSWORD=synlet_admin -e APP_USER=synlet -e APP_USER_PASSWORD=synlet \
  -v "$PWD/datenmodell:/datenmodell" gvenzl/oracle-free:23-slim-faststart
cp .env.example .env               # Verbindung für load.py (SYNLET_DB_DSN, _USER, _PASSWORD)
```

Dann in dieser Reihenfolge (SQL Developer, SQLcl oder `docker exec -it synlet-oracle sqlplus synlet/synlet@FREEPDB1`,
dort Pfade mit `/datenmodell/...`):

```sql
@datenmodell/ddl.sql               -- 7 Tabellen neu anlegen (löscht vorhandene!)
@datenmodell/seed.sql              -- Spezies und Interaktionsarten
@datenmodell/test_constraints.sql  -- optional: prüft die Constraints, muss nur PASS ausgeben
```
```bash
.venv/bin/python datenmodell/load.py   # Rohdaten -> Tabellen (~15 s, wiederholbar; --no-ncbi = Orthologe nur aus OMA)
```
```sql
@datenmodell/views.sql             -- die 5 Views
@datenmodell/sl_api.sql            -- Funktion get_sl_partners
@datenmodell/test_load.sql         -- optional: prüft Daten, Views und Funktion, muss nur PASS ausgeben
SELECT * FROM TABLE(get_sl_partners('BRCA1'));   -- Patientin mit mutiertem BRCA1: SL-Partner
```

Weitere Auswertungen: [`datenmodell/queries.sql`](datenmodell/queries.sql). Annahmen, Entscheidungen und Ergebnisse:
[`DOKUMENTATION.md`](DOKUMENTATION.md). Abgabe-ZIP: `./package.sh`.

## Überblick

| Datei / Ordner | Inhalt |
|---|---|
| [`DOKUMENTATION.md`](DOKUMENTATION.md) | Projekt-Dokumentation: Datenquellen, Annahmen, Entscheidungen, Ergebnisse, Verantwortlichkeiten |
| [`datenmodell/`](datenmodell/ERD.md) | Datenmodell für Oracle SQL: `ERD.md` (Erklärung + Mermaid), `ERD.puml` (PlantUML), Skripte [`ddl.sql`](datenmodell/ddl.sql), [`seed.sql`](datenmodell/seed.sql), [`test_constraints.sql`](datenmodell/test_constraints.sql), [`load.py`](datenmodell/load.py), [`views.sql`](datenmodell/views.sql), [`sl_api.sql`](datenmodell/sl_api.sql), [`test_load.sql`](datenmodell/test_load.sql), [`queries.sql`](datenmodell/queries.sql) |
| [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md) | Ziel der Übung und Ablauf von den Rohdaten bis zur Gen-Mapping-Tabelle |
| [`TODO.md`](TODO.md) | was erledigt ist und was noch fehlt |
| [`analysis/`](analysis/README.md) | Notebook, HTML-Bericht und Ergebnistabellen |
| `install.sh`, `clean.sh` | Daten laden / löschen |
| `package.sh` | baut das Abgabe-ZIP aus den committeten Dateien (ohne Rohdaten) |
| `oma_pairs.py` | lädt Orthologe aus OMA (wird von `install.sh` aufgerufen) |
| `analyze_csv.py` | Spalten-Profil für die großen BioGRID-Dateien (`python3 analyze_csv.py DATEI`) |
| `questions.md`, `notes.md` | offene Fragen und Notizen |
