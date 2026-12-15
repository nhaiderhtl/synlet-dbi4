# synlet-dbi4: Synthetische Letalität bei Mensch, Ratte und *E. coli*

Welche Genpaare sind synthetisch letal (SL), wie lassen sie sich über Orthologe zwischen Mensch, Ratte und *E. coli* K-12
abbilden, und welche kommen als Angriffspunkt gegen Krebs in Frage? Datenbasis: BioGRID, OMA (+ NCBI Orthologs für die Ratte), Essentialitätsdaten.

**Ziel:** ein Oracle-Datenmodell für beliebige Spezies und eine Abfrage *mutiertes menschliches Gen → Liste möglicher
SL-Partner mit Wahrscheinlichkeit*.

## Loslegen

```bash
data/install.sh                                     # Daten laden (~530 MB, wird nicht committet)
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

`data/clean.sh` löscht die geladenen Daten wieder. Die Rohdaten landen im Projektordner (`BIOGRID-*/`,
`OMA-Orthology/`, …) und sind in `.gitignore`.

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
sql() { docker compose exec -T oracle sh -c "printf 'set serveroutput on\nwhenever sqlerror exit failure\n@/sql/$1\nexit\n' | sqlplus -s \"\$APP_USER/\$APP_USER_PASSWORD@FREEPDB1\""; }

sql schema/ddl.sql            # 6 Tabellen neu anlegen (löscht vorhandene!)
sql schema/seed.sql           # Spezies und Interaktionsarten
sql tests/test_constraints.sql   # optional: prüft die Constraints, muss nur PASS ausgeben
```

Verbindung mit SQL Developer o.ä.: Host `localhost`, Port `1521`, Service `FREEPDB1`, Benutzer/Passwort aus `.env`.
`docker compose down` stoppt die Datenbank, `docker compose down -v` löscht sie samt Daten.

## Daten laden und abfragen

Nach `ddl.sql` und `seed.sql` lädt `load/load.py` alle Rohdaten aus `data/install.sh` in die Tabellen. Die
Verbindungsdaten (`ORACLE_DSN`, `APP_USER`, `APP_USER_PASSWORD`) kommen aus derselben `.env`; das Python-Paket
`oracledb` braucht keinen Oracle-Client.

```bash
.venv/bin/python load/load.py     # Rohdaten -> Tabellen (~35 s, wiederholbar: erneut ~70 s; --no-ncbi = nur OMA)
sql api/views.sql                 # die 5 Views
sql api/sl_api.sql                # Paket sl_api: get_sl_partners und get_sl_partners_ranked
sql tests/test_load.sql           # optional: prüft Daten, Views und Funktionen, muss nur PASS ausgeben
```

Unit-Tests für `load.py` (ohne Datenbank und ohne Rohdaten, < 1 s):

```bash
.venv/bin/python -m unittest discover -s load -p 'test_*.py'
```

- `load.py` löscht die alten Daten und lädt alles in **einer Transaktion** neu (bei einem Fehler bleibt der alte Stand).
- Am Ende steht ein **Bericht**: geladene und übersprungene Zeilen je Quelldatei und Grund.
- Orthologe kommen aus OMA und für die Ratte zusätzlich aus NCBI; die Herkunft steht in `ORTHOLOGY.source`.

```sql
SELECT * FROM TABLE(sl_api.get_sl_partners('BRCA1'));          -- Patientin mit mutiertem BRCA1: SL-Partner
SELECT * FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1'));   -- dieselben nach Evidenz beim Menschen sortiert
```

Die Abfragen zum Ziel der Übung: [`sql/queries/queries.sql`](sql/queries/queries.sql). Annahmen, Entscheidungen
und Ergebnisse: [`docs/DOKUMENTATION.md`](docs/DOKUMENTATION.md). Abgabe-ZIP: `./package.sh`.

## Überblick

Jeder Ordner hat genau eine Aufgabe; die Reihenfolge unten ist auch die Reihenfolge der Arbeitsschritte.

| Ordner / Datei | Aufgabe |
|---|---|
| [`data/`](data/install.sh) | Rohdaten besorgen: [`install.sh`](data/install.sh) lädt sie (ruft [`oma_pairs.py`](data/oma_pairs.py) für die OMA-Orthologe), [`clean.sh`](data/clean.sh) löscht sie wieder |
| `docker-compose.yml`, `.env.example` | die Oracle-Datenbank in Docker und die Vorlage für die Verbindungsdaten |
| [`sql/schema/`](sql/schema/ddl.sql) | das Datenmodell: [`ddl.sql`](sql/schema/ddl.sql) (6 Tabellen), [`seed.sql`](sql/schema/seed.sql) (Spezies, Interaktionsarten) |
| [`load/`](load/load.py) | [`load.py`](load/load.py) füllt die Tabellen aus den Rohdaten, daneben seine Unit-Tests [`test_load_unit.py`](load/test_load_unit.py) |
| [`sql/api/`](sql/api/views.sql) | die Auswertung: [`views.sql`](sql/api/views.sql) (5 Views) und [`sl_api.sql`](sql/api/sl_api.sql) (PL/SQL-Paket `sl_api` mit `get_sl_partners`, `get_sl_partners_ranked`) |
| [`sql/queries/`](sql/queries/queries.sql) | [`queries.sql`](sql/queries/queries.sql): die Abfragen zum Ziel der Übung, mit Ergebnis unter jeder Abfrage |
| [`sql/tests/`](sql/tests/test_load.sql) | [`test_constraints.sql`](sql/tests/test_constraints.sql) prüft das Schema, [`test_load.sql`](sql/tests/test_load.sql) die geladenen Daten, Views und Funktionen |
| [`docs/`](docs/DOKUMENTATION.md) | alle Texte: [`DOKUMENTATION.md`](docs/DOKUMENTATION.md) (Quellen, Annahmen, Entscheidungen, Ergebnisse), [`ERD.md`](docs/ERD.md) + [`ERD.puml`](docs/ERD.puml) (Datenmodell), [`ARBEITSABLAUF.md`](docs/ARBEITSABLAUF.md), [`TODO.md`](docs/TODO.md), [`questions.md`](docs/questions.md), [`reports/`](docs/reports/) (Protokolle der Testläufe) |
| `package.sh`, `requirements.txt` | Abgabe-ZIP bauen, Python-Abhängigkeit (`oracledb`) |

Die explorative Analyse (Notebook, HTML-Bericht, Ergebnis-CSVs) und die OpenSpec-Planung sind nicht mehr Teil
des Projekts; sie stehen weiter in der Git-Historie: `git checkout dfeb99e -- analysis/`.
