# sl-data-loading Specification

## Purpose
Das Laden bringt die Rohdaten aus `install.sh` (BioGRID, OMA, UniProt-Brücke, Essentialität) für Mensch, Ratte und
*E. coli* K-12 in das Oracle-Schema, sodass jedes Gen über IDs abgeglichen ist und die Views darauf rechnen können.

## Requirements

### Requirement: Wiederholbares Laden
Das Laden MUST in einem Schema, auf dem `ddl.sql` und `seed.sql` gelaufen sind, ohne Fehler durchlaufen. Ein zweiter
Lauf MUST denselben Datenstand ergeben wie der erste. Die Referenzdaten aus `seed.sql` (SPECIES, INTERACTION_TYPE)
MUST dabei unverändert bleiben.

#### Scenario: Erster Lauf
- **WHEN** das Laden nach `ddl.sql` und `seed.sql` ausgeführt wird
- **THEN** enthalten GENE, GENE_ALIAS, PUBLICATION, INTERACTION und ORTHOLOGY Zeilen und es tritt kein Fehler auf

#### Scenario: Zweiter Lauf
- **WHEN** das Laden ein zweites Mal ausgeführt wird
- **THEN** haben alle Tabellen dieselben Zeilenzahlen wie nach dem ersten Lauf und SPECIES und INTERACTION_TYPE sind
  unverändert

#### Scenario: Rohdaten fehlen
- **WHEN** eine benötigte Rohdatei nicht vorhanden ist
- **THEN** bricht das Laden vor dem ersten Schreibzugriff ab und nennt die fehlende Datei und `./install.sh`

### Requirement: Gene über IDs
Jedes Gen MUST über eine externe ID eindeutig sein: Mensch und Ratte über die Entrez-ID, *E. coli* über die
UniProt-Accession. Ratten-Gene, die in OMA keine Entrez-ID haben, MUST über ihre OMA-ID geführt werden (die Ratte hat
keine Interaktionen, ihre Gene werden nie mit BioGRID abgeglichen). Diese ID MUST als Alias (`ENTREZ`, `UNIPROT` bzw.
`OMA`) gespeichert sein. *E. coli*-Daten der Stämme
W3110 (BioGRID) und MG1655 (OMA) MUST derselben Spezies 83333 und, bei gleicher UniProt-Accession, demselben Gen
zugeordnet werden.

#### Scenario: Keine doppelten Gene
- **WHEN** nach dem Laden nach Genen gesucht wird, die innerhalb einer Spezies dieselbe Entrez-ID bzw.
  UniProt-Accession haben
- **THEN** gibt es keine

#### Scenario: Stammübergreifender Abgleich
- **WHEN** das *E. coli*-Gen thyA (UniProt P0A884) gesucht wird
- **THEN** gibt es genau ein Gen, und an ihm hängen sowohl die BioGRID-Interaktionen als auch das OMA-Ortholog TYMS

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

### Requirement: Geladene Interaktionen
Es MUST jede Interaktion aus der SL-Datei und den Organismus-Dateien (Mensch, Ratte, *E. coli*) geladen werden, bei
der beide Gene aus derselben geladenen Spezies stammen und deren Interaktionsart in INTERACTION_TYPE steht. Welche
Arten das sind, MUST allein der Seed bestimmen, nicht `load.py`; die Zeilen der SL-Datei gelten als MI:2370.
Interaktionen MUST mit ihrem Score geladen werden, auch oberhalb von `score_max`, damit „gemessen, nicht SL“ von
„nie gemessen“ unterscheidbar bleibt. Steht dieselbe BioGRID-Interaktion in der SL-Datei und in einer
Organismus-Datei, MUST sie einmal gespeichert werden, mit den Angaben der SL-Datei und fehlenden Angaben aus der
Organismus-Datei.

Jedes Paar MUST sortiert (`gene_a_id < gene_b_id`) gespeichert werden; Einträge eines Gens mit sich selbst MUST
übersprungen werden. Die BioGRID-Interaktions-ID MUST als `source_record_id` gespeichert werden. Die Zelllinie MUST
beim Menschen aus der Spalte „Qualifications“ erkannt werden (wie im Notebook), sonst leer.

#### Scenario: Menschliche SL-Paare
- **WHEN** die ungerichteten menschlichen Paare mit Art MI:2370 gezählt werden
- **THEN** sind es 2.216 (± 1 %)

#### Scenario: E. coli gemessen und SL
- **WHEN** die ungerichteten *E. coli*-Paare mit Art MI:2373 gezählt werden, einmal alle und einmal mit Score ≤ −20
- **THEN** sind es rund 94.500 bzw. rund 25.200

#### Scenario: Seed bestimmt die Arten
- **WHEN** der Seed MI:2373 enthält
- **THEN** werden auch die rund 9.400 menschlichen MI:2373-Messungen geladen, und B4GALT1–B4GALT3 (Score −24,6)
  steht in `v_sl_pair`

#### Scenario: Dieselbe Interaktion in SL-Datei und MITAB
- **WHEN** eine MI:2370-Interaktion in der SL-Datei und in der Mensch-Organismusdatei steht
- **THEN** gibt es genau eine INTERACTION-Zeile, mit Durchsatz und Zelllinie aus der SL-Datei

#### Scenario: Bekannte klinische Paare
- **WHEN** nach den menschlichen Paaren BRCA1–PARP1, BRCA2–PARP1 und SMARCA4–SMARCA2 gesucht wird
- **THEN** ist jedes mit mindestens einer Interaktion der Art MI:2370 vorhanden

#### Scenario: Interaktion ohne Ortholog-Bezug
- **WHEN** eine Interaktion Gene enthält, die kein Ortholog haben
- **THEN** wird sie trotzdem geladen

### Requirement: Veröffentlichungen
Jede Interaktion MUST auf ihre Veröffentlichung verweisen, wenn die Quelle eine PubMed-ID angibt. Jede PubMed-ID MUST
genau einmal in PUBLICATION stehen, mit Erstautor und Jahr, soweit die Quelle sie angibt.

#### Scenario: Gemeinsame Veröffentlichung
- **WHEN** mehrere Interaktionen aus derselben Studie geladen werden
- **THEN** verweisen alle auf dieselbe PUBLICATION-Zeile

### Requirement: Orthologe aus OMA
Die OMA-Paare Mensch ↔ Ratte (über Entrez) und Mensch ↔ *E. coli* (über UniProt-Name, Accession, RefSeq oder
Entrez → UniProt-Accession) MUST als ORTHOLOGY mit `source = 'OMA'` geladen werden, ohne Duplikate. Fehlt einem
menschlichen oder Ratten-Protein in OMA die Entrez-ID, MUST seine Canonical ID (UniProt-Accession oder RefSeq, ohne
Version) dem Gen zugeordnet werden, bei dem BioGRID diese ID führt, sofern es genau eines ist. OMA-Zeilen ohne
auflösbare ID auf einer Seite MUST übersprungen und am Ende gezählt ausgegeben werden; ein Ratten-Gen ohne Entrez-ID
gilt über seine OMA-ID als auflösbar. Hat NCBI für ein menschliches Gen ein Ratten-Ortholog, MUST eine OMA-Zeile dieses Gens, deren Ratten-Seite
keine Entrez-ID hat, übersprungen werden (sonst stünde dasselbe Ratten-Gen zweimal in GENE). Gene, die nur in OMA
vorkommen, MUST dafür angelegt werden.

#### Scenario: Mapping-Bilanz
- **WHEN** gezählt wird, wie viele der 1.954 menschlichen SL-Gene (MI:2370) ein Ortholog in Ratte bzw. *E. coli*
  haben (aus allen Quellen)
- **THEN** sind es rund 1.850 bzw. rund 65

#### Scenario: E. coli-Gene mit menschlichem Ortholog
- **WHEN** die *E. coli*-Gene mit mindestens einem menschlichen Ortholog gezählt werden
- **THEN** sind es rund 485

#### Scenario: Menschliches Protein ohne Entrez-ID in OMA
- **WHEN** OMA für HSP90AB1 nur die Isoform `NP_001258899.1` (ohne Entrez-ID) mit `htpG` paart
- **THEN** steht das Paar HSP90AB1 ↔ htpG trotzdem in ORTHOLOGY, weil BioGRID diese RefSeq-ID bei HSP90AB1 führt

#### Scenario: Keine doppelten Ratten-Gene über die OMA-ID
- **WHEN** ein menschliches Gen ein NCBI-Ratten-Ortholog hat
- **THEN** hat es kein zusätzliches Ratten-Ortholog, das nur über eine OMA-ID geführt wird

#### Scenario: Übersprungene Zeilen
- **WHEN** das Laden endet
- **THEN** gibt es pro Quelldatei aus, wie viele Zeilen geladen und wie viele aus welchem Grund übersprungen wurden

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
