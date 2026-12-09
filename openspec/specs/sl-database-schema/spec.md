# sl-database-schema Specification

## Purpose
Das Oracle-Schema speichert SL-Interaktionen, Gene, Aliase und Orthologe beliebiger Spezies so, dass ungültige Daten
schon von der Datenbank abgewiesen werden und das Schema jederzeit neu aufgesetzt werden kann.

## Requirements

### Requirement: Schema neu aufsetzen
Das Setup MUST die 7 Tabellen SPECIES, GENE, GENE_ALIAS, INTERACTION_TYPE, PUBLICATION, INTERACTION und ORTHOLOGY in
einem leeren oder bereits eingerichteten Schema fehlerfrei anlegen. Vorhandene Tabellen dieses Modells werden dabei
vorher gelöscht.

#### Scenario: Leeres Schema
- **WHEN** `ddl.sql` in einem Schema ohne diese Tabellen ausgeführt wird
- **THEN** existieren danach alle 7 Tabellen und das Skript meldet keinen Fehler

#### Scenario: Zweiter Lauf
- **WHEN** `ddl.sql` ein zweites Mal im selben Schema ausgeführt wird
- **THEN** sind die Tabellen neu und leer angelegt und das Skript meldet keinen Fehler

### Requirement: Spezies als Daten
Spezies MUST als Zeilen in SPECIES gespeichert werden, eindeutig über die NCBI-Taxonomie-ID. Eine neue Spezies MUST
ohne Schemaänderung hinzugefügt werden können.

#### Scenario: Neue Spezies
- **WHEN** eine Zeile für Hefe (Taxon 559292) in SPECIES eingefügt wird
- **THEN** können sofort Gene, Interaktionen und Orthologe dieser Spezies gespeichert werden

#### Scenario: Doppelte Taxonomie-ID
- **WHEN** eine zweite Spezies mit derselben `ncbi_taxon_id` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

### Requirement: Gene und Aliase
Jedes Gen MUST genau einer Spezies gehören. `is_essential` MUST `Y`, `N` oder leer sein. Ein Alias MUST zu einem
existierenden Gen gehören und einen der Typen ENTREZ, UNIPROT, OMA oder SYNONYM haben. Wird ein Gen gelöscht, MUST
die Datenbank seine Aliase mitlöschen.

#### Scenario: Unbekannter Alias-Typ
- **WHEN** ein Alias mit `alias_type = 'ENSEMBL'` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Ungültige Essentialität
- **WHEN** ein Gen mit `is_essential = 'X'` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Gen löschen
- **WHEN** ein Gen mit Aliasen gelöscht wird
- **THEN** sind auch seine Aliase gelöscht

### Requirement: Interaktionen innerhalb einer Spezies
Eine Interaktion MUST zwei verschiedene Gene derselben Spezies verbinden, die in dieser Spezies existieren. Das Paar
MUST ungerichtet gespeichert werden (`gene_a_id < gene_b_id`). Interaktionsart MUST existieren, Veröffentlichung ist
optional. Eine BioGRID-Interaktions-ID MUST höchstens einmal vorkommen.

#### Scenario: Gene aus verschiedenen Spezies
- **WHEN** eine Interaktion ein menschliches Gen mit einem *E. coli*-Gen verbindet
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Falsche Reihenfolge
- **WHEN** eine Interaktion mit `gene_a_id > gene_b_id` oder `gene_a_id = gene_b_id` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Doppelte BioGRID-ID
- **WHEN** zwei Interaktionen mit derselben `source_record_id` eingefügt werden
- **THEN** weist die Datenbank die zweite Zeile ab

#### Scenario: Ohne Veröffentlichung
- **WHEN** eine Interaktion ohne `publication_id` eingefügt wird
- **THEN** wird sie gespeichert

### Requirement: Interaktionsarten
Eine Interaktionsart MUST über ihren PSI-MI-Code eindeutig sein und mit `counts_as_sl` (`Y`/`N`) festlegen, ob sie als
SL zählt. `score_max` ist optional.

#### Scenario: Ungültiges counts_as_sl
- **WHEN** eine Interaktionsart mit `counts_as_sl = 'J'` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

### Requirement: Orthologe zwischen verschiedenen Spezies
Ein Ortholog-Paar MUST zwei existierende Gene aus zwei verschiedenen Spezies verbinden und MUST nur in einer Richtung
gespeichert werden (`species_id_1 < species_id_2`). Jede Zeile MUST ihre Quelle angeben (`source`: `OMA` oder `NCBI`).
Dasselbe Genpaar MUST pro Quelle höchstens einmal vorkommen; dasselbe Paar aus zwei Quellen ist erlaubt.

#### Scenario: Gleiche Spezies
- **WHEN** ein Ortholog-Paar mit zwei menschlichen Genen eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Spezies passt nicht zum Gen
- **WHEN** ein Ortholog-Paar ein Gen mit einer `species_id` angibt, zu der das Gen nicht gehört
- **THEN** weist die Datenbank die Zeile ab

#### Scenario: Doppeltes Paar
- **WHEN** dasselbe Genpaar mit derselben Quelle ein zweites Mal eingefügt wird
- **THEN** weist die Datenbank die zweite Zeile ab

#### Scenario: Gleiches Paar aus zwei Quellen
- **WHEN** dasselbe Genpaar einmal mit `source = 'OMA'` und einmal mit `source = 'NCBI'` eingefügt wird
- **THEN** werden beide Zeilen gespeichert

#### Scenario: Ohne oder mit unbekannter Quelle
- **WHEN** ein Ortholog-Paar ohne `source` oder mit `source = 'ENSEMBL'` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab

### Requirement: Referenzdaten
Nach dem Setup MUST SPECIES den Menschen (9606), die Ratte (10116) und *E. coli* K-12 (83333) enthalten und
INTERACTION_TYPE die Arten MI:2370 (SL), MI:2369 (synthetic growth defect) und MI:2373 (negativ genetisch,
`score_max = -20`), alle mit `counts_as_sl = 'Y'`.

#### Scenario: Seed nach DDL
- **WHEN** `ddl.sql` und danach `seed.sql` ausgeführt werden
- **THEN** enthält SPECIES genau 3 und INTERACTION_TYPE genau 3 Zeilen mit diesen Werten

### Requirement: Automatische IDs
Die Datenbank MUST für jede Tabelle mit Surrogatschlüssel eine ID vergeben, wenn beim Einfügen keine angegeben wird.

#### Scenario: Einfügen ohne ID
- **WHEN** ein Gen ohne `gene_id` eingefügt wird
- **THEN** bekommt es automatisch eine eindeutige `gene_id`
