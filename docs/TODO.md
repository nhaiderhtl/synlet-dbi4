# TODO

Der vollständige Ablauf steht in [`ARBEITSABLAUF.md`](ARBEITSABLAUF.md). Die Nummern unten entsprechen den Schritten dort.

## Datenmodell (Oracle SQL), Ziel: mutiertes Gen → SL-Ziele mit Wahrscheinlichkeit

- [x] ERD, generisch für jede Spezies, 6 Tabellen (`ERD.md`, `ERD.puml`)
- [ ] ERD im Team besprechen (Nenner der Wahrscheinlichkeit, `score_max` für *E. coli*)
- [x] DDL (`CREATE TABLE …` mit allen Constraints) für Oracle: `sql/schema/ddl.sql`, `seed.sql`, `test_constraints.sql`
- [x] Lade-Skript: Rohdaten → Tabellen (nur Mensch, Ratte, *E. coli* K-12): `load/load.py`
- [x] Views `v_gene_lookup`, `v_orthology`, `v_sl_pair`, `v_sl_support`, `v_sl_target`: `sql/api/views.sql`
- [x] Funktion „mutiertes Gen → SL-Partner“: `sl_api.get_sl_partners` (PL/SQL-Paket) in `sql/api/sl_api.sql`
- [x] Variante nach Evidenzstärke: `sl_api.get_sl_partners_ranked` (Throughput, dann Score; nur Evidenz beim Menschen)
- [x] Abfrage testen: bekannte Paare (BRCA1/2–PARP1, SMARCA4–SMARCA2) werden gefunden (`test_load.sql`, `queries.sql` Nr. 6)
- [x] Insight-Abfragen: `sql/queries/queries.sql`
- [ ] Projekt-Dokumentation `DOKUMENTATION.md`: Verantwortlichkeiten vom Team bestätigen lassen
- [ ] Bei der Auftraggeberin klären: Rohdaten ins Abgabe-ZIP? Ratte ohne genetische Interaktionen in Ordnung?
      NCBI Orthologs als zweite Quelle neben OMA erlaubt?

## Daten (Schritt 0)

- [x] BioGRID: SL-Datei (5.0.263, in `data/install.sh` fest eingestellt) und Organismus-Dateien (4.4.225) für Mensch, Ratte, *E. coli* K-12
- [x] OMA-Release festhalten (`OMA-Orthology/OMA-VERSION.txt`, aktuell `All.May2026`)
- [x] Orthologie: OMA-Paare Mensch ↔ Ratte und Mensch ↔ *E. coli* MG1655 (`oma_pairs.py`)
- [x] Essentialität Mensch: `G-HumanEssential.tsv`
- [x] ID-Brücke *E. coli* W3110 ↔ MG1655 über UniProt (`ID-Mapping/UniProt-ECOLI-MG1655.tsv`)
- [x] Zweite Orthologie-Quelle Ratte: NCBI Orthologs + NCBI gene_info (`NCBI-Orthology/`, Download-Datum in `NCBI-VERSION.txt`)

## Analyse

- [x] Schritt 1–2 (Daten einlesen, SL pro Spezies): in `load.py` und `queries.sql` Nr. 1
- [x] Schritt 1: *E. coli*-Gene über UniProt-Accession statt Symbol führen (in `load.py`)
- [x] Schritt 3: Orthologie-Tabelle aus OMA aufbereiten (in `load.py`; Ortholog-Typ über `v_orthology.n_orthologs`)
- [x] ~~Schritt 4/5: `gen_mapping.csv`, `paar_mapping.csv`~~ ersetzt durch die Views und `queries.sql` (Nr. 2–4)
- [x] Schritt 6: Kategorien (`queries.sql` Nr. 3 neue Hypothese, Nr. 4 Ratte testbar), bekannte Paare (Nr. 6).
      Die Kategorie „konserviert“ entfällt: kein Paar wird von zwei Spezies gestützt (`DOKUMENTATION.md`, Ergebnisse)
- [x] Ratten-Orthologe, die OMA verliert (CSK, FBXW7) oder nicht hat (KRAS): über NCBI Orthologs ergänzt
      (603 → 2.119 abbildbare SL-Paare, Begründung in `DOKUMENTATION.md`, „Ratten-Orthologe: untersuchte Wege“)
- [x] Ratten-Symbole aus NCBI gene_info (Kras statt Q66MH4)
- [ ] (nur falls NCBI nicht erlaubt ist) OMA-Isoformen über die OMA-API retten (Weg A in `DOKUMENTATION.md`,
      „Ratten-Orthologe: untersuchte Wege“); würde auch 91 *E. coli*-Zeilen retten

## Optional

- [ ] Krebsbezug von Gen A (COSMIC Cancer Gene Census / OncoKB) und Hemmbarkeit von Gen B (DGIdb)
- [ ] Essentialität pro Zelllinie (DepMap) statt Ja/Nein-Liste
- [ ] Zweite Orthologie-Quelle für *E. coli* (eggNOG), falls OMA zu wenig liefert
