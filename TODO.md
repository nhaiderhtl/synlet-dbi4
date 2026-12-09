# TODO

Der vollständige Ablauf steht in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md). Die Nummern unten entsprechen den Schritten dort.

## Datenmodell (Oracle SQL), Ziel: mutiertes Gen → SL-Ziele mit Wahrscheinlichkeit

- [x] ERD, generisch für jede Spezies, 7 Tabellen (`datenmodell/ERD.md`, `datenmodell/ERD.puml`)
- [ ] ERD im Team besprechen (Nenner der Wahrscheinlichkeit, `score_max` für *E. coli*)
- [x] DDL (`CREATE TABLE …` mit allen Constraints) für Oracle: `datenmodell/ddl.sql`, `seed.sql`, `test_constraints.sql`
- [x] Lade-Skripte: Rohdaten → Tabellen (nur Mensch, Ratte, *E. coli* K-12): `load_data.py`, Oracle in Docker
- [ ] Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`, `v_sl_target`
- [ ] Abfrage testen: bekannte Paare (BRCA1/2–PARP1, SMARCA4–SMARCA2) müssen oben stehen

## Daten (Schritt 0)

- [x] BioGRID: SL-Datei (5.0.263, fest wie in der Aufgabe) und Organismus-Dateien (4.4.225) für Mensch, Ratte, *E. coli* K-12
- [x] Orthologie: OMA-Paare Mensch ↔ Ratte und Mensch ↔ *E. coli* MG1655 (`oma_pairs.py`)
- [x] Essentialität Mensch: `G-HumanEssential.tsv`
- [x] ID-Brücke *E. coli* W3110 ↔ MG1655 über UniProt (`ID-Mapping/UniProt-ECOLI-MG1655.tsv`)

## Analyse

- [x] Schritt 1–2 (Daten einlesen, SL pro Spezies): `analysis/synthetic_lethality_analyse.ipynb`, Abschnitte 1–6
- [ ] Schritt 1: *E. coli*-Gene über UniProt-Accession statt Symbol führen
- [ ] Schritt 3: Orthologie-Tabelle aus OMA aufbereiten (Ortholog-Typ behalten, doppelte Zeilen entfernen)
- [ ] Schritt 4: `analysis/results/gen_mapping.csv` (inkl. Essentialität)
- [ ] Schritt 5: `analysis/results/paar_mapping.csv`, beide Richtungen (Mensch → Ratte/*E. coli*, *E. coli* → Mensch)
- [ ] Schritt 6: Kategorien vergeben, bekannte Paare prüfen (BRCA1/2–PARP1, SMARCA4–SMARCA2)
- [ ] Abschnitt 7/8 des Notebooks auf die neue Mapping-Tabelle umstellen, HTML-Bericht neu erzeugen

## Optional

- [ ] Krebsbezug von Gen A (COSMIC Cancer Gene Census / OncoKB) und Hemmbarkeit von Gen B (DGIdb)
- [ ] Essentialität pro Zelllinie (DepMap) statt Ja/Nein-Liste
- [ ] Zweite Orthologie-Quelle für *E. coli* (eggNOG), falls OMA zu wenig liefert
- [ ] SL-Datei (BioGRID 5.0.263) und Organismus-Dateien (4.4.225) auf dieselbe BioGRID-Version bringen
