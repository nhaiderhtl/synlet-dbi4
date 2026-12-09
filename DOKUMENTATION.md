# SynLet: Projekt-Dokumentation

DBI-Projekt (S. Ivcevic), Gruppe synlet-dbi4. Stand: 09.12.2026.

## 1. Aufgabe und Ergebnis

Eine Krebsforscherin hat eine Patientin mit einem mutierten Gen X und sucht **synthetisch letale Partner**: Gene, deren
zusätzliches Ausschalten nur die Tumorzellen tötet. Unsere Aufgabe war ein ERD, eine relationale Datenbank mit den
vorgegebenen Daten (mindestens 3 Organismen inkl. Mensch) und die nötigen Abfragen.

**Ergebnis:** Eine Oracle-Datenbank mit 7 Tabellen für beliebige Spezies, geladen mit Mensch, Ratte und *E. coli* K-12.
Die Funktion `get_sl_partners` liefert für ein menschliches Gen (Symbol, Synonym oder ID) die SL-Partner mit einer
Wahrscheinlichkeit, die angibt, wie viele Spezies das Paar stützen:

```sql
SELECT * FROM TABLE(get_sl_partners('BRCA1'));
```

| target_symbol | probability | support_species | n_publications | target_essential |
|---|---|---|---|---|
| PARP1 | 0.33 | Mensch | 1 | N |
| SETX | 0.33 | Mensch | 1 | N |
| SSRP1 | 0.33 | Mensch | 1 | Y |
| … (7 Partner) | | | | |

PARP1 ist der bekannte klinische Partner von BRCA1 (PARP-Hemmer bei BRCA-mutiertem Brust- und Eierstockkrebs).

## 2. Datenquellen

Alle Rohdaten lädt [`install.sh`](install.sh); sie sind zu groß für Git (~1,1 GB) und nicht im ZIP.

| Quelle | Version | Inhalt | Gen-ID |
|---|---|---|---|
| BioGRID SL-Datei `BIOGRID-SYSTEM-Synthetic_Lethality` | 5.0.263 (fest, aus dem Release-Archiv) | alle SL-Interaktionen aller Spezies | Entrez |
| BioGRID Organismus-Dateien (Mensch, Ratte, *E. coli* K-12) | 4.4.225 | alle Interaktionen dieser Spezies | Entrez, UniProt in den Alt-IDs |
| OMA Pairwise Orthologs Mensch ↔ Ratte, Mensch ↔ *E. coli* | `All.May2026` (`OMA-Orthology/OMA-VERSION.txt`) | Ortholog-Paare | Entrez, OMA-ID, UniProt-Name |
| SNAP `G-HumanEssential` | Download 02.12.2026 | 18.528 menschliche Gene: essentiell ja/nein | Entrez |
| UniProt-Proteom *E. coli* K-12 MG1655 (UP000000625) | Download 02.12.2026 | ID-Brücke W3110 ↔ MG1655 | UniProt-Accession |

Die UniProt-Tabelle ist die einzige Quelle außerhalb der Angabe. Ohne sie lässt sich *E. coli* nicht abbilden (siehe 3).

## 3. Annahmen

Ausführlich in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md) („Versionen und Annahmen“) und
[`datenmodell/ERD.md`](datenmodell/ERD.md) („Offene Punkte“).

- **Was zählt als SL:** beim Menschen *Synthetic Lethality* (MI:2370) und *Synthetic Growth Defect* (MI:2369); bei
  *E. coli* gibt es keine SL-Einträge, daher zählt eine **negative genetische Interaktion (MI:2373) mit Score ≤ −20**.
  Die Grenze ist eine Annahme (die Score-Skalen der Studien unterscheiden sich; praktisch zählt nur die Babu-Studie).
- **Die Ratte hat keine genetischen Interaktionen in BioGRID** (nur physische). Sie liefert keine SL-Belege, sondern
  zeigt nur, welche Paare sich im Tiermodell testen ließen.
- ***E. coli*:** Genetische Interaktionen gibt es nur im Stamm **W3110**, OMA kennt nur **MG1655** (W3110 fehlt in OMA).
  Die Entrez-IDs der Stämme sind verschieden, die UniProt-Accession ist gleich. Beide Stämme sind in der Datenbank eine
  Spezies (*E. coli* K-12, Taxon 83333).
- **Ein Paar ist ungerichtet** (A–B = B–A), ein Gen mit sich selbst zählt nicht.
- **Paare über Speziesgrenzen** (z.B. menschliches Protein × Ratten-Protein) werden ignoriert.
- **Essentialität** gibt es nur für den Menschen; ein essentielles Gen wird angezeigt, aber nicht aus der Liste entfernt.
- **Die Ergebnisse sind Hypothesen**, keine klinischen Aussagen.

## 4. Entscheidungen

| Entscheidung | Begründung | Details |
|---|---|---|
| Spezies sind Datenzeilen, nicht fest eingebaut | eine neue Spezies braucht nur `INSERT`s | [ERD.md](datenmodell/ERD.md), Designprinzip 1 |
| Gene über interne IDs, externe IDs und Synonyme in `GENE_ALIAS` | Abgleich über Entrez, UniProt und OMA; `H13` findet `HM13` | ERD.md, Prinzip 2 |
| Nur Rohdaten speichern, Ergebnis in Views berechnen | Wahrscheinlichkeit immer aktuell und nachvollziehbar | ERD.md, Prinzip 3 |
| Wahrscheinlichkeit = stützende Spezies / alle Spezies, keine Gewichte | einfach und erklärbar | ERD.md, „Wie die Wahrscheinlichkeit entsteht“ |
| Integrität nur über Constraints (zusammengesetzte Fremdschlüssel, CHECKs), keine Trigger | die Datenbank weist ungültige Daten selbst ab | [`ddl.sql`](datenmodell/ddl.sql), [`test_constraints.sql`](datenmodell/test_constraints.sql) |
| Laden mit Python (`python-oracledb`), alles in einer Transaktion | Parsen der MITAB-Felder ist in Python einfach; bei einem Fehler bleibt der alte Stand | [`load.py`](datenmodell/load.py) |
| Bei *E. coli* alle negativ-genetischen Messungen laden, nicht nur SL | so lässt sich „gemessen, nicht SL“ von „nie gemessen“ unterscheiden | `queries.sql` Nr. 4b |
| Ratten-Gene ohne Entrez-ID über die OMA-ID führen | sonst gingen die Ratten-Orthologe von 230 menschlichen SL-Genen verloren | `load.py` |
| Funktion als Pipelined Table Function | in SQL weiter filterbar (`WHERE target_essential = 'N'`), läuft ab Oracle 12c | [`sl_api.sql`](datenmodell/sl_api.sql) |
| SL-Datei-Version fest auf 5.0.263 | Version der Angabe; „Latest“ war am 09.12.2026 schon 5.0.264 | [`install.sh`](install.sh) |

## 5. Ergebnisse

Alle Zahlen stammen aus [`datenmodell/queries.sql`](datenmodell/queries.sql); dort steht unter jeder Abfrage das Ergebnis.

| | Mensch | Ratte | *E. coli* |
|---|---|---|---|
| Gene | 21.434 | 16.326 | 3.913 |
| Interaktionen | 2.605 | 0 | 95.069 |
| SL-Paare | 2.554 | 0 | 25.187 |
| Gene mit menschlichem Ortholog | – | 16.326 | 463 |

**Was mappt wirklich auf den Menschen?**

- **Ratte:** 1.681 der 1.954 menschlichen SL-Gene haben ein Ratten-Ortholog. Trotzdem sind nur **766 Paare** mit
  eindeutigen (1:1) Orthologen im Tiermodell testbar, weil die Köder-Gene der großen Screens **KRAS** und **CSK**
  (zusammen 1.459 Paare) in unseren OMA-Daten kein Ratten-Ortholog haben.
- ***E. coli* → Mensch:** **1.434 menschliche Genpaare** sind über Orthologe von einem *E. coli*-SL-Paar gestützt; keines
  davon ist beim Menschen als SL bekannt. Das sind **neue Hypothesen**, 1.144 davon mit zwei nicht essentiellen Genen.
  Viele entstehen über Genfamilien des Stoffwechsels (z.B. Enoyl-CoA-Hydratasen AUH, ECHDC2, ECH1).
- **Konserviert (Mensch und *E. coli*): 0 Paare.** Nur 2 menschliche SL-Paare haben auf beiden Seiten ein
  *E. coli*-Ortholog, und keines wurde in *E. coli* gemessen. Menschliche SL betrifft vor allem Signalwege und
  Chromatin, für die Bakterien keine Gegenstücke haben.
- **Folge für die Wahrscheinlichkeit:** Jeder Treffer wird von genau einer Spezies gestützt (0,33). Die Reihenfolge
  ergibt sich deshalb aus der Anzahl Studien, der Anzahl Abbildungen und dem Score.
- **Plausibilität:** BRCA1–PARP1, BRCA2–PARP1 und SMARCA4–SMARCA2 werden gefunden. ARID1A–ARID1B und MTAP–PRMT5
  (bekannt aus der Literatur) fehlen, weil sie nicht in BioGRID stehen.

### Grenzen

- **OMA-Isoformen:** OMA bildet Orthologe zwischen Haupt-Isoformen ab. Bei manchen menschlichen Genen ist die
  Haupt-Isoform keiner Entrez-ID zugeordnet (3.618 Zeilen der Ratten-Datei, z.B. CSK ↔ CSK_RAT); diese Orthologe fehlen.
  Bei KRAS fehlt das Ratten-Ortholog in OMA selbst.
- **Ratten-Symbole:** Die BioGRID-Rattendatei kennt nur 3.639 Gene; für die übrigen steht als Symbol die OMA-ID,
  UniProt- oder Ensembl-ID.
- **BioGRID ist unvollständig** (siehe Plausibilität) und beim Menschen fast nur aus Krebszelllinien.

## 6. Bedienung

Siehe [`README.md`](README.md), Abschnitt „Loslegen“. Kurzfassung:

```
./install.sh                                   # Rohdaten
ddl.sql -> seed.sql -> load.py -> views.sql -> sl_api.sql -> test_load.sql (nur PASS)
SELECT * FROM TABLE(get_sl_partners('KRAS')) WHERE target_essential = 'N';
```

Tests: `test_constraints.sql` (28 Prüfungen) und `test_load.sql` (31 Prüfungen) geben nur `PASS` aus.

## 7. Verantwortlichkeiten

> **Vom Team zu bestätigen.** Vorbefüllt aus der Git-Historie, die die Arbeitsteilung nicht vollständig zeigt
> (Besprechungen, Recherche, Fragen an die Auftraggeberin fehlen).

| Person (Git) | Aufgaben |
|---|---|
| nhaiderhtl | Datenanalyse pro Spezies (Notebook, HTML-Bericht), ERD und Wahrscheinlichkeitsmodell, Lade-Skript, Views, Funktion, Insight-Abfragen, diese Dokumentation (mit Unterstützung durch Claude Code) |
| julian / Julian Mostbauer | `install.sh` und `clean.sh` (Daten-Download), `.gitignore`, ERD-Überarbeitung, Code-Reviews und Merges |
| jbrunnerhtl | Fragensammlung (`questions.md`, `notes.md`), DDL, Seed- und Constraint-Tests (`ddl.sql`, `seed.sql`, `test_constraints.sql`), OpenSpec-Planung |

## 8. Offene Fragen an die Auftraggeberin

- Sollen die Rohdaten (~1,1 GB) ins Abgabe-ZIP, oder genügt `install.sh`?
- Die Ratte hat in BioGRID keine genetischen Interaktionen: Ist es in Ordnung, dass sie nur als Ziel der Übertragung
  dient, oder sollen wir eine weitere Spezies (z.B. Hefe mit vielen SL-Daten) aufnehmen?
- Ist die Grenze Score ≤ −20 für *E. coli* als „SL“ sinnvoll?
- Soll die Wahrscheinlichkeit nur Spezies zählen, in denen beide Gene ein Ortholog haben (anderer Nenner)?
