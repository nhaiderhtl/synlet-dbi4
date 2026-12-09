# Spec Delta

## MODIFIED Requirements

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

#### Scenario: Doppeltes Paar aus derselben Quelle
- **WHEN** dasselbe Genpaar mit derselben Quelle ein zweites Mal eingefügt wird
- **THEN** weist die Datenbank die zweite Zeile ab

#### Scenario: Gleiches Paar aus zwei Quellen
- **WHEN** dasselbe Genpaar einmal mit `source = 'OMA'` und einmal mit `source = 'NCBI'` eingefügt wird
- **THEN** werden beide Zeilen gespeichert

#### Scenario: Ohne oder mit unbekannter Quelle
- **WHEN** ein Ortholog-Paar ohne `source` oder mit `source = 'ENSEMBL'` eingefügt wird
- **THEN** weist die Datenbank die Zeile ab
