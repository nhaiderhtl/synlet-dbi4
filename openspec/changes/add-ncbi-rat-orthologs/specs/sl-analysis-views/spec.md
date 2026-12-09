# Spec Delta

## MODIFIED Requirements

### Requirement: Orthologe in beiden Richtungen
`v_orthology` MUST jedes Ortholog-Paar genau einmal pro Richtung liefern (`gene_id`, `species_id`, `ortholog_gene_id`,
`ortholog_species_id`), auch wenn es aus mehreren Quellen stammt, dazu die Quellen (`sources`, kommagetrennt, z.B.
`NCBI, OMA`) und die Anzahl verschiedener Orthologe des Gens in der Zielspezies (`n_orthologs`), damit 1:1 von 1:n
unterscheidbar ist.

#### Scenario: Beide Richtungen
- **WHEN** nach den Orthologen von TYMS (Mensch) und von thyA (*E. coli*) gesucht wird
- **THEN** liefert die View jeweils das andere Gen

#### Scenario: Paar aus zwei Quellen
- **WHEN** ein Ratten-Ortholog in OMA und NCBI steht (z.B. TYMS ↔ Tyms)
- **THEN** liefert die View eine Zeile pro Richtung mit `sources = 'NCBI, OMA'` und `n_orthologs = 1`
