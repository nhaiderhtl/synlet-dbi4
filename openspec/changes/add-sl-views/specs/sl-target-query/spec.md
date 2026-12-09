# Spec Delta

## Purpose

Abfragen über die geladenen SL-Daten: Gene unter jedem Namen finden, SL-Paare jeder Spezies über Orthologe auf den
Menschen abbilden und für ein mutiertes menschliches Gen die möglichen SL-Partner mit Wahrscheinlichkeit liefern.

## ADDED Requirements

### Requirement: Gen unter jedem Namen finden
`v_gene_lookup` MUST jedes Gen unter seinem Symbol und unter jedem seiner Aliase liefern, mit `gene_id`,
`ncbi_taxon_id`, `name` und der Art des Namens. Ein Name, der zu mehreren Genen gehört, MUST alle diese Gene liefern.

#### Scenario: Altes Symbol
- **WHEN** in `v_gene_lookup` nach `name = 'H13'` und `ncbi_taxon_id = 9606` gesucht wird
- **THEN** ist HM13 unter den Treffern (und DFFA, das `H13` ebenfalls als Synonym führt)

#### Scenario: Externe ID
- **WHEN** nach `name = '7298'` (Entrez) gesucht wird
- **THEN** ist das menschliche Gen TYMS unter den Treffern

### Requirement: Orthologe in beiden Richtungen
`v_orthology` MUST jedes Ortholog-Paar in beiden Richtungen liefern (`gene_id` → `ortholog_gene_id`), jeweils mit
beiden Spezies und dem Ortholog-Typ aus Sicht von `gene_id`.

#### Scenario: Von beiden Seiten
- **WHEN** nach den Orthologen von TYMS (Mensch) und von thyA (*E. coli*) gefragt wird
- **THEN** liefert die View thyA für TYMS und TYMS für thyA

#### Scenario: Typ aus Sicht des Gens
- **WHEN** ein Paar mit Typ `1:n` gespeichert ist (TALDO1 ↔ talB)
- **THEN** hat die Zeile TALDO1 → talB den Typ `1:n` und die Zeile talB → TALDO1 den Typ `m:1`

### Requirement: SL-Paare je Spezies
`v_sl_pair` MUST jedes Genpaar einer Spezies genau einmal liefern, für das mindestens eine Interaktion einer Art mit
`counts_as_sl = 'Y'` existiert, deren Score `score_max` nicht überschreitet (`score_max` leer oder
`score <= score_max`). Dazu MUST die Anzahl solcher Messungen geliefert werden.

#### Scenario: Score-Grenze
- **WHEN** ein *E. coli*-Paar nur Messungen der Art MI:2373 mit Score −5 hat
- **THEN** steht es nicht in `v_sl_pair`

#### Scenario: Ohne Score bei Grenze
- **WHEN** eine Messung der Art MI:2373 keinen Score hat
- **THEN** zählt sie nicht als SL

#### Scenario: Mehrere Messungen
- **WHEN** ein menschliches Paar zweimal als MI:2370 gemessen wurde
- **THEN** steht es einmal in `v_sl_pair` mit 2 Messungen

### Requirement: Stütze menschlicher Paare
`v_sl_support` MUST für jedes menschliche Genpaar (A, B mit A ≠ B, ungerichtet) und jede Spezies S eine Zeile liefern,
wenn S das Paar stützt: S ist der Mensch und (A, B) ist ein SL-Paar, oder S hat ein SL-Paar (a, b), bei dem a ein
Ortholog von A und b ein Ortholog von B ist (in einer der beiden Zuordnungen).

#### Scenario: Direkt beim Menschen
- **WHEN** BRCA1–PARP1 beim Menschen als MI:2370 belegt ist
- **THEN** gibt es eine Zeile für dieses Paar mit der Spezies Mensch und `support_1to1 = 'Y'`

#### Scenario: Über E. coli
- **WHEN** galK–dauA in *E. coli* SL ist und galK ↔ GALK1, dauA ↔ SLC26A11 `1:1`-Orthologe sind
- **THEN** gibt es eine Zeile für GALK1–SLC26A11 mit der Spezies *E. coli* und `support_1to1 = 'Y'`

#### Scenario: Paraloge fallen auf ein Gen
- **WHEN** beide Gene eines *E. coli*-SL-Paars nur Orthologe desselben menschlichen Gens haben
- **THEN** entsteht daraus keine Zeile (ein Gen ist kein Paar)

### Requirement: Kennzahlen der Stütze
Jede Zeile von `v_sl_support` MUST `n_mappings` (Anzahl Kombinationen aus Quell-Paar und Ortholog-Weg), `n_evidence`
(Messungen der Quell-Paare) und `support_1to1` enthalten: `Y`, wenn mindestens ein Weg auf beiden Seiten nur über
`1:1`-Orthologe führt, beim Menschen immer `Y`, sonst `N`. Diese Werte MUST NOT beeinflussen, ob die Spezies das Paar
stützt.

#### Scenario: Nur über m:n
- **WHEN** eine Spezies ein Paar nur über Orthologe vom Typ `m:n` stützt
- **THEN** hat die Zeile `support_1to1 = 'N'` und zählt trotzdem als Stütze

#### Scenario: Mehrere Wege
- **WHEN** ein *E. coli*-Paar über zwei verschiedene menschliche Orthologe von a auf dasselbe Paar (A, B) führt
- **THEN** hat die Zeile `n_mappings = 2`

### Requirement: SL-Partner mit Wahrscheinlichkeit
`v_sl_target` MUST jedes gestützte menschliche Paar in beiden Richtungen liefern (`query_gene_id` → `target_gene_id`),
mit `probability` = Anzahl stützender Spezies / Anzahl Zeilen in SPECIES, `n_support_species`, `support_species`
(Namen, nach `species_id` sortiert), `n_support_1to1`, `n_mappings`, `n_evidence` und `target_essential`.

#### Scenario: Bekanntes Paar
- **WHEN** die SL-Partner von BRCA1 abgefragt werden
- **THEN** ist PARP1 dabei, mit `support_species = 'Mensch'`, `n_support_species = 1` und `probability` = 1/3

#### Scenario: Beide Richtungen
- **WHEN** die SL-Partner von PARP1 abgefragt werden
- **THEN** ist BRCA1 dabei, mit denselben Werten

#### Scenario: Neue Spezies ändert den Nenner
- **WHEN** eine vierte Spezies in SPECIES eingefügt wird
- **THEN** sinkt die `probability` eines nur vom Menschen gestützten Paars auf 1/4, ohne Änderung an den Views

#### Scenario: Zwei Spezies
- **WHEN** ein Paar beim Menschen SL ist und zusätzlich über *E. coli*-Orthologe gestützt wird
- **THEN** ist `probability` = 2/3 und `support_species = 'Mensch, E. coli'`

#### Scenario: Essentielles Zielgen
- **WHEN** das Zielgen `is_essential = 'Y'` hat
- **THEN** ist `target_essential = 'Y'`, die `probability` bleibt unverändert

#### Scenario: Gen ohne Treffer
- **WHEN** die SL-Partner von HM13 abgefragt werden (nur Ratten-Ortholog, Ratte ohne SL-Daten)
- **THEN** liefert die Abfrage keine Zeile und keinen Fehler

### Requirement: Eine Abfrage vom Namen zur Liste
Die SL-Partner eines Gens MUST mit einer einzigen Abfrage aus Name und Taxon gefunden werden können, auch wenn der Name
zu mehreren Genen gehört, und auf den geladenen Daten in wenigen Sekunden antworten.

#### Scenario: Abfrage aus der README
- **WHEN** die Beispielabfrage aus `README.md` mit `'BRCA1'` und 9606 läuft
- **THEN** liefert sie die SL-Partner sortiert nach `probability`, ohne Fehler, in unter 5 Sekunden
