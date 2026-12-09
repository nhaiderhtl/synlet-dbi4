# Proposal

## Why

Die Daten sind geladen (`load-raw-data`), aber die eigentliche Frage der Übung, „mutiertes menschliches Gen → Liste
möglicher SL-Partner mit Wahrscheinlichkeit“, braucht heute eine lange Join-Abfrage über 6 Tabellen. `ERD.md` legt
dafür 5 Views fest; sie fehlen noch (`TODO.md`: „Views …“). Erst mit ihnen ist das Ergebnis eine einzige, nachvollziehbare
Abfrage.

## What Changes

- Neues Skript `datenmodell/views.sql` (nach `ddl.sql`, wiederholbar mit `CREATE OR REPLACE VIEW`) mit:
  - `v_gene_lookup`: jedes Gen unter Symbol und allen Aliasen auffindbar (`H13` → HM13).
  - `v_orthology`: Orthologe in beiden Richtungen, mit Ortholog-Typ.
  - `v_sl_pair`: die SL-Paare jeder Spezies nach `counts_as_sl` und `score_max`, ein Paar einmal.
  - `v_sl_support`: welche Spezies welches menschliche Paar stützt, mit Anzahl der Wege und ob die Stütze auch nur über
    `1:1`-Orthologe gilt.
  - `v_sl_target`: pro Gen die SL-Partner mit `probability` (= stützende Spezies / Spezies in `SPECIES`),
    `n_support_species`, `support_species`, `n_mappings`, `support_1to1`, `target_essential`.
- Neues Skript `datenmodell/test_views.sql`: prüft die Views mit eigenen Testdaten (PASS/FAIL, `ROLLBACK`).
- `ERD.md`, `README.md`, `TODO.md`: Views und Beispielabfrage beschreiben; Spalte `support_1to1` und den heutigen
  Datenstand (keine Überschneidung Mensch/*E. coli*, HM13 ohne Treffer) dokumentieren.

**Nicht** Teil dieses Changes:

- Änderungen am Schema oder am Import.
- Gewichte, andere Nenner (nur Spezies, in denen das Paar vorkommen kann) oder Filter auf `1:1`; die Views zeigen
  die Information, entscheiden aber nicht.
- Materialisierte Views oder gespeicherte Ergebnisse.

## Capabilities

### New Capabilities

- `sl-target-query`: Abfragen über die geladenen Daten: Gene unter jedem Namen finden, Orthologe beidseitig, SL-Paare
  je Spezies, Stütze menschlicher Paare durch andere Spezies und die Liste der SL-Partner mit Wahrscheinlichkeit.

### Modified Capabilities

(keine)

## Impact

- Neue Dateien: `datenmodell/views.sql`, `datenmodell/test_views.sql`.
- Geändert: `datenmodell/ERD.md`, `README.md`, `TODO.md`.
- Ablauf: `ddl.sql` → `seed.sql` → `views.sql` → `load_data.py` (Views hängen nur am Schema, nicht an den Daten).
- `ddl.sql` löscht und erzeugt die Tabellen neu; die Views werden dabei kurz ungültig und kompilieren beim nächsten
  Zugriff von selbst neu. `views.sql` erneut auszuführen ist trotzdem jederzeit möglich.
