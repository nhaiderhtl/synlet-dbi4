# SynLet: Projekt-Dokumentation

DBI-Projekt (S. Ivcevic), Gruppe synlet-dbi4. Stand: 09.12.2026.

## 1. Aufgabe und Ergebnis

Eine Krebsforscherin hat eine Patientin mit einem mutierten Gen X und sucht **synthetisch letale Partner**: Gene, deren
zusätzliches Ausschalten nur die Tumorzellen tötet. Unsere Aufgabe war ein ERD, eine relationale Datenbank mit den
vorgegebenen Daten (mindestens 3 Organismen inkl. Mensch) und die nötigen Abfragen.

**Ergebnis:** Eine Oracle-Datenbank mit 6 Tabellen für beliebige Spezies, geladen mit Mensch, Ratte und *E. coli* K-12.
Die Funktion `sl_api.get_sl_partners` (PL/SQL-Paket) liefert für ein menschliches Gen (Symbol, Synonym oder ID) die SL-Partner mit einer
Wahrscheinlichkeit, die angibt, wie viele Spezies das Paar stützen:

```sql
SELECT * FROM TABLE(sl_api.get_sl_partners('BRCA1'));
```

| target_symbol | probability | support_species | n_publications | target_essential |
|---|---|---|---|---|
| PARP1 | 0.33 | Mensch | 1 | N |
| SETX | 0.33 | Mensch | 1 | N |
| SSRP1 | 0.33 | Mensch | 1 | Y |
| … (7 Partner) | | | | |

PARP1 ist der bekannte klinische Partner von BRCA1 (PARP-Hemmer bei BRCA-mutiertem Brust- und Eierstockkrebs).

## 2. Datenquellen

Alle Rohdaten lädt [`data/install.sh`](../data/install.sh); sie sind zu groß für Git (~1,1 GB) und nicht im ZIP.

| Quelle | Version | Inhalt | Gen-ID |
|---|---|---|---|
| BioGRID SL-Datei `BIOGRID-SYSTEM-Synthetic_Lethality` | 5.0.263 (fest, aus dem Release-Archiv) | alle SL-Interaktionen aller Spezies | Entrez |
| BioGRID Organismus-Dateien (Mensch, Ratte, *E. coli* K-12) | 4.4.225 | alle Interaktionen dieser Spezies | Entrez, UniProt in den Alt-IDs |
| OMA Pairwise Orthologs Mensch ↔ Ratte, Mensch ↔ *E. coli* | `All.May2026` (`OMA-Orthology/OMA-VERSION.txt`) | Ortholog-Paare | Entrez, OMA-ID, UniProt-Name |
| SNAP `G-HumanEssential` | Download 02.12.2026 | 18.528 menschliche Gene: essentiell ja/nein | Entrez |
| UniProt-Proteom *E. coli* K-12 MG1655 (UP000000625) | Download 02.12.2026 | ID-Brücke W3110 ↔ MG1655 | UniProt-Accession |
| NCBI Orthologs `gene_orthologs`, gefiltert auf Mensch ↔ Ratte | Download 09.12.2026 (`NCBI-Orthology/NCBI-VERSION.txt`) | 16.912 Ortholog-Paare, alle 1:1 | Entrez ↔ Entrez |
| NCBI `Rattus_norvegicus.gene_info` | Download 09.12.2026 | Symbole und Synonyme aller Ratten-Gene | Entrez |

Zwei Ergänzungen liegen außerhalb der Angabe: Ohne die UniProt-Tabelle lässt sich *E. coli* nicht abbilden (siehe 3).
Die NCBI-Dateien ergänzen OMA bei der Ratte (siehe 4 und „Ratten-Orthologe“). NCBI versioniert diese Dateien nicht,
deshalb steht das Datum des Downloads in `NCBI-VERSION.txt`. `load.py --no-ncbi` lädt nur OMA, wie in der Angabe.

## 3. Annahmen

Ausführlich in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md) („Versionen und Annahmen“) und
[`docs/ERD.md`](ERD.md) („Offene Punkte“).

- **Was zählt als SL:** *Synthetic Lethality* (MI:2370), *Synthetic Growth Defect* (MI:2369) und eine **negative
  genetische Interaktion (MI:2373) mit Score ≤ −20**, bei jeder Spezies (so steht es im Seed). *E. coli* hat nur
  MI:2373. Die Grenze ist eine Annahme (die Score-Skalen der Studien unterscheiden sich; praktisch zählt bei *E. coli*
  nur die Babu-Studie, beim Menschen 2 Paare aus Han K 2017, deren CRISPR-Skala eine andere ist).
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
| Spezies sind Datenzeilen, nicht fest eingebaut | eine neue Spezies braucht nur `INSERT`s | [ERD.md](ERD.md), Designprinzip 1 |
| Gene über interne IDs, externe IDs und Synonyme in `GENE_ALIAS` | Abgleich über Entrez, UniProt und OMA; `H13` findet `HM13` | ERD.md, Prinzip 2 |
| Nur Rohdaten speichern, Ergebnis in Views berechnen | Wahrscheinlichkeit immer aktuell und nachvollziehbar | ERD.md, Prinzip 3 |
| Wahrscheinlichkeit = stützende Spezies / alle Spezies, keine Gewichte | einfach und erklärbar | ERD.md, „Wie die Wahrscheinlichkeit entsteht“ |
| Integrität nur über Constraints (zusammengesetzte Fremdschlüssel, CHECKs), keine Trigger | die Datenbank weist ungültige Daten selbst ab | [`ddl.sql`](../sql/schema/ddl.sql), [`test_constraints.sql`](../sql/tests/test_constraints.sql) |
| Laden mit Python (`python-oracledb`), alles in einer Transaktion | Parsen der MITAB-Felder ist in Python einfach; bei einem Fehler bleibt der alte Stand | [`load.py`](../load/load.py) |
| Welche Interaktionsarten geladen werden, bestimmt allein `INTERACTION_TYPE` (Seed), für alle Spezies | eine neue Art braucht nur ein `INSERT`, kein Ändern von `load.py`; jede Spezies wird gleich behandelt | `load.py`, `interaction_collector` |
| Alle Messungen einer Art laden, auch mit Score über `score_max` | so lässt sich „gemessen, nicht SL“ von „nie gemessen“ unterscheiden | `v_sl_pair` filtert erst bei der Auswertung |
| Ratten-Gene ohne Entrez-ID über die OMA-ID führen | sonst gingen die Ratten-Orthologe von 230 menschlichen SL-Genen verloren | `load.py` |
| Abfragen als PL/SQL-Paket `sl_api` mit Pipelined Table Functions, Ergebnistypen im Paket | in SQL weiter filterbar (`WHERE target_essential = 'N'`); ein Objekt statt zwei Funktionen und vier Schema-Typen, die Namensauflösung steht nur einmal im Paketrumpf; läuft ab Oracle 12c | [`sl_api.sql`](../sql/api/sl_api.sql) |
| SL-Datei-Version fest auf 5.0.263 | Version der Angabe; „Latest“ war am 09.12.2026 schon 5.0.264 | [`data/install.sh`](../data/install.sh) |
| NCBI Orthologs als zweite Ortholog-Quelle für die Ratte, Herkunft in `ORTHOLOGY.source` | mit OMA allein ließen sich nur 603 der 2.216 menschlichen SL-Paare auf die Ratte abbilden, mit OMA + NCBI 2.119 | „Ratten-Orthologe: untersuchte Wege“ unten |
| Ein Paar aus OMA und NCBI = zwei Zeilen, `v_orthology` fasst zusammen | die Herkunft bleibt pro Zeile sichtbar; die Views zählen ein Paar trotzdem nur einmal | [`views.sql`](../sql/api/views.sql) |
| OMA-Proteine ohne Entrez-ID über ihre UniProt-/RefSeq-ID dem BioGRID-Gen zuordnen (nur bei genau einem Treffer) | OMA führt oft eine Isoform ohne Entrez-ID als Haupt-Isoform; so bleiben 1.086 Ratten- und 54 *E. coli*-Zeilen erhalten (z.B. HSP90AB1 ↔ htpG) | `load.py`, `Genes.by_xref` |
| OMA-Zeilen mit Ratten-Gen ohne Entrez-ID überspringen, wenn NCBI das menschliche Gen kennt | sonst stünde dasselbe Ratten-Gen zweimal in GENE (einmal über die OMA-ID, einmal über Entrez) | `load.py` |

### Ratten-Orthologe: untersuchte Wege

Mit OMA allein fehlten die Ratten-Orthologe der wichtigsten Gene: **KRAS** (774 Paare) hat in OMA keines, und bei
**CSK** (685) und **FBXW7** (122) ist die Haupt-Isoform des menschlichen Proteins in OMA keiner Entrez-ID zugeordnet.
Untersucht haben wir:

| Weg | Ergebnis | Entscheidung |
|---|---|---|
| A: OMA-Isoformen über die OMA-API reparieren | rettet CSK, FBXW7 & Co., aber nicht KRAS; ~1.550 API-Aufrufe | nicht umgesetzt (Ausweichlösung, falls nur OMA erlaubt ist) |
| **B: NCBI Orthologs** (Entrez ↔ Entrez) | 573 → 2.075 abbildbare Paare, auch KRAS und CSK; von den 13.800 Genen, die beide Quellen kennen, nennt NCBI bei 13.717 dasselbe Ratten-Gen wie OMA und bei 83 ein anderes | **umgesetzt**, zusammen mit OMA (2.119 Paare) |
| **C: NCBI `gene_info` der Ratte** | lesbare Symbole für alle Ratten-Gene mit Entrez-ID | **umgesetzt** |
| D: HCOP (HGNC) | Download-Pfad antwortet nicht mehr | verworfen |
| E: UniProt-ID-Zuordnung der OMA-IDs | nur 1 von 6 Test-IDs zugeordnet | verworfen |
| F: Ensembl Compara | bräuchte zusätzlich Ensembl → Entrez, kein Vorteil gegenüber B | verworfen |
| **G: Canonical ID (UniProt/RefSeq) über BioGRID** | 573 → 603 Paare mit OMA allein; rettet viele Isoformen, aber nicht CSK/FBXW7 (deren OMA-Isoform führt BioGRID nicht) | **umgesetzt**, wirkt auch bei *E. coli* |

## 5. Ergebnisse

Die Zahlen stammen aus [`sql/queries/queries.sql`](../sql/queries/queries.sql) (dort steht unter jeder Abfrage das
Ergebnis) und aus [`sql/tests/test_load.sql`](../sql/tests/test_load.sql), das sie bei jedem Lauf nachprüft.

| | Mensch | Ratte | *E. coli* |
|---|---|---|---|
| Gene | 21.519 | 18.270 | 3.915 |
| Interaktionen | 12.025 | 0 | 95.069 |
| SL-Paare | 2.556 | 0 | 25.187 |
| Gene mit menschlichem Ortholog | – | 18.270 | 485 |

**Was mappt wirklich auf den Menschen?**

- **Ratte:** 1.858 der 1.954 menschlichen SL-Gene haben ein Ratten-Ortholog (mit OMA allein 1.770). **2.383 der
  2.556 Paare** haben eindeutige (1:1) Orthologe und wären im Tiermodell testbar (mit OMA allein 812), darunter die
  Paare der Köder-Gene **KRAS** (714) und **CSK** (646). Wo OMA und NCBI beide ein Ortholog nennen, stimmen sie fast
  immer überein; bei 83 Genen nennt OMA eine Genkopie und NCBI das gleichnamige Gen (`ORTHOLOGY.source` hält beide Quellen auseinander).
- ***E. coli* → Mensch:** **1.580 menschliche Genpaare** sind über Orthologe von einem *E. coli*-SL-Paar gestützt; keines
  davon ist beim Menschen als SL bekannt. Das sind **neue Hypothesen**, 1.260 davon mit zwei nicht essentiellen Genen.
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
  Haupt-Isoform keiner Entrez-ID zugeordnet (3.618 Zeilen der Ratten-Datei, 91 der *E. coli*-Datei). `load.py` ordnet
  sie über die UniProt-/RefSeq-ID zu, die BioGRID beim Gen führt (1.086 bzw. 54 Zeilen). Übrig bleiben 2.532 bzw. 37
  Zeilen, z.B. CSK ↔ CSK_RAT (Isoform B4DMZ0 steht nicht in BioGRID). Bei der Ratte gleichen die NCBI-Orthologe das
  aus; bei *E. coli* fehlen diese 37 weiterhin, weil NCBI keine Bakterien enthält.
- **`score_max` gilt pro Art, nicht pro Spezies:** Die Grenze −20 stammt aus den *E. coli*-Studien. Beim Menschen
  zählen damit B4GALT1–B4GALT3 und SLC39A9–TRAPPC13 (Han K 2017, Score −24,6 / −24,3) als SL, obwohl deren Skala eine
  andere ist; die übrigen ~9.400 menschlichen MI:2373-Messungen zählen nicht. Abhilfe wäre `score_max` pro Spezies
  (siehe ERD.md, „Offene Punkte“).
- **Zwei Quellen für die Ratte:** NCBI ist nicht in der Angabe genannt (offene Frage, siehe 8). NCBI-Dateien ändern sich
  täglich; reproduzierbar ist der Stand nur über das Download-Datum.
- **Symbole:** Ratten-Gene ohne Entrez-ID (nur aus OMA, 196 Gene) tragen die OMA-Kennung als Symbol. 166 menschliche
  Gene, die nur NCBI nennt und die weder in BioGRID noch in der Essentialitätsliste stehen, tragen ihre Entrez-ID als
  Symbol; keines davon kommt in einem SL-Paar vor.
- **BioGRID ist unvollständig** (siehe Plausibilität) und beim Menschen fast nur aus Krebszelllinien.

## 6. Bedienung

Siehe [`README.md`](../README.md), Abschnitte „Datenbank starten“ und „Daten laden und abfragen“. Kurzfassung:

```
data/install.sh                                # Rohdaten
cp .env.example .env && docker compose up -d   # Oracle 23ai Free in Docker
sql/schema/ddl.sql -> sql/schema/seed.sql -> load/load.py -> sql/api/views.sql -> sql/api/sl_api.sql
                   -> sql/tests/test_load.sql (nur PASS)   (load.py --no-ncbi: Orthologe nur aus OMA)
SELECT * FROM TABLE(sl_api.get_sl_partners('KRAS')) WHERE target_essential = 'N';
```

Tests: `test_constraints.sql` (31 Prüfungen) und `test_load.sql` (56 Prüfungen) geben nur `PASS` aus.
`test_load_unit.py` (34 Unit-Tests für die Parser und den Abgleich in `load.py`) braucht weder Datenbank noch
Rohdaten: `.venv/bin/python -m unittest discover -s load -p 'test_*.py'`.

## 7. Verantwortlichkeiten

> **Vom Team zu bestätigen.** Vorbefüllt aus der Git-Historie, die die Arbeitsteilung nicht vollständig zeigt
> (Besprechungen, Recherche, Fragen an die Auftraggeberin fehlen).

| Person (Git) | Aufgaben |
|---|---|
| nhaiderhtl | Datenanalyse pro Spezies (Notebook, HTML-Bericht), ERD und Wahrscheinlichkeitsmodell, Lade-Skript, Views, Funktion, Insight-Abfragen, diese Dokumentation (mit Unterstützung durch Claude Code) |
| julian / Julian Mostbauer | `data/install.sh` und `data/clean.sh` (Daten-Download, fester Ordner für BioGRID 5.0.263), `.gitignore`, ERD-Überarbeitung, Datenbank in Docker (`docker-compose.yml`, `.env.example`), ein eigenes Lade-Skript `load_data.py` (beim Zusammenführen durch `load.py` ersetzt; seine Analyse der *E. coli*-Scores steht in `ERD.md`), Code-Reviews und Merges |
| jbrunnerhtl | Fragensammlung (`questions.md`, `notes.md`), DDL, Seed- und Constraint-Tests (`ddl.sql`, `seed.sql`, `test_constraints.sql`), OpenSpec-Planung |

## 8. Offene Fragen an die Auftraggeberin

- Sollen die Rohdaten (~1,1 GB) ins Abgabe-ZIP, oder genügt `data/install.sh`?
- Dürfen wir **NCBI Orthologs** als zweite Ortholog-Quelle neben OMA verwenden? Mit OMA allein lassen sich nur 603
  der 2.216 menschlichen SL-Paare auf die Ratte abbilden (KRAS fehlt ganz). Falls nein: `load.py --no-ncbi`.
- Die Ratte hat in BioGRID keine genetischen Interaktionen: Ist es in Ordnung, dass sie nur als Ziel der Übertragung
  dient, oder sollen wir eine weitere Spezies (z.B. Hefe mit vielen SL-Daten) aufnehmen?
- Ist die Grenze Score ≤ −20 für *E. coli* als „SL“ sinnvoll?
- Soll die Wahrscheinlichkeit nur Spezies zählen, in denen beide Gene ein Ortholog haben (anderer Nenner)?
