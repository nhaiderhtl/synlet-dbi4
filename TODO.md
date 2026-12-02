# TODO

Der vollständige Ablauf steht in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md). Die Nummern unten entsprechen den Schritten dort.

## Daten (Schritt 0)

- [x] BioGRID: SL-Datei (5.0.x) und Organismus-Dateien (4.4.225) für Mensch, Ratte, *E. coli* K-12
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
- [ ] SL-Datei (BioGRID 5.0.x) und Organismus-Dateien (4.4.225) auf dieselbe BioGRID-Version bringen
