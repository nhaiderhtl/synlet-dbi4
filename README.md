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

## Daten laden und abfragen

Nach `ddl.sql` und `seed.sql` lädt `datenmodell/load.py` alle Rohdaten aus `./install.sh` in die Tabellen. Die
Verbindungsdaten (`ORACLE_DSN`, `APP_USER`, `APP_USER_PASSWORD`) kommen aus derselben `.env`; das Python-Paket
`oracledb` braucht keinen Oracle-Client.

```bash
.venv/bin/python datenmodell/load.py   # Rohdaten -> Tabellen (~35 s, wiederholbar: erneut ~70 s; --no-ncbi = nur OMA)
sql views.sql                          # die 5 Views
sql sl_api.sql                         # Funktionen get_sl_partners und get_sl_partners_ranked
sql test_load.sql                      # optional: prüft Daten, Views und Funktion, muss nur PASS ausgeben
```

Unit-Tests für `load.py` (ohne Datenbank und ohne Rohdaten, < 1 s):

```bash
.venv/bin/python -m unittest discover -s datenmodell -p 'test_*.py'
```

- `load.py` löscht die alten Daten und lädt alles in **einer Transaktion** neu (bei einem Fehler bleibt der alte Stand).
- Am Ende steht ein **Bericht**: geladene und übersprungene Zeilen je Quelldatei und Grund.
- Orthologe kommen aus OMA und für die Ratte zusätzlich aus NCBI; die Herkunft steht in `ORTHOLOGY.source`.

```sql
SELECT * FROM TABLE(get_sl_partners('BRCA1'));          -- Patientin mit mutiertem BRCA1: SL-Partner
SELECT * FROM TABLE(get_sl_partners_ranked('BRCA1'));   -- dieselben nach Evidenz beim Menschen sortiert
```

Weitere Auswertungen: [`datenmodell/queries.sql`](datenmodell/queries.sql). Annahmen, Entscheidungen und Ergebnisse:
[`docs/DOKUMENTATION.md`](docs/DOKUMENTATION.md). Abgabe-ZIP: `./package.sh`.

## Überblick

Code liegt im Projektordner und in `datenmodell/`, alle Texte in [`docs/`](docs/DOKUMENTATION.md).

| Datei / Ordner | Inhalt |
|---|---|
| `install.sh`, `clean.sh` | Rohdaten laden / löschen (`oma_pairs.py` holt die OMA-Orthologe) |
| `docker-compose.yml`, `.env.example` | Oracle-Datenbank in Docker, Vorlage für die Verbindungsdaten |
| [`datenmodell/`](datenmodell/ddl.sql) | [`ddl.sql`](datenmodell/ddl.sql), [`seed.sql`](datenmodell/seed.sql), [`load.py`](datenmodell/load.py), [`views.sql`](datenmodell/views.sql), [`sl_api.sql`](datenmodell/sl_api.sql), [`queries.sql`](datenmodell/queries.sql) und die Tests [`test_constraints.sql`](datenmodell/test_constraints.sql), [`test_load.sql`](datenmodell/test_load.sql), [`test_load_unit.py`](datenmodell/test_load_unit.py) |
| `package.sh` | baut das Abgabe-ZIP aus den committeten Dateien (ohne Rohdaten) |
| [`docs/DOKUMENTATION.md`](docs/DOKUMENTATION.md) | Projekt-Dokumentation: Datenquellen, Annahmen, Entscheidungen, Ergebnisse, Verantwortlichkeiten |
| [`docs/ERD.md`](docs/ERD.md) | Datenmodell erklärt (Mermaid), dazu [`docs/ERD.puml`](docs/ERD.puml) als PlantUML |
| [`docs/ARBEITSABLAUF.md`](docs/ARBEITSABLAUF.md) | Ziel der Übung und Ablauf von den Rohdaten bis zum Mapping |
| [`docs/TODO.md`](docs/TODO.md), [`docs/questions.md`](docs/questions.md) | Stand der Arbeit, offene Fragen |
| [`docs/reports/`](docs/reports/) | Protokolle der Testläufe |

Die explorative Analyse (Notebook, HTML-Bericht, Ergebnis-CSVs) und die OpenSpec-Planung sind nicht mehr Teil
des Projekts; sie stehen weiter in der Git-Historie: `git checkout dfeb99e -- analysis/`.
