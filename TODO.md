# TODO

Der vollständige Ablauf steht in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md). Die Nummern unten entsprechen den Schritten dort.

## Datenmodell (Oracle SQL), Ziel: mutiertes Gen → SL-Ziele mit Wahrscheinlichkeit

- [x] ERD, generisch für jede Spezies, 7 Tabellen (`datenmodell/ERD.md`, `datenmodell/ERD.puml`)
- [ ] ERD im Team besprechen (Nenner der Wahrscheinlichkeit, `score_max` für *E. coli*)
- [x] DDL (`CREATE TABLE …` mit allen Constraints) für Oracle: `datenmodell/ddl.sql`, `seed.sql`, `test_constraints.sql`
- [x] Lade-Skript: Rohdaten → Tabellen (nur Mensch, Ratte, *E. coli* K-12): `datenmodell/load.py`
- [x] Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`, `v_sl_target`: `datenmodell/views.sql`
- [x] Funktion „mutiertes Gen → SL-Partner“: `get_sl_partners` in `datenmodell/sl_api.sql`
- [x] Variante nach Evidenzstärke: `get_sl_partners_ranked` (Throughput, dann Score; nur Evidenz beim Menschen)
- [x] Abfrage testen: bekannte Paare (BRCA1/2–PARP1, SMARCA4–SMARCA2) werden gefunden (`test_load.sql`, `queries.sql` Nr. 7)
- [x] Insight-Abfragen: `datenmodell/queries.sql`
- [ ] Projekt-Dokumentation `DOKUMENTATION.md`: Verantwortlichkeiten vom Team bestätigen lassen
- [ ] Bei der Auftraggeberin klären: Rohdaten ins Abgabe-ZIP? Ratte ohne genetische Interaktionen in Ordnung?
      NCBI Orthologs als zweite Quelle neben OMA erlaubt?

## Daten (Schritt 0)

- [x] BioGRID: SL-Datei (5.0.263, in `install.sh` fest eingestellt) und Organismus-Dateien (4.4.225) für Mensch, Ratte, *E. coli* K-12
- [x] OMA-Release festhalten (`OMA-Orthology/OMA-VERSION.txt`, aktuell `All.May2026`)
- [x] Orthologie: OMA-Paare Mensch ↔ Ratte und Mensch ↔ *E. coli* MG1655 (`oma_pairs.py`)
- [x] Essentialität Mensch: `G-HumanEssential.tsv`
- [x] ID-Brücke *E. coli* W3110 ↔ MG1655 über UniProt (`ID-Mapping/UniProt-ECOLI-MG1655.tsv`)
- [x] Zweite Orthologie-Quelle Ratte: NCBI Orthologs + NCBI gene_info (`NCBI-Orthology/`, Download-Datum in `NCBI-VERSION.txt`)

## Analyse

- [x] Schritt 1–2 (Daten einlesen, SL pro Spezies): `analysis/synthetic_lethality_analyse.ipynb`, Abschnitte 1–6
- [x] Schritt 1: *E. coli*-Gene über UniProt-Accession statt Symbol führen (in `load.py`)
- [x] Schritt 3: Orthologie-Tabelle aus OMA aufbereiten (in `load.py`; Ortholog-Typ über `v_orthology.n_orthologs`)
- [x] ~~Schritt 4/5: `gen_mapping.csv`, `paar_mapping.csv`~~ ersetzt durch die Views und `queries.sql` (Nr. 2–5)
- [x] Schritt 6: Kategorien (`queries.sql` Nr. 3 neue Hypothese, Nr. 4 konserviert/E. coli-Status, Nr. 5 Ratte
      testbar), bekannte Paare (Nr. 7)
- [x] Ratten-Orthologe, die OMA verliert (CSK, FBXW7) oder nicht hat (KRAS): über NCBI Orthologs ergänzt
      (603 → 2.119 abbildbare SL-Paare, `openspec/changes/archive/2026-12-09-add-ncbi-rat-orthologs/`)
- [x] Ratten-Symbole aus NCBI gene_info (Kras statt Q66MH4)
- [ ] (nur falls NCBI nicht erlaubt ist) OMA-Isoformen über die OMA-API retten (Weg A in
      `openspec/changes/archive/2026-12-09-add-ncbi-rat-orthologs/design.md`); würde auch 91 *E. coli*-Zeilen retten
- [ ] (optional) Abschnitt 7/8 des Notebooks auf die Datenbank umstellen, HTML-Bericht neu erzeugen

## Optional

- [ ] Krebsbezug von Gen A (COSMIC Cancer Gene Census / OncoKB) und Hemmbarkeit von Gen B (DGIdb)
- [ ] Essentialität pro Zelllinie (DepMap) statt Ja/Nein-Liste
- [ ] Zweite Orthologie-Quelle für *E. coli* (eggNOG), falls OMA zu wenig liefert
