# Datenmodell (Oracle SQL): Synthetische Letalität über Spezies hinweg

## Ziel

**Eingabe:** ein im Tumor mutiertes menschliches Gen, z.B. `H13`.
**Ausgabe:** eine Liste menschlicher Gene, die man zusätzlich ausschalten könnte (SL-Partner), jeweils mit
**Wahrscheinlichkeit**. Diese kommt aus direkten SL-Belegen beim Menschen und aus Belegen anderer Spezies, die über
Orthologe übertragen werden.

```sql
SELECT target_symbol, probability, target_essential, n_support_species
FROM   v_sl_target
WHERE  query_gene_id = (SELECT gene_id FROM v_gene_lookup WHERE name = 'H13' AND ncbi_taxon_id = 9606)
ORDER  BY probability DESC;
```

## Designprinzipien

1. **Jede Spezies ist möglich, keine ist fest eingebaut.** Spezies sind Datenzeilen. Eine neue Spezies (z.B. Hefe)
   braucht nur `INSERT`s, keine Änderung am Schema. **Geladen** werden nur Mensch, Ratte und *E. coli* K-12.
2. **Gene werden über interne IDs geführt.** Externe IDs und Synonyme stehen in `GENE_ALIAS`. So klappt der Abgleich
   über Entrez, UniProt und OMA, und `H13` findet `HM13`.
3. **Gespeichert werden nur die Rohdaten, das Ergebnis berechnen Views.** Die Wahrscheinlichkeit ist damit immer
   aktuell und Schritt für Schritt nachvollziehbar.
4. **So wenig Tabellen wie möglich:** 7 Tabellen, 3. Normalform, Integrität rein über Constraints (keine Trigger).

## ERD

Als PlantUML: [`ERD.puml`](ERD.puml) (gleicher Inhalt, mit Datentypen und Constraints in den Tabellen).

```mermaid
erDiagram
    SPECIES ||--o{ GENE : "besitzt"
    GENE ||--o{ GENE_ALIAS : "auch bekannt als"
    SPECIES ||--o{ INTERACTION : "gemessen in"
    GENE ||--o{ INTERACTION : "Gen A"
    GENE ||--o{ INTERACTION : "Gen B"
    INTERACTION_TYPE ||--o{ INTERACTION : "Art"
    PUBLICATION |o--o{ INTERACTION : "veröffentlicht in"
    GENE ||--o{ ORTHOLOGY : "Gen 1"
    GENE ||--o{ ORTHOLOGY : "Gen 2"

    SPECIES {
        NUMBER species_id PK
        NUMBER ncbi_taxon_id UK "9606, 10116, 83333"
        VARCHAR2 scientific_name
        VARCHAR2 common_name "Mensch, Ratte"
        NUMBER transfer_weight "0 bis 1, wie stark zählt die Spezies für den Menschen"
    }
    GENE {
        NUMBER gene_id PK
        NUMBER species_id FK "UK(gene_id, species_id)"
        VARCHAR2 symbol "TYMS, thyA"
        VARCHAR2 full_name
        CHAR is_essential "Y, N oder NULL"
    }
    GENE_ALIAS {
        NUMBER gene_id PK, FK
        VARCHAR2 alias_type PK "ENTREZ, UNIPROT, OMA, SYNONYM"
        VARCHAR2 value PK "7298, P0A884, H13"
    }
    INTERACTION_TYPE {
        NUMBER type_id PK
        VARCHAR2 psi_mi_code UK "MI:2370, MI:2373"
        VARCHAR2 name
        NUMBER weight "0 bis unter 1"
        NUMBER score_max "zählt nur bis zu diesem Score"
    }
    PUBLICATION {
        NUMBER publication_id PK
        NUMBER pubmed_id UK
        VARCHAR2 first_author
        NUMBER pub_year
    }
    INTERACTION {
        NUMBER interaction_id PK
        NUMBER species_id FK
        NUMBER gene_a_id FK "CHECK gene_a_id kleiner gene_b_id"
        NUMBER gene_b_id FK
        NUMBER type_id FK
        NUMBER publication_id FK
        VARCHAR2 source_record_id UK "BioGRID Interaction ID"
        VARCHAR2 throughput "HTP, LTP"
        NUMBER score
        VARCHAR2 cell_line "HeLa, T47D oder NULL"
    }
    ORTHOLOGY {
        NUMBER orthology_id PK
        NUMBER gene_id_1 FK
        NUMBER species_id_1 FK "CHECK species_id_1 kleiner species_id_2"
        NUMBER gene_id_2 FK
        NUMBER species_id_2 FK
    }
```

## Tabellen

| Tabelle | Eine Zeile ist … | Wichtig |
|---|---|---|
| `SPECIES` | eine Spezies (NCBI-Taxonomie) | `transfer_weight`: Mensch 1, Ratte hoch, *E. coli* niedrig |
| `GENE` | ein Gen einer Spezies | `is_essential`: allein lebenswichtig? (`NULL` = unbekannt) |
| `GENE_ALIAS` | ein anderer Name / eine externe ID eines Gens | Entrez, UniProt, OMA-ID, Synonym |
| `INTERACTION_TYPE` | eine Interaktionsart (PSI-MI) | `weight` = wie stark eine Messung zählt; `0` = zählt nicht (z.B. physikalisch) |
| `PUBLICATION` | eine Veröffentlichung | wird von vielen Interaktionen geteilt |
| `INTERACTION` | eine Messung zwischen zwei Genen derselben Spezies | ein Paar kann mehrere Messungen haben |
| `ORTHOLOGY` | ein Ortholog-Paar zwischen zwei Spezies | Grundlage für die Anzahl der Mappings |

### Constraints

- `GENE` hat zusätzlich `UNIQUE (gene_id, species_id)`. `INTERACTION` und `ORTHOLOGY` verweisen über
  **zusammengesetzte Fremdschlüssel** `(gene_id, species_id)` darauf. Bei einer Interaktion stammen so beide Gene
  garantiert aus derselben Spezies, bei Orthologen werden die Spezies korrekt mitgeführt.
- `INTERACTION`: `CHECK (gene_a_id < gene_b_id)` macht Paare ungerichtet (A–B = B–A).
- `ORTHOLOGY`: `CHECK (species_id_1 < species_id_2)` heißt immer zwei **verschiedene** Spezies, nur in einer Richtung
  gespeichert. `UNIQUE (gene_id_1, gene_id_2)` verhindert Duplikate.
- `INTERACTION_TYPE.weight < 1`, damit `LN(1 − weight)` in den Views definiert bleibt (siehe unten).
- Beim Laden der *E. coli*-Daten (Stamm W3110) läuft der Abgleich mit OMA (Stamm MG1655) über die UniProt-ID. In der
  Datenbank ist *E. coli* K-12 deshalb eine einzige Spezies.

## Views

| View | Liefert |
|---|---|
| `v_gene_lookup` | `(gene_id, ncbi_taxon_id, name)`: Symbol und alle Aliase, für die Suche nach `H13` |
| `v_ortholog_weight` | Orthologe in **beiden Richtungen**, mit Anzahl der Mappings, Typ (1:1 … m:n) und `mapping_weight` |
| `v_pair_evidence` | pro Genpaar einer Spezies die Beleg-Stärke `p` aus allen zählenden Messungen |
| `v_sl_support` | jeder Beitrag zu einem **menschlichen** Paar: direkt beim Menschen oder übertragen aus Spezies S |
| `v_sl_target` | pro mutiertem Gen die SL-Partner mit `probability`, `target_essential`, `n_support_species` |

## Wie die Anzahl der Mappings eingeht

Ein Ortholog ist umso verlässlicher, je eindeutiger es ist. `v_ortholog_weight` zählt per
`COUNT(*) OVER (PARTITION BY …)`:

```
mapping_weight(g → G) = 1 / ( Anzahl menschlicher Orthologe von g  ×  Anzahl S-Orthologe von G )
```

| Typ (berechnet) | Beispiel | Gewicht |
|---|---|---|
| `1:1` | *thyA* ↔ *TYMS* | 1 |
| `1:n` | 1 *E. coli*-Gen ↔ 3 menschliche Kopien | 1/3 |
| `m:n` | 2 ↔ 3 | 1/6 |

Für ein Paar zählen beide Gene: `mapping_weight(a → A) × mapping_weight(b → B)`. Den Typ (`1:1` …) speichern wir nicht,
weil er sich aus denselben Anzahlen ergibt.
Stützen **mehrere Spezies** dasselbe menschliche Paar, kommt pro Spezies ein Beitrag dazu, und `n_support_species`
zählt sie.

## Wie die Wahrscheinlichkeit entsteht

1. **Beleg-Stärke eines Paares** (`v_pair_evidence`): Es zählen die Messungen mit `weight > 0` und
   (`score_max IS NULL` oder `score <= score_max`). Kombiniert wird mit `p = 1 − Π (1 − weight)`: Jede weitere Messung
   erhöht `p`, aber nie über 1.
2. **Beitrag zum menschlichen Paar** (`v_sl_support`):
   `contribution = p × mapping_weight(a → A) × mapping_weight(b → B) × transfer_weight(S)`.
   Für direkte menschliche Belege sind alle Gewichte 1.
3. **Gesamt** (`v_sl_target`): `probability = 1 − Π (1 − contribution)`.

Oracle hat kein `PRODUCT()` als Aggregat, deshalb rechnet man `Π (1 − x)` als `EXP(SUM(LN(1 − x)))`.

**Beispiel:** Ein menschliches Paar ist einmal als SL gemessen (`weight = 0.6`). Dazu kommt ein *E. coli*-Paar mit
Score ≤ −20 (`weight = 0.7`), beide Gene 1:1, `transfer_weight(E. coli) = 0.3`. Dann ist
`contribution = 0.7 × 1 × 1 × 0.3 = 0.21` und `probability = 1 − (1 − 0.6)(1 − 0.21) = 0.68`.

Ohne Kalibrierung ist das ein **Score zwischen 0 und 1**, keine gemessene Wahrscheinlichkeit. Kalibrieren kann man ihn
mit bekannten Paaren (*BRCA1/2–PARP1*, *SMARCA4–SMARCA2*). Ist das Zielgen essentiell, wird das **angezeigt**
(`target_essential`), aber nicht eingerechnet. Die Essentialitätsliste stammt aus Krebszelllinien (siehe
`ARBEITSABLAUF.md`).

## Ablauf der Abfrage „mutiertes Gen → SL-Partner“

1. `v_gene_lookup` löst `H13` zur `gene_id` von **HM13** (Mensch) auf.
2. `v_sl_target` entfaltet jedes menschliche Paar in beide Richtungen (`query_gene` → `target_gene`).
3. Filtern auf das mutierte Gen, sortieren nach `probability`.
4. Begründung pro Treffer: `v_sl_support` zeigt jeden Beitrag (Spezies, Quell-Paar, Gewichte), und von dort geht es zu
   `INTERACTION` und `PUBLICATION`.

Für HM13 gibt es in BioGRID **keinen** SL-Eintrag. Treffer kämen also nur über Orthologe aus anderen Spezies zustande.

## Was geladen wird

| | Modell erlaubt | Geladen |
|---|---|---|
| Spezies | beliebig viele | Mensch 9606, Ratte 10116, *E. coli* K-12 83333 |
| Interaktionen | alle Arten | Mensch: SL (MI:2370); *E. coli*: negativ genetisch (MI:2373). Die Ratte hat keine SL-Daten |
| Orthologie | jedes Spezies-Paar | OMA Mensch ↔ Ratte, Mensch ↔ *E. coli* |
| Essentialität | pro Gen | Mensch (`G-HumanEssential`) |

## Bewusst weggelassen (später nachrüstbar, ohne Bestehendes umzubauen)

- Gespeicherte Rechenläufe mit Historie: Die Views rechnen jedes Mal neu.
- Gewichte nach Durchsatz (HTP/LTP): `throughput` wird gespeichert, zählt aber noch nicht.
- Essentialität pro Zelllinie (DepMap), Zelllinien als eigene Tabelle.
- Bakterienstämme als eigene Spezies: Sie werden beim Laden zusammengeführt.
- Herkunft/Version jeder Zeile: Die Datenversionen stehen in `install.sh` bzw. in der README.

## Offene Entscheidungen

- **Startwerte:**
  - `INTERACTION_TYPE.weight`: SL (MI:2370) 0.6, negativ genetisch (MI:2373) 0.7 mit `score_max = −20`, alle anderen 0.
  - `SPECIES.transfer_weight`: Mensch 1, Ratte 0.9, *E. coli* 0.3.
- `score_max` gilt pro Interaktionsart für **alle** Spezies. Die Score-Skalen unterscheiden sich aber zwischen Studien.
  Menschliche negative genetische Interaktionen (MI:2373) werden deshalb vorerst nicht geladen.
- Die Ratte hat keine SL-Daten und liefert vorerst nur Orthologe. Belege würden sofort zählen, sobald welche geladen
  werden.
