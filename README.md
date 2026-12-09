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

## Datenbank starten

Oracle 23ai Free läuft in Docker (`docker-compose.yml`, Image `gvenzl/oracle-free`). Die Daten liegen in einem
Docker-Volume und überleben Neustarts.

```bash
cp .env.example .env          # Passwörter eintragen; .env wird nicht committet
docker compose up -d          # erster Start ~1-2 min, fertig wenn "healthy":
docker compose ps
```

Die SQL-Skripte laufen mit dem `sqlplus` im Container (kein Oracle-Client auf dem Rechner nötig), als Benutzer
`APP_USER` aus der `.env`:

```bash
sql() { docker compose exec -T oracle sh -c "printf 'set serveroutput on\nwhenever sqlerror exit failure\n@/datenmodell/$1\nexit\n' | sqlplus -s \"\$APP_USER/\$APP_USER_PASSWORD@FREEPDB1\""; }

sql ddl.sql                   # 7 Tabellen neu anlegen (löscht vorhandene!)
sql seed.sql                  # Spezies und Interaktionsarten
sql test_constraints.sql      # optional: prüft die Constraints, muss nur PASS ausgeben
```

Verbindung mit SQL Developer o.ä.: Host `localhost`, Port `1521`, Service `FREEPDB1`, Benutzer/Passwort aus `.env`.
`docker compose down` stoppt die Datenbank, `docker compose down -v` löscht sie samt Daten.

## Daten laden

Nach `ddl.sql` und `seed.sql` lädt `load_data.py` alle Rohdaten aus `./install.sh` in die Tabellen (~40 s,
~350 MB RAM). Verbindungsdaten kommen aus derselben `.env`; das Python-Paket `oracledb` braucht keinen Oracle-Client.

```bash
.venv/bin/python load_data.py --check   # nur Verbindung testen, zeigt die Spezies aus dem Seed
.venv/bin/python load_data.py           # alles laden (eine Transaktion: alles oder nichts)
.venv/bin/python -m unittest test_load_data   # Parser-Tests, ohne Datenbank
```

- Was geladen wird, bestimmt der Seed: nur Spezies aus `SPECIES` und Interaktionsarten aus `INTERACTION_TYPE`.
- Der Import läuft nur in leere Tabellen. **Neu laden** = `sql ddl.sql`, `sql seed.sql`, `load_data.py`.
- Am Ende steht ein **Bericht**: Zeilen je Tabelle und alle nicht geladenen Quellzeilen je Datei und Grund, z.B.
  `Art nicht im Seed` (physikalische Interaktionen u.ä.), `keine ID` (*E. coli*-Interaktionen ohne UniProt-Accession),
  `Selbst-Interaktion`, `doppeltes Paar` (mehrere OMA-Proteine, dasselbe Genpaar). `kein Symbol, Fallback-ID` zählt
  Gene, deren Symbol die Entrez-ID ist (v.a. Ratte: die meisten Ratten-Gene kommen nur in OMA vor, nicht in BioGRID).
- **Kein Ortholog-Paar geht verloren.** Der Abschnitt „OMA-Proteine“ zeigt, wie jedes OMA-Protein einem Gen zugeordnet
  wurde: über Entrez/Accession, über UniProt-/RefSeq-IDs aus BioGRID, oder als neues Gen mit der OMA-ID als Schlüssel
  (Symbol = OMA-Canonical-ID, z.B. `A0A8I6ANY2`). `ORTHOLOGY.ortholog_type` enthält den OMA-Typ (`1:1` am
  verlässlichsten).

## Überblick

| Datei / Ordner | Inhalt |
|---|---|
| [`datenmodell/`](datenmodell/ERD.md) | Datenmodell für Oracle SQL: `ERD.md` (Erklärung + Mermaid), `ERD.puml` (PlantUML), Skripte [`ddl.sql`](datenmodell/ddl.sql), [`seed.sql`](datenmodell/seed.sql), [`test_constraints.sql`](datenmodell/test_constraints.sql) |
| [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md) | Ziel der Übung und Ablauf von den Rohdaten bis zur Gen-Mapping-Tabelle |
| [`TODO.md`](TODO.md) | was erledigt ist und was noch fehlt |
| [`analysis/`](analysis/README.md) | Notebook, HTML-Bericht und Ergebnistabellen |
| `install.sh`, `clean.sh` | Daten laden / löschen |
| `docker-compose.yml`, `.env.example` | Oracle-Datenbank in Docker, Vorlage für die Verbindungsdaten |
| `oma_pairs.py` | lädt Orthologe aus OMA (wird von `install.sh` aufgerufen) |
| `load_data.py`, `test_load_data.py` | lädt die Rohdaten in die Oracle-Tabellen, Tests der Parser |
| `analyze_csv.py` | Spalten-Profil für die großen BioGRID-Dateien (`python3 analyze_csv.py DATEI`) |
| `questions.md`, `notes.md` | offene Fragen und Notizen |
