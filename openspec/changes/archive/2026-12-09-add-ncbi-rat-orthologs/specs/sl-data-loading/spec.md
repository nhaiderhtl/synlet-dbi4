# Spec Delta

## MODIFIED Requirements

### Requirement: Symbole, Synonyme und Essentialität
Menschliche Gene MUST ihr offizielles Symbol und ihre Synonyme aus BioGRID tragen (Synonyme als Alias `SYNONYM`), auch
wenn sie in keiner SL-Interaktion vorkommen. Ratten-Gene mit Entrez-ID MUST ihr Symbol und ihre Synonyme aus der
NCBI-Gendatei der Ratte (`Rattus_norvegicus.gene_info`) tragen. `is_essential` MUST für menschliche Gene aus der
Essentialitätsliste gesetzt werden (`Essential` → `Y`, `Non-essential` → `N`, sonst leer). Ratte und *E. coli* bleiben
ohne Essentialität. Ein Gen ohne bekanntes Symbol MUST trotzdem ein nicht leeres Symbol bekommen (Ersatzwert aus der
Quelle).

#### Scenario: Synonym findet Gen
- **WHEN** nach dem Laden der Alias `H13` für den Menschen gesucht wird
- **THEN** wird das Gen HM13 gefunden

#### Scenario: Essentialität gesetzt
- **WHEN** die menschlichen Gene nach `is_essential` gezählt werden
- **THEN** haben rund 1.500 Gene `Y` und rund 17.000 Gene `N`

#### Scenario: Ratten-Symbol aus NCBI
- **WHEN** das Ratten-Gen mit Entrez-ID 24525 bzw. 29261 gesucht wird
- **THEN** heißt es `Kras` bzw. `Tyms`

#### Scenario: Ratten-Symbole lesbar
- **WHEN** die Ratten-Gene mit Entrez-ID gezählt werden, deren Symbol nur eine UniProt- oder Ensembl-ID ist
- **THEN** sind es weniger als 1 %

### Requirement: Orthologe aus OMA
Die OMA-Paare Mensch ↔ Ratte (über Entrez) und Mensch ↔ *E. coli* (über UniProt-Name → UniProt-Accession) MUST als
ORTHOLOGY mit `source = 'OMA'` geladen werden, ohne Duplikate. OMA-Zeilen ohne auflösbare ID auf einer Seite MUST
übersprungen und am Ende gezählt ausgegeben werden; ein Ratten-Gen ohne Entrez-ID gilt über seine OMA-ID als
auflösbar. Hat NCBI für ein menschliches Gen ein Ratten-Ortholog, MUST eine OMA-Zeile dieses Gens, deren Ratten-Seite
keine Entrez-ID hat, übersprungen werden (sonst stünde dasselbe Ratten-Gen zweimal in GENE). Gene, die nur in OMA
vorkommen, MUST dafür angelegt werden.

#### Scenario: Mapping-Bilanz
- **WHEN** gezählt wird, wie viele der 1.954 menschlichen SL-Gene (MI:2370) ein Ortholog in Ratte bzw. *E. coli*
  haben (aus allen Quellen)
- **THEN** sind es rund 1.850 bzw. rund 65

#### Scenario: E. coli-Gene mit menschlichem Ortholog
- **WHEN** die *E. coli*-Gene mit mindestens einem menschlichen Ortholog gezählt werden
- **THEN** sind es rund 460

#### Scenario: Keine doppelten Ratten-Gene über die OMA-ID
- **WHEN** ein menschliches Gen ein NCBI-Ratten-Ortholog hat
- **THEN** hat es kein zusätzliches Ratten-Ortholog, das nur über eine OMA-ID geführt wird

#### Scenario: Übersprungene Zeilen
- **WHEN** das Laden endet
- **THEN** gibt es pro Quelldatei aus, wie viele Zeilen geladen und wie viele aus welchem Grund übersprungen wurden

## ADDED Requirements

### Requirement: Ratten-Orthologe aus NCBI
Die NCBI-Ortholog-Paare Mensch ↔ Ratte (Entrez ↔ Entrez) MUST als ORTHOLOGY mit `source = 'NCBI'` geladen werden.
Gene, die nur in NCBI vorkommen, MUST angelegt werden. Ist ein Paar auch in OMA enthalten, MUST es zwei Zeilen geben
(je Quelle eine).

#### Scenario: Ortholog, das in OMA fehlt
- **WHEN** nach dem Ratten-Ortholog von KRAS (Entrez 3845) gesucht wird
- **THEN** gibt es genau eines, `Kras` (Entrez 24525), mit Quelle NCBI

#### Scenario: Ortholog, das OMA wegen der Isoform verliert
- **WHEN** nach dem Ratten-Ortholog von CSK (Entrez 1445) gesucht wird
- **THEN** gibt es `Csk` (Entrez 315707)

#### Scenario: Paare mit beiden Genen abbildbar
- **WHEN** die menschlichen SL-Paare (MI:2370) gezählt werden, bei denen beide Gene ein Ratten-Ortholog haben
- **THEN** sind es rund 2.100 (heute 573)
