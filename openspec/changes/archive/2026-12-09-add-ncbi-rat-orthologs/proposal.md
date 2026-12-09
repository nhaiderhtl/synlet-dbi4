# Proposal

## Why

Mit OMA als einziger Orthologie-Quelle lassen sich nur **573 von 2.216** menschlichen SL-Paaren (MI:2370) mit beiden
Genen auf die Ratte abbilden. 317 menschliche SL-Gene haben kein Ratten-Ortholog, darunter die drei Köder-Gene der
großen Screens KRAS (774 Paare), CSK (685) und FBXW7 (122). Die Abfrage „in der Ratte testbar“ ist damit kaum
aussagekräftig. Dazu kommt: Viele Ratten-Gene tragen statt eines Symbols nur eine UniProt- oder Ensembl-ID.

Untersucht am 09.12.2026 (Details in `design.md`):

| Ursache | Beispiele | Lösbar über |
|---|---|---|
| OMA hat das Ortholog, aber die Haupt-Isoform des menschlichen Proteins hat keine Entrez-ID (1.502 Proteine) | CSK ↔ CSK_RAT, FBXW7, PTTG1, IMPDH1, PARP2 | OMA-Isoformen-API oder zweite Quelle |
| OMA hat kein Ratten-Ortholog | KRAS, TTN, ALDH2 | nur zweite Quelle |
| Ratten-Symbol fehlt (BioGRID-Rattendatei kennt nur 3.639 Gene) | `Q66MH4` statt Brca2 | NCBI gene_info |

Abdeckung der menschlichen SL-Gene bzw. SL-Paare (beide Gene abbildbar) je nach Quelle:

| Quelle | SL-Gene mit Ratten-Ortholog | SL-Paare abbildbar |
|---|---|---|
| OMA (heute) | 1.681 | 573 |
| NCBI Orthologs | 1.814 | 2.075 |
| **OMA + NCBI** | **1.857** | **2.118** |

## What Changes

- **NCBI Orthologs als zweite Quelle für Mensch ↔ Ratte.** `install.sh` lädt `gene_orthologs.gz` vom NCBI-FTP,
  behält nur die Paare Mensch ↔ Ratte (~16.900 Zeilen) und legt sie als `NCBI-Orthology/NCBI-Orthologs-HUMAN-RATNO.tsv`
  ab. Beide Seiten sind Entrez-IDs, es gibt also keinen ID-Abgleich und keine Isoformen-Probleme.
- **Ratten-Symbole aus NCBI.** `install.sh` lädt `Rattus_norvegicus.gene_info.gz` (2,6 MB); `load.py` setzt daraus
  Symbol und Synonyme jedes Ratten-Gens mit Entrez-ID.
- **Herkunft jedes Orthologs speichern.** ORTHOLOGY bekommt die Spalte `source` (`OMA` oder `NCBI`); ein Genpaar darf
  einmal pro Quelle vorkommen. Das ist eine Schema-Änderung (ERD, `ddl.sql`).
- **Doppelte Ratten-Gene vermeiden.** Hat NCBI für ein menschliches Gen ein Ratten-Ortholog mit Entrez-ID, werden die
  OMA-Zeilen dieses Gens ignoriert, deren Ratten-Seite keine Entrez-ID hat. Das betrifft 1.718 menschliche Gene.
- `v_orthology` liefert jedes Genpaar einmal, mit den Quellen (`sources`, z.B. `NCBI, OMA`). `n_orthologs` zählt
  verschiedene Orthologe, nicht Quellen.
- `test_load.sql`, `queries.sql` (Ergebnis-Kommentare), `DOKUMENTATION.md`, `ERD.md`, `ARBEITSABLAUF.md` werden
  nachgezogen.

**Nicht** Teil dieses Changes:

- Die Isoformen-Reparatur in OMA (Weg A in `design.md`). Sie bleibt als Option, falls die Auftraggeberin nur OMA
  zulässt; bei *E. coli* beträfe sie nur 46 Proteine.
- Weitere Quellen (HCOP, Ensembl Compara, eggNOG) und Orthologe für *E. coli* (NCBI Orthologs enthält keine Bakterien).

## Capabilities

### New Capabilities

(keine)

### Modified Capabilities

- `sl-database-schema`: ORTHOLOGY speichert die Quelle; ein Genpaar ist pro Quelle eindeutig.
- `sl-data-loading`: Orthologe aus OMA **und** NCBI, Regel gegen doppelte Ratten-Gene, Ratten-Symbole aus NCBI.
- `sl-analysis-views`: `v_orthology` fasst Quellen zusammen.

## Impact

- **Voraussetzung:** Die Changes `setup-oracle-database` und `load-data-and-views` sind archiviert (sie sind
  fertig), damit die geänderten Anforderungen als Hauptspecs existieren.
- Geändert: `install.sh`, `clean.sh`, `.gitignore`, `datenmodell/ddl.sql`, `ERD.md`, `ERD.puml`,
  `test_constraints.sql`, `load.py`, `views.sql`, `test_load.sql`, `queries.sql`, Doku.
- Download: +131 MB (wird beim Laden gefiltert, auf der Platte bleiben ~0,5 MB) und 2,6 MB.
- **Abweichung von der Angabe:** Die Angabe nennt OMA als Orthologie-Quelle. NCBI ergänzt OMA nur, und die Herkunft
  jedes Orthologs bleibt sichtbar. Das muss in die Doku und als Frage an die Auftraggeberin.
- Erwartete Wirkung: Bei der Ratte steigen die abbildbaren SL-Paare von 573 auf ~2.100, die testbaren 1:1-Paare
  (heute 766) deutlich.
