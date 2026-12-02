# Datenmodell (Oracle SQL): Synthetische Letalität über Spezies hinweg

## Ziel

**Eingabe:** ein im Tumor mutiertes menschliches Gen, z.B. `H13`.
**Ausgabe:** eine Liste menschlicher Gene, die man zusätzlich ausschalten könnte (SL-Partner), jeweils mit
**Wahrscheinlichkeit**. Die Wahrscheinlichkeit gibt an, **wie viele Spezies** das Paar als SL stützen: Ein Paar, das
beim Menschen **und** in den anderen Spezies SL ist, ist wahrscheinlicher richtig als eines, das nur in einer Spezies
vorkommt.

```sql
SELECT target_symbol, probability, n_support_species, support_species, target_essential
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
   aktuell und nachvollziehbar.
4. **Keine Gewichte.** Die Wahrscheinlichkeit ergibt sich allein daraus, wie viele Spezies auf das menschliche Paar
   abgebildet werden.
5. **So wenig Tabellen wie möglich:** 7 Tabellen, 3. Normalform, Integrität rein über Constraints (keine Trigger).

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
        CHAR counts_as_sl "Y oder N"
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
| `SPECIES` | eine Spezies (NCBI-Taxonomie) | |
| `GENE` | ein Gen einer Spezies | `is_essential`: allein lebenswichtig? (`NULL` = unbekannt) |
| `GENE_ALIAS` | ein anderer Name / eine externe ID eines Gens | Entrez, UniProt, OMA-ID, Synonym |
| `INTERACTION_TYPE` | eine Interaktionsart (PSI-MI) | `counts_as_sl`: Zählt diese Art als SL? `score_max`: nur bis zu diesem Score |
| `PUBLICATION` | eine Veröffentlichung | wird von vielen Interaktionen geteilt |
| `INTERACTION` | eine Messung zwischen zwei Genen derselben Spezies | ein Paar kann mehrere Messungen haben |
| `ORTHOLOGY` | ein Ortholog-Paar zwischen zwei Spezies | Grundlage für das Mapping auf den Menschen |

### Constraints

- `GENE` hat zusätzlich `UNIQUE (gene_id, species_id)`. `INTERACTION` und `ORTHOLOGY` verweisen über
  **zusammengesetzte Fremdschlüssel** `(gene_id, species_id)` darauf. Bei einer Interaktion stammen so beide Gene
  garantiert aus derselben Spezies, bei Orthologen werden die Spezies korrekt mitgeführt.
- `INTERACTION`: `CHECK (gene_a_id < gene_b_id)` macht Paare ungerichtet (A–B = B–A).
- `ORTHOLOGY`: `CHECK (species_id_1 < species_id_2)` heißt immer zwei **verschiedene** Spezies, nur in einer Richtung
  gespeichert. `UNIQUE (gene_id_1, gene_id_2)` verhindert Duplikate.
- Beim Laden der *E. coli*-Daten (Stamm W3110) läuft der Abgleich mit OMA (Stamm MG1655) über die UniProt-ID. In der
  Datenbank ist *E. coli* K-12 deshalb eine einzige Spezies.

## Views

| View | Liefert |
|---|---|
| `v_gene_lookup` | `(gene_id, ncbi_taxon_id, name)`: Symbol und alle Aliase, für die Suche nach `H13` |
| `v_orthology` | Orthologe in **beiden Richtungen** (`gene_id`, `ortholog_gene_id`, beide Spezies) |
| `v_sl_pair` | die SL-Paare jeder Spezies: Interaktionen mit `counts_as_sl = 'Y'` und (`score_max IS NULL` oder `score <= score_max`), ohne Duplikate |
| `v_sl_support` | welche Spezies welches **menschliche** Paar stützt (eine Zeile pro Paar und Spezies) |
| `v_sl_target` | pro mutiertem Gen die SL-Partner mit `probability`, `n_support_species`, `support_species`, `n_mappings`, `target_essential` |

## Wie die Wahrscheinlichkeit entsteht

**Eine Spezies S stützt das menschliche Paar (A, B)**, wenn es in S ein SL-Paar (a, b) gibt, bei dem `a` ein Ortholog
von `A` und `b` ein Ortholog von `B` ist. Für den Menschen selbst gilt: Das Paar (A, B) ist direkt als SL belegt.

```
probability = Anzahl Spezies, die das Paar stützen  /  Anzahl Spezies in SPECIES
```

Beispiel mit unseren drei Spezies (Mensch, Ratte, *E. coli*):

| SL belegt in | Stützende Spezies | probability |
|---|---|---|
| nur Mensch | 1 | 0.33 |
| nur *E. coli* (über Orthologe auf ein menschliches Paar abgebildet) | 1 | 0.33 |
| Mensch + *E. coli* | 2 | 0.67 |
| Mensch + Ratte + *E. coli* | 3 | 1.00 |

- **Kandidaten** sind alle menschlichen Paare, die von **mindestens einer** Spezies gestützt werden. Die Liste enthält
  also auch Paare, die beim Menschen noch nie gemessen wurden, aber in *E. coli* SL sind.
- `n_mappings` zeigt zusätzlich, über **wie viele Kombinationen** (Quell-Paare und Ortholog-Wege) das Paar erreicht
  wird. Das ist eine Zusatzinfo und geht nicht in die Wahrscheinlichkeit ein.
- `support_species` listet die stützenden Spezies auf (`LISTAGG`), z.B. `Mensch, E. coli`.
- Ist das Zielgen allein schon essentiell, wird das **angezeigt** (`target_essential`), aber nicht eingerechnet.
- Der Nenner ist die Anzahl der Spezies in `SPECIES`. Kommt eine Spezies dazu, ändert sich die Wahrscheinlichkeit
  automatisch.

## Ablauf der Abfrage „mutiertes Gen → SL-Partner“

1. `v_gene_lookup` löst `H13` zur `gene_id` von **HM13** (Mensch) auf.
2. `v_sl_target` entfaltet jedes gestützte menschliche Paar in beide Richtungen (`query_gene` → `target_gene`).
3. Filtern auf das mutierte Gen, sortieren nach `probability`.
4. Begründung pro Treffer: `v_sl_support` zeigt die stützenden Spezies, und von dort geht es über `ORTHOLOGY` und
   `INTERACTION` bis zur `PUBLICATION`.

Für HM13 gibt es in BioGRID **keinen** SL-Eintrag beim Menschen. Treffer kämen also nur über Orthologe aus anderen
Spezies zustande.

## Was geladen wird

| | Modell erlaubt | Geladen |
|---|---|---|
| Spezies | beliebig viele | Mensch 9606, Ratte 10116, *E. coli* K-12 83333 |
| Interaktionen | alle Arten | Mensch: SL (MI:2370); *E. coli*: negativ genetisch (MI:2373, `score_max = −20`). Die Ratte hat keine SL-Daten |
| Orthologie | jedes Spezies-Paar | OMA Mensch ↔ Ratte, Mensch ↔ *E. coli* |
| Essentialität | pro Gen | Mensch (`G-HumanEssential`) |

## Bewusst weggelassen (später nachrüstbar, ohne Bestehendes umzubauen)

- Gewichte (nach Spezies, Interaktionsart, Durchsatz oder Eindeutigkeit des Orthologs).
- Gespeicherte Rechenläufe mit Historie: Die Views rechnen jedes Mal neu.
- Essentialität pro Zelllinie (DepMap), Zelllinien als eigene Tabelle.
- Bakterienstämme als eigene Spezies: Sie werden beim Laden zusammengeführt.

## Offene Punkte

- **Die Ratte hat in BioGRID keine SL-Daten.** Mit den geladenen Daten erreicht ein Paar deshalb höchstens 2 von 3
  Spezies (0.67). Die Ratte zählt automatisch mit, sobald SL-Daten für sie geladen werden.
- **Nenner:** Er umfasst bewusst alle Spezies in `SPECIES`. Alternativ könnte man nur Spezies zählen, in denen beide
  Gene ein Ortholog haben (also in denen das Paar überhaupt vorkommen *kann*). Dann wären Paare mit nur menschlichen
  Genen nicht benachteiligt.
- `score_max` gilt pro Interaktionsart für **alle** Spezies. Die Score-Skalen der *E. coli*-Studien unterscheiden sich
  aber (Babu bis −20 gedeckelt, Gagarinova zwischen −1 und 0). Mit −20 zählen praktisch nur die Babu-Studien.
