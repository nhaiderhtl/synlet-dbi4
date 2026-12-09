# Proposal

## Why

Das Datenmodell (`datenmodell/ERD.md`, `ERD.puml`) ist fertig, existiert aber nur auf Papier. Bevor Lade-Skripte und
Views geschrieben werden können, braucht es ein Oracle-Schema, das die 7 Tabellen samt aller Constraints anlegt und
sich beliebig oft neu aufsetzen lässt (`TODO.md`: „DDL für Oracle“).

## What Changes

- Neues Skript `datenmodell/ddl.sql`: legt die 7 Tabellen `SPECIES`, `GENE`, `GENE_ALIAS`, `INTERACTION_TYPE`,
  `PUBLICATION`, `INTERACTION`, `ORTHOLOGY` mit Primär-, Fremd-, Unique- und Check-Constraints an, dazu Indizes auf
  den Fremdschlüsseln und Kommentare (`COMMENT ON`). Es löscht vorhandene Tabellen vorher, ist also wiederholbar.
- Neues Skript `datenmodell/seed.sql`: füllt die Referenzdaten, die das Modell vorgibt: 3 Spezies (Mensch, Ratte,
  *E. coli* K-12) und 3 Interaktionsarten (MI:2370 SL, MI:2369 synthetic growth defect, MI:2373 negativ genetisch
  mit `score_max = −20`).
- Neues Skript `datenmodell/test_constraints.sql`: prüft, dass die Constraints ungültige Daten abweisen.
- `ERD.md`/`README.md` verweisen auf die Skripte und beschreiben die Reihenfolge `ddl.sql` → `seed.sql`.

**Nicht** Teil dieses Changes (eigene Changes danach):

- Lade-Skripte Rohdaten → Tabellen (BioGRID, OMA, UniProt, Essentialität).
- Die Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`, `v_sl_target`.

## Capabilities

### New Capabilities

- `sl-database-schema`: das Oracle-Schema für SL-Daten beliebiger Spezies: welche Tabellen es gibt, welche Daten sie
  annehmen bzw. abweisen, welche Referenzdaten vorhanden sind und wie es neu aufgesetzt wird.

### Modified Capabilities

(keine)

## Impact

- Neue Dateien in `datenmodell/`: `ddl.sql`, `seed.sql`, `test_constraints.sql`.
- Voraussetzung: eine Oracle-Datenbank ab 12c (für `IDENTITY`-Spalten) und ein Schema mit `CREATE TABLE`-Recht.
- Die späteren Lade-Skripte und Views bauen auf genau diesen Tabellen- und Spaltennamen auf.
