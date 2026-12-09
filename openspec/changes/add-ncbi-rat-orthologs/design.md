# Design

## Context

- Orthologe kommen heute nur aus OMA (`oma_pairs.py`: OMA-API für die Paare, `oma-entrez.txt.gz` für OMA-ID → Entrez).
  OMA bildet Orthologe zwischen den **Haupt-Isoformen** zweier Genome ab. Ist die Haupt-Isoform eines menschlichen
  Gens ein eigener Proteineintrag ohne Entrez-Zuordnung (z.B. CSK: Haupt-Isoform `HUMAN24204` = UniProt `B4DMZ0`,
  während `CSK_HUMAN` eine Neben-Isoform ist), fällt die Zeile in `load.py` als „ohne Entrez-ID Mensch“ weg.
- Ratten-Gene ohne Entrez-ID werden seit `load-data-and-views` über ihre OMA-ID geführt; ihr Symbol ist dann eine
  UniProt- oder Ensembl-ID.
- ORTHOLOGY hat keine Spalte für die Herkunft; `UNIQUE (gene_id_1, gene_id_2)`.
- Motivation und Kennzahlen: `proposal.md`.

### Untersuchte Wege (09.12.2026)

| Weg | Was | Ergebnis der Prüfung | Bewertung |
|---|---|---|---|
| **A** OMA-Isoformen reparieren | für jedes der 1.502 (+ 46 *E. coli*-seitigen) menschlichen OMA-Proteine ohne Entrez die Isoformen über `/api/protein/<id>/isoforms/` holen und die Entrez-ID einer Schwester-Isoform übernehmen | funktioniert für CSK, FBXW7, PTTG1, IMPDH1, PARP2; **nicht** für KRAS, TTN, ALDH2 (OMA hat dort kein Ratten-Ortholog) | bleibt bei der Quelle der Angabe, hilft auch *E. coli*; aber ~1.550 API-Aufrufe (~20 min, belastet OMA), KRAS bleibt ungelöst |
| **B** NCBI Orthologs (`gene_orthologs.gz`) | fertige Ortholog-Tabelle von NCBI, Entrez ↔ Entrez | 16.912 Paare Mensch ↔ Ratte, alle 1:1; liefert KRAS→24525, CSK→315707, TTN, ALDH2; 12.785 Gene identisch mit OMA, nur 78 echte Widersprüche | **größter Gewinn (573 → 2.118 Paare), einfach**, aber zweite Quelle neben der Angabe; keine Bakterien |
| **C** NCBI `Rattus_norvegicus.gene_info` | Entrez → Symbol, Synonyme | 2,6 MB, deckt alle Ratten-Entrez-IDs ab | löst die Ratten-Symbole; passt zu B |
| D HCOP (HGNC, fasst ~12 Quellen inkl. OMA und NCBI zusammen) | eine Datei mit Entrez und Symbolen beider Seiten | bisheriger FTP-Pfad antwortet nicht mehr | elegant, aber Verfügbarkeit ungeklärt |
| E UniProt-ID-Mapping der OMA-Canonical-IDs | `B4DMZ0`, `NP_...`, `ENSP...` → Entrez über die UniProt-API | nur 1 von 6 Test-IDs zugeordnet | zu lückenhaft |
| F Ensembl Compara (BioMart) | Ortholog-Tabelle mit Ensembl-Gen-IDs | bräuchte zusätzlich Ensembl → Entrez | mehr Abgleich, kein Vorteil gegenüber B |

## Goals / Non-Goals

**Goals:**

- Die Ratten-Abbildung so vollständig machen, wie es die öffentlichen Daten zulassen, ohne die OMA-Daten zu verlieren.
- Für jedes Ortholog nachvollziehbar halten, aus welcher Quelle es stammt.
- Keine doppelten Ratten-Gene, damit `n_orthologs = 1` weiterhin „eindeutig“ bedeutet.

**Non-Goals:**

- Weg A (OMA-Isoformen). Er wird nur nachgeholt, falls die Auftraggeberin nur OMA zulässt (siehe Risiken).
- Gewichtung nach Quelle in der Wahrscheinlichkeit; die Wahrscheinlichkeit zählt weiterhin nur Spezies.

## Decisions

### D1: Weg B + C, OMA bleibt erste Quelle

NCBI Orthologs ergänzt OMA für Mensch ↔ Ratte, NCBI gene_info liefert die Ratten-Symbole. OMA bleibt vollständig
geladen; ein Paar aus beiden Quellen steht zweimal in ORTHOLOGY (je Quelle), die Views fassen zusammen.
*Alternative:* nur A. Verworfen als Hauptweg, weil KRAS, das Gen mit den meisten Paaren, auch danach fehlt.
*Alternative:* OMA durch NCBI ersetzen. Verworfen: Die Angabe nennt OMA, und für *E. coli* gibt es nur OMA.

### D2: Download und Filter in `install.sh`

`gene_orthologs.gz` (131 MB, alle Spezies) wird gestreamt und sofort gefiltert:
`curl … | gzip -dc | awk '($1==9606 && $4==10116) || ($1==10116 && $4==9606)'`. Gespeichert werden nur die ~16.900
Zeilen als `NCBI-Orthology/NCBI-Orthologs-HUMAN-RATNO.tsv` (~0,5 MB), dazu `Rattus_norvegicus.gene_info` (entpackt
~10 MB) als `NCBI-Orthology/Rattus_norvegicus.gene_info.tsv`. NCBI versioniert die Dateien nicht; `install.sh`
schreibt das `Last-Modified`-Datum beider Downloads nach `NCBI-Orthology/NCBI-VERSION.txt`. `clean.sh` und
`.gitignore` bekommen den neuen Ordner.

### D3: Herkunft als Spalte in ORTHOLOGY

`source VARCHAR2(10) NOT NULL`, `CHECK (source IN ('OMA', 'NCBI'))`, der Unique-Schlüssel wird zu
`UNIQUE (gene_id_1, gene_id_2, source)`. Eine Zeile ist damit „Quelle Q sagt: diese Gene sind ortholog“, genau wie eine
INTERACTION-Zeile eine Messung ist; zusammengefasst wird in der View (ERD-Prinzip 3).
*Alternative:* keine Herkunft, Paare einfach vereinigen. Verworfen: Für die Doku und die Frage an die Auftraggeberin
muss sichtbar sein, was aus OMA und was aus NCBI kommt.
*Alternative:* eigene Tabelle `ORTHOLOGY_SOURCE`. Verworfen: achte Tabelle für eine Spalte (ERD-Prinzip 5).
*Alternative:* Spalte `sources = 'OMA,NCBI'`. Verworfen: nicht atomar (1. Normalform).

### D4: Doppelte Ratten-Gene vermeiden

Ein Ratten-Gen ohne Entrez-ID steht als OMA-ID in GENE, dasselbe Gen aus NCBI als Entrez-ID. Beide lassen sich nicht
sicher gleichsetzen (die OMA-Canonical-ID ist eine Protein-ID). Regel in `load.py`: **NCBI wird vor OMA gelesen; eine
OMA-Zeile Mensch ↔ Ratte wird übersprungen, wenn die Ratten-Seite keine Entrez-ID hat und NCBI für das menschliche
Gen schon ein Ratten-Ortholog liefert.** Betrifft 1.718 menschliche Gene; gezählt im Ladebericht. OMA-Zeilen ohne
Ratten-Entrez für Gene, die NCBI nicht kennt, bleiben wie bisher (über die OMA-ID).

### D5: Ratten-Symbole

Reihenfolge: NCBI gene_info (`Symbol`, Synonyme aus `Synonyms` als Alias `SYNONYM`) → BioGRID-Rattendatei → OMA-
Canonical-ID. Für Ratten-Gene, die über die OMA-ID geführt werden, bleibt es beim Ersatzwert.

### D6: `v_orthology` fasst Quellen zusammen

Erst `GROUP BY` Genpaar und Richtung mit `LISTAGG(source, ', ') WITHIN GROUP (ORDER BY source) AS sources`, danach
`COUNT(*) OVER (PARTITION BY gene_id, ortholog_species_id) AS n_orthologs` auf den gruppierten Zeilen. `v_sl_support`
und `v_sl_target` bleiben unverändert, weil sie nur `v_orthology` lesen; ohne die Gruppierung würde jedes doppelt
belegte Paar `n_mappings` verdoppeln.

### D7: Widersprüche zwischen den Quellen

78 menschliche Gene haben in OMA und NCBI verschiedene Ratten-Entrez-IDs (meist Genkopien). Beide Orthologe bleiben;
`n_orthologs = 2` nimmt diese Gene aus „Ratte testbar“ (1:1) heraus. Abfrage dazu in `queries.sql`.

### D8: Tests

`test_constraints.sql`: neue Fälle für `source` (fehlend, unbekannt, gleiches Paar aus zwei Quellen erlaubt, doppelt
aus derselben Quelle abgewiesen). `test_load.sql`: KRAS → Kras (NCBI), CSK → Csk, TYMS ↔ Tyms mit `NCBI, OMA`, keine
OMA-ID-Ratten-Orthologe neben NCBI, neue Bilanzzahlen.

## Risks / Trade-offs

- [Die Auftraggeberin lässt nur OMA zu] → Frage vor der Abgabe stellen (`DOKUMENTATION.md`, offene Fragen). Fallback:
  NCBI-Zeilen nicht laden (ein Schalter in `load.py`, `--no-ncbi`) und Weg A als eigenen Change umsetzen.
- [NCBI-Dateien ändern sich täglich, nicht reproduzierbar] → Download-Datum in `NCBI-VERSION.txt`, in der Doku nennen.
- [D4 verwirft eine OMA-Zuordnung, die ein anderes Gen meint] → betrifft nur Fälle, in denen OMA keine Entrez-ID hat;
  Anzahl im Ladebericht, Stichprobe in der Doku.
- [NCBI Orthologs enthält keine Bakterien] → *E. coli* bleibt unverändert bei OMA; die 46 menschlichen
  *E. coli*-Orthologe ohne Entrez fehlen weiterhin (nur über Weg A lösbar).
- [131 MB Download bei jedem `install.sh --force`] → nur einmal nötig, gestreamt, nichts Großes bleibt liegen.
- [Schema-Änderung erzwingt Neuaufsetzen] → `ddl.sql` löscht ohnehin alles; Reihenfolge wie bisher.

## Migration Plan

1. Changes `setup-oracle-database` und `load-data-and-views` archivieren (Hauptspecs entstehen).
2. `./install.sh` (lädt nur die neuen NCBI-Dateien nach).
3. `ddl.sql` → `seed.sql` → `test_constraints.sql` → `load.py` → `views.sql` → `sl_api.sql` → `test_load.sql`.

Rückgängig: `git revert`, danach dieselbe Reihenfolge; `load.py --no-ncbi` lädt ohne NCBI (D1-Fallback).
