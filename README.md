# synlet-dbi4: Synthetische Letalität bei Mensch, Ratte und *E. coli*

Welche Genpaare sind synthetisch letal (SL), wie lassen sie sich über Orthologe zwischen Mensch, Ratte und *E. coli* K-12
abbilden, und welche kommen als Angriffspunkt gegen Krebs in Frage? Datenbasis: BioGRID, OMA, Essentialitätsdaten.

**Ziel:** ein Oracle-Datenmodell für beliebige Spezies und eine Abfrage *mutiertes menschliches Gen → Liste möglicher
SL-Partner mit Wahrscheinlichkeit*.

## Loslegen

```bash
./install.sh                                        # Daten laden (~400 MB, wird nicht committet)
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

`./clean.sh` löscht die geladenen Daten wieder.

Datenbank (Oracle ≥ 12c, z.B. in SQL Developer oder SQLcl, im eigenen Schema):

```sql
@datenmodell/ddl.sql               -- 7 Tabellen neu anlegen (löscht vorhandene!)
@datenmodell/seed.sql              -- Spezies und Interaktionsarten
@datenmodell/test_constraints.sql  -- optional: prüft die Constraints, muss nur PASS ausgeben
```

## Überblick

| Datei / Ordner | Inhalt |
|---|---|
| [`datenmodell/`](datenmodell/ERD.md) | Datenmodell für Oracle SQL: `ERD.md` (Erklärung + Mermaid), `ERD.puml` (PlantUML), Skripte [`ddl.sql`](datenmodell/ddl.sql), [`seed.sql`](datenmodell/seed.sql), [`test_constraints.sql`](datenmodell/test_constraints.sql) |
| [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md) | Ziel der Übung und Ablauf von den Rohdaten bis zur Gen-Mapping-Tabelle |
| [`TODO.md`](TODO.md) | was erledigt ist und was noch fehlt |
| [`analysis/`](analysis/README.md) | Notebook, HTML-Bericht und Ergebnistabellen |
| `install.sh`, `clean.sh` | Daten laden / löschen |
| `oma_pairs.py` | lädt Orthologe aus OMA (wird von `install.sh` aufgerufen) |
| `analyze_csv.py` | Spalten-Profil für die großen BioGRID-Dateien (`python3 analyze_csv.py DATEI`) |
| `questions.md`, `notes.md` | offene Fragen und Notizen |
