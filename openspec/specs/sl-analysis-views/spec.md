# sl-analysis-views Specification

## Purpose
Views und Insight-Abfragen beantworten auf den geladenen Daten, welche SL-Paare anderer Spezies auf menschliche Gene
abbilden und welche SL-Partner ein mutiertes menschliches Gen mit welcher Wahrscheinlichkeit hat.

## Requirements

### Requirement: Gen-Suche über Namen
`v_gene_lookup` MUST für jedes Gen eine Zeile pro Namen liefern (Symbol und jeder Alias), mit `gene_id`,
`ncbi_taxon_id` und `name`. Die Suche MUST unabhängig von Groß-/Kleinschreibung möglich sein.

#### Scenario: Suche nach Synonym
- **WHEN** in `v_gene_lookup` nach `name = 'H13'` und `ncbi_taxon_id = 9606` gesucht wird
- **THEN** wird genau die `gene_id` von HM13 geliefert

#### Scenario: Suche nach Entrez-ID
- **WHEN** nach `name = '7298'` und `ncbi_taxon_id = 9606` gesucht wird
- **THEN** wird TYMS geliefert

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

### Requirement: SL-Paare pro Spezies
`v_sl_pair` MUST pro Spezies jedes ungerichtete Paar genau einmal liefern, das mindestens eine Interaktion mit
`counts_as_sl = 'Y'` und (`score_max IS NULL` oder `score <= score_max`) hat, mit der Anzahl solcher Interaktionen,
der Anzahl verschiedener Veröffentlichungen und dem stärksten Score.

#### Scenario: E. coli nur bis Score −20
- **WHEN** ein *E. coli*-Paar nur Messungen mit Score über −20 hat
- **THEN** erscheint es nicht in `v_sl_pair`

#### Scenario: Mehrfach gemessenes Paar
- **WHEN** ein menschliches Paar in drei Interaktionen vorkommt
- **THEN** erscheint es einmal, mit `n_interactions = 3`

### Requirement: Stützende Spezies pro menschlichem Paar
`v_sl_support` MUST für jedes menschliche Genpaar und jede Spezies, die es stützt, eine Zeile liefern. Der Mensch
stützt ein Paar, wenn es in `v_sl_pair` steht. Eine andere Spezies stützt das menschliche Paar (A, B), wenn sie ein
SL-Paar (a, b) hat mit a Ortholog von A und b Ortholog von B (oder gekreuzt). Die Zeile MUST die Anzahl dieser
Kombinationen (`n_mappings`) enthalten. Paare aus zwei gleichen menschlichen Genen MUST ausgeschlossen sein.

#### Scenario: Gestützt nur aus E. coli
- **WHEN** ein *E. coli*-SL-Paar auf ein menschliches Paar abbildet, das beim Menschen nicht als SL bekannt ist
- **THEN** liefert `v_sl_support` für dieses Paar genau eine Zeile mit der Spezies *E. coli*

#### Scenario: Anzahl abgebildeter Paare
- **WHEN** die menschlichen Paare gezählt werden, die von *E. coli* gestützt werden
- **THEN** sind es rund 1.430

### Requirement: SL-Partner eines mutierten Gens
`v_sl_target` MUST jedes gestützte menschliche Paar in beiden Richtungen liefern (`query_gene_id` → `target_gene_id`)
mit `target_symbol`, `n_support_species`, `support_species` (Namen, kommagetrennt), `probability`
(= stützende Spezies / Anzahl Zeilen in SPECIES), `n_mappings` und `target_essential`. Essentialität MUST nur
angezeigt werden und darf die Wahrscheinlichkeit nicht ändern.

#### Scenario: Bekanntes Paar
- **WHEN** die SL-Partner von BRCA1 abgefragt werden
- **THEN** ist PARP1 dabei, mit `support_species` = Mensch und `probability` = 1/3

#### Scenario: Wahrscheinlichkeit folgt der Spezies-Tabelle
- **WHEN** eine vierte Spezies in SPECIES eingefügt wird
- **THEN** sinkt jede `probability` entsprechend, ohne dass eine View geändert wird

### Requirement: Funktion für ein mutiertes Gen
Die Datenbank MUST eine Funktion `get_sl_partners(gene_name)` bereitstellen, die in SQL als Tabelle abfragbar ist
(`SELECT * FROM TABLE(get_sl_partners('BRCA1'))`). Sie MUST den Namen über `v_gene_lookup` beim Menschen auflösen
(Symbol, Synonym, Entrez- oder UniProt-ID, Groß-/Kleinschreibung egal) und pro SL-Partner eine Zeile mit
`query_symbol`, `target_symbol`, `probability`, `n_support_species`, `support_species`, `n_mappings`,
`n_publications` und `target_essential` liefern, sortiert wie in den Insight-Abfragen. Passt der Name auf mehrere
Gene, MUST sie die Partner aller passenden Gene liefern (unterscheidbar über `query_symbol`). Ein unbekannter Name
MUST mit einer verständlichen Fehlermeldung abgewiesen werden.

#### Scenario: Gen mit bekanntem Partner
- **WHEN** `get_sl_partners('BRCA1')` abgefragt wird
- **THEN** ist eine Zeile mit `target_symbol = 'PARP1'` dabei

#### Scenario: Suche über Synonym
- **WHEN** `get_sl_partners('h13')` abgefragt wird
- **THEN** ist `query_symbol` in jeder Zeile `HM13` (oder die Abfrage liefert keine Zeile, weil HM13 keine Partner hat)

#### Scenario: Unbekanntes Gen
- **WHEN** `get_sl_partners('GIBTESNICHT')` abgefragt wird
- **THEN** bricht die Abfrage mit einem Fehler ab, der den gesuchten Namen nennt

### Requirement: Insight-Abfragen
`queries.sql` MUST kommentierte, einzeln ausführbare Abfragen enthalten für:

1. Überblick pro Spezies: Gene, Interaktionen, SL-Paare, Gene mit menschlichem Ortholog.
2. Mapping-Bilanz: menschliche SL-Gene mit Ortholog in Ratte / *E. coli*; SL-Paare, bei denen beide Gene ein
   Ortholog haben.
3. *E. coli* → Mensch: menschliche Paare, die nur von *E. coli* gestützt werden (neue Hypothesen), sortiert nach
   Score und `n_mappings`, mit Essentialität.
4. Konserviert: menschliche SL-Paare, die zusätzlich von einer anderen Spezies gestützt werden, und pro menschlichem
   SL-Paar der *E. coli*-Status (`SL`, `gemessen, nicht SL`, `nicht gemessen`, `kein Ortholog`).
5. Ratte testbar: menschliche SL-Paare, bei denen beide Gene genau ein Ratten-Ortholog haben.
6. Gen → SL-Partner über `get_sl_partners` (Beispiele BRCA1, KRAS, H13), sortiert nach `probability`, dann Anzahl
   Veröffentlichungen, dann `n_mappings`.
7. Plausibilität: BRCA1–PARP1, BRCA2–PARP1, SMARCA4–SMARCA2 sind vorhanden.
8. Belegkette eines Paars: stützende Spezies → Ortholog → Interaktion → Veröffentlichung.

#### Scenario: Abfragen laufen
- **WHEN** jede Abfrage aus `queries.sql` nach dem Laden einzeln ausgeführt wird
- **THEN** läuft sie ohne Fehler und Abfrage 7 liefert alle drei Paare

#### Scenario: E. coli-Status menschlicher Paare
- **WHEN** Abfrage 4 für alle menschlichen SL-Paare ausgeführt wird
- **THEN** hat jedes Paar genau einen der vier Status
