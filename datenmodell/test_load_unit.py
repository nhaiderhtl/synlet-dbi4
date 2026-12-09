"""
Unit-Tests für load.py: Parser, Gen-Abgleich und Lese-Funktionen. Ohne Datenbank, ohne Rohdaten (die Lese-Funktionen
bekommen kleine Testdateien). Die Beispielwerte sind aus den echten Dateien kopiert.

    .venv/bin/python -m unittest discover -s datenmodell -p 'test_*.py' -v

Ergänzt test_load.sql (prüft die geladene Datenbank).
"""

import os
import tempfile
import unittest

import load as ld
from load import ECOLI, HUMAN, RAT

# Eine Zeile der E. coli-W3110-MITAB (MI:2373, Seite B ohne Swiss-Prot) und eine der Mensch-MITAB, wie in den Dateien
ECOLI_ROW = ("entrez gene/locuslink:12931104\tentrez gene/locuslink:12930870\t"
             "biogrid:4260098|entrez gene/locuslink:minC|entrez gene/locuslink:Y75_p1148|uniprot/swiss-prot:P18196|"
             "refseq:YP_489443\t"
             "biogrid:4259864|entrez gene/locuslink:thyA|entrez gene/locuslink:Y75_p2779|"
             "refseq:YP_491010\t"
             "-\tentrez gene/locuslink:ECK2822(gene name synonym)|entrez gene/locuslink:JW2795(gene name synonym)\t"
             "psi-mi:\"MI:0254\"(genetic interference)\t\"Babu M (2011)\"\tpubmed:21685956\t"
             "taxid:316407\ttaxid:316407\t"
             "psi-mi:\"MI:2373\"(\"negative genetic interaction (sensu biogrid)\")\tpsi-mi:\"MI:0463\"(biogrid)\t"
             "biogrid:1108752\tscore:-20.0000002").split("\t")

HUMAN_ROW = ("entrez gene/locuslink:2683\tentrez gene/locuslink:8703\t"
             "biogrid:108950|entrez gene/locuslink:B4GALT1|uniprot/swiss-prot:P15291|refseq:NP_001488\t"
             "biogrid:114246|entrez gene/locuslink:B4GALT3|uniprot/swiss-prot:O60512|refseq:NP_001186803|"
             "refseq:NP_003770\t"
             "entrez gene/locuslink:B4GAL-T1(gene name synonym)|entrez gene/locuslink:GT1(gene name synonym)\t"
             "entrez gene/locuslink:beta4Gal-T3(gene name synonym)\t"
             "psi-mi:\"MI:0254\"(genetic interference)\t\"Han K (2017)\"\tpubmed:28319085\t"
             "taxid:9606\ttaxid:9606\t"
             "psi-mi:\"MI:2373\"(\"negative genetic interaction (sensu biogrid)\")\tpsi-mi:\"MI:0463\"(biogrid)\t"
             "biogrid:2538532\tscore:-24.621").split("\t")

# BRCA1-PARP1 aus der SL-Datei 5.0.263 (37 Spalten)
SL_ROW = ["2342182", "142", "672", "106652", "107140", "RP11-125A15.2", "-", "PARP1", "BRCA1",
          "ADPRT|ADPRT 1|PARP-1", "BRCAI|FANCS|RNF53", "Synthetic Lethality", "genetic", "Srivas R (2016)",
          "PUBMED:27453043", "9606", "9606", "High Throughput", "-", "-",
          "Chemo-genetic screen with siRNAs|Drug: Olaparib|HeLa cervical cancer cell line", "-", "BIOGRID",
          "P09874", "A0A024R3T8", "NP_001609", "P38398", "E9PFZ0|A0A024R1V0", "NP_009229|NP_009225",
          "HP:0001507", "Growth abnormality", "phenotype", "BTO:0000567", "HeLa cell", "-",
          "Homo sapiens", "Homo sapiens"]
SL_HEADER = ["#BioGRID Interaction ID"] + [f"col{i}" for i in range(1, 37)]

OMA_HEADER = ("Entrez Gene HUMAN,Entrez Gene {g},OMA ID HUMAN,OMA ID {g},Canonical ID HUMAN,Canonical ID {g},"
              "Orthology Type,OMA Group,Distance,Score")


class TempFiles(unittest.TestCase):
    """Testdateien in einem temporären Ordner; stats wird vor jedem Test geleert."""

    def setUp(self):
        ld.stats.clear()
        self._dir = tempfile.TemporaryDirectory()
        self.addCleanup(self._dir.cleanup)

    def file(self, name, lines):
        path = os.path.join(self._dir.name, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")
        return path


# ---------------------------------------------------------------------------------------------------------------------
# Parser
# ---------------------------------------------------------------------------------------------------------------------

class MitabFieldTest(unittest.TestCase):
    def test_values_by_prefix(self):
        self.assertEqual(ld.mitab_values(ECOLI_ROW[2], "uniprot/swiss-prot:"), ["P18196"])
        self.assertEqual(ld.mitab_values(ECOLI_ROW[2], "refseq:"), ["YP_489443"])
        self.assertEqual(ld.mitab_values(ECOLI_ROW[2], "entrez gene/locuslink:"), ["minC", "Y75_p1148"])
        self.assertEqual(ld.mitab_values(ECOLI_ROW[3], "uniprot/swiss-prot:"), [])
        self.assertEqual(ld.mitab_values("-", "refseq:"), [])

    def test_synonyms(self):
        self.assertEqual(ld.mitab_synonyms(ECOLI_ROW[5]), ["ECK2822", "JW2795"])
        self.assertEqual(ld.mitab_synonyms("-"), [])
        self.assertEqual(ld.mitab_synonyms("entrez gene/locuslink:La/SSB(gene name synonym)"), ["La/SSB"])

    def test_taxid(self):
        self.assertEqual(ld.taxid("taxid:316407"), "316407")
        self.assertEqual(ld.taxid("taxid:9606(human)"), "9606")
        self.assertEqual(ld.taxid("9606"), "9606")

    def test_mi_code(self):
        self.assertEqual(ld.mi_code(ECOLI_ROW[11]), "MI:2373")
        self.assertEqual(ld.mi_code('psi-mi:"MI:0915"(physical association)'), "MI:0915")
        self.assertIsNone(ld.mi_code("-"))

    def test_score(self):
        self.assertAlmostEqual(ld.parse_score(ECOLI_ROW[14]), -20.0000002)
        self.assertAlmostEqual(ld.parse_score("score:-24.621"), -24.621)
        self.assertAlmostEqual(ld.parse_score("score:1.5e-05"), 1.5e-05)
        self.assertIsNone(ld.parse_score("-"))

    def test_publication(self):
        self.assertEqual(ld.parse_pubmed(ECOLI_ROW[8]), 21685956)
        self.assertEqual(ld.parse_pubmed("PUBMED:27453043"), 27453043)
        self.assertIsNone(ld.parse_pubmed("DOI:10.1000/xyz"))
        self.assertEqual(ld.parse_author(ECOLI_ROW[7]), ("Babu M", 2011))
        self.assertEqual(ld.parse_author("Srivas R (2016)"), ("Srivas R", 2016))
        self.assertEqual(ld.parse_author("Babu M"), ("Babu M", None))
        self.assertEqual(ld.parse_author(""), (None, None))
        self.assertEqual(ld.parse_author("-"), (None, None))

    def test_species_of(self):
        for strain in ("83333", "316407", "511145"):          # E. coli K-12, W3110 (BioGRID), MG1655
            self.assertEqual(ld.species_of(strain), ECOLI)
        self.assertEqual(ld.species_of("9606"), HUMAN)
        self.assertEqual(ld.species_of(" 10116 "), RAT)
        self.assertIsNone(ld.species_of("559292"))              # Hefe

    def test_gene_key(self):
        self.assertEqual(ld.mitab_gene_key(HUMAN_ROW, 0, HUMAN), "2683")
        self.assertEqual(ld.mitab_gene_key(ECOLI_ROW, 0, ECOLI), "P18196")  # E. coli über Swiss-Prot
        self.assertIsNone(ld.mitab_gene_key(ECOLI_ROW, 1, ECOLI))           # thyA ohne Swiss-Prot

    def test_unversioned(self):
        self.assertEqual(ld.unversioned("NP_060741.3"), "NP_060741")
        self.assertEqual(ld.unversioned("A0A8I6ANY2"), "A0A8I6ANY2")


class SlFieldTest(unittest.TestCase):
    def test_throughput(self):
        self.assertEqual(ld.throughput("High Throughput"), "HTP")
        self.assertEqual(ld.throughput("Low Throughput"), "LTP")
        self.assertIsNone(ld.throughput("High Throughput|Low Throughput"))
        self.assertIsNone(ld.throughput("-"))

    def test_cell_lines(self):
        self.assertEqual(ld.cell_lines(SL_ROW[20]), "HeLa")
        self.assertEqual(ld.cell_lines("CRISPR GI screen|Cell Line:  HELA|Negative Selection"), "HeLa")
        self.assertEqual(ld.cell_lines("synthetic lethality with K-Ras mutant in DLD1 cells.|... in HCT116 cells."),
                         "DLD-1, HCT116")
        self.assertIsNone(ld.cell_lines("RNAi screen"))
        self.assertIsNone(ld.cell_lines("-"))

    def test_number(self):
        self.assertEqual(ld.parse_number("-3.5"), -3.5)
        for text in ("-", "", None, "nan", "inf"):
            self.assertIsNone(ld.parse_number(text), text)


# ---------------------------------------------------------------------------------------------------------------------
# Gene und Abgleich über UniProt/RefSeq
# ---------------------------------------------------------------------------------------------------------------------

class GenesXrefTest(unittest.TestCase):
    def setUp(self):
        ld.stats.clear()
        self.genes = ld.Genes()

    def test_unique_match_ignores_version(self):
        self.genes.add_xref(HUMAN, "3326", "NP_001258899")
        self.assertEqual(self.genes.by_xref(HUMAN, "NP_001258899.1", ld.stats["t"]), "3326")

    def test_ambiguous_match_stays_unresolved(self):
        for entrez in ("1", "2"):
            self.genes.add_xref(HUMAN, entrez, "NP_000001.1")
        self.assertIsNone(self.genes.by_xref(HUMAN, "NP_000001.2", ld.stats["t"]))
        self.assertEqual(ld.stats["t"]["UniProt/RefSeq passt auf mehrere Gene"], 1)

    def test_same_gene_twice_is_unique(self):
        self.genes.add_xref(HUMAN, "7298", "P04818")
        self.genes.add_xref(HUMAN, "7298", "P04818")
        self.assertEqual(self.genes.by_xref(HUMAN, "P04818", ld.stats["t"]), "7298")

    def test_no_match(self):
        self.genes.add_xref(HUMAN, "7298", "P04818")
        self.genes.add_xref(HUMAN, "7298", "-")                   # "-" wird nicht gemerkt
        for canonical in ("", None, "-", "Q99999"):
            self.assertIsNone(self.genes.by_xref(HUMAN, canonical, ld.stats["t"]), canonical)
        self.assertIsNone(self.genes.by_xref(RAT, "P04818", ld.stats["t"]))   # andere Spezies

    def test_get_creates_once(self):
        g = self.genes.get(HUMAN, "7298")
        self.assertIs(self.genes.get(HUMAN, "7298"), g)
        self.assertEqual((g["id_type"], g["aliases"]), ("ENTREZ", {("ENTREZ", "7298")}))
        self.assertEqual(self.genes.get(ECOLI, "P0A884")["id_type"], "UNIPROT")
        self.assertEqual(self.genes.get(RAT, "RATNO00071", id_type="OMA")["aliases"], {("OMA", "RATNO00071")})
        self.assertEqual(len(self.genes), 3)


class FinishGenesTest(unittest.TestCase):
    def setUp(self):
        ld.stats.clear()

    def test_symbols_by_source(self):
        genes = ld.Genes()
        human = genes.get(HUMAN, "7298")
        rat = genes.get(RAT, "24525")
        ecoli = genes.get(ECOLI, "P0A884")
        ecoli["fallback"] = "thyA_w3110"
        nameless = genes.get(RAT, "RATNO00071", id_type="OMA")
        nameless["fallback"] = "A0A8I6ANY2"
        ld.finish_genes(
            genes,
            human_info={"7298": {"symbol": "TYMS", "synonyms": ["TS"], "uniprot": ["P04818"]}},
            rat_info={"24525": {"symbol": "Kras_biogrid", "synonyms": []}},
            rat_ncbi={"24525": {"symbol": "Kras", "synonyms": ["Kras2"]}},
            uni_info={"P0A884": {"symbol": "thyA", "bnum": "b2827", "entrez": ["947498"]}},
            essential={"7298": "Y"})
        self.assertEqual((human["symbol"], human["essential"]), ("TYMS", "Y"))
        self.assertIn(("UNIPROT", "P04818"), human["aliases"])
        self.assertEqual(rat["symbol"], "Kras")                          # NCBI vor BioGRID
        self.assertIn(("SYNONYM", "Kras2"), rat["aliases"])
        self.assertEqual(ecoli["symbol"], "thyA")                        # UniProt-Tabelle vor BioGRID (W3110)
        self.assertTrue({("ENTREZ", "947498"), ("SYNONYM", "b2827"), ("SYNONYM", "thyA_w3110")} <= ecoli["aliases"])
        self.assertEqual(nameless["symbol"], "A0A8I6ANY2")               # Ersatzwert
        self.assertEqual(ld.stats["gene"]["Symbol aus Ersatzwert"], 1)

    def test_symbol_fallback_and_length(self):
        genes = ld.Genes()
        g = genes.get(HUMAN, "999999")
        long_name = genes.get(HUMAN, "1")
        long_name["symbol"] = "X" * 60
        ld.finish_genes(genes, {}, {}, {}, {}, {})
        self.assertEqual(g["symbol"], "999999")                          # ohne Namen: die ID
        self.assertEqual(len(long_name["symbol"]), ld.MAX_SYMBOL)

    def test_alias_rows_one_owner_per_id(self):
        genes = ld.Genes()
        a = genes.get(HUMAN, "1")
        b = genes.get(HUMAN, "2")
        a["symbol"], b["symbol"] = "AAA", "BBB"
        a["aliases"] |= {("UNIPROT", "P00001"), ("SYNONYM", "AAA"), ("SYNONYM", "old")}
        b["aliases"] |= {("UNIPROT", "P00001"), ("ENTREZ", "1")}       # gehört schon Gen 1
        rows = ld.alias_rows(genes, {(HUMAN, "1"): 1, (HUMAN, "2"): 2})
        self.assertEqual(sorted(rows), [(1, "ENTREZ", "1"), (1, "SYNONYM", "old"), (1, "UNIPROT", "P00001"),
                                        (2, "ENTREZ", "2")])
        self.assertEqual(ld.stats["gene_alias"]["UNIPROT schon bei anderem Gen"], 1)
        self.assertEqual(ld.stats["gene_alias"]["ENTREZ schon bei anderem Gen"], 1)


# ---------------------------------------------------------------------------------------------------------------------
# Interaktionen: Seed bestimmt die Arten, SL-Datei und MITAB werden zusammengeführt
# ---------------------------------------------------------------------------------------------------------------------

class InteractionCollectorTest(unittest.TestCase):
    def setUp(self):
        ld.stats.clear()
        self.genes, self.pubs, self.interactions = ld.Genes(), {}, []

    def collect(self, row, types, file_key="human"):
        ld.interaction_collector(file_key, self.genes, self.pubs, self.interactions, types)(row)

    def test_type_in_seed_is_loaded(self):
        self.collect(HUMAN_ROW, {"MI:2373": 3})
        it, = self.interactions
        self.assertEqual((it["src"], it["taxon"], it["a"], it["b"], it["mi"]),
                         ("2538532", HUMAN, (HUMAN, "2683"), (HUMAN, "8703"), "MI:2373"))
        self.assertAlmostEqual(it["score"], -24.621)
        self.assertEqual(self.pubs, {28319085: ("Han K", 2017)})
        self.assertEqual(len(self.genes), 2)
        self.assertEqual(ld.stats["human"]["MI:2373 geladen"], 1)

    def test_type_not_in_seed_is_skipped(self):
        self.collect(HUMAN_ROW, {"MI:2370": 1, "MI:2369": 2})
        self.assertEqual((self.interactions, len(self.genes)), ([], 0))
        self.assertEqual(ld.stats["human"]["Art nicht in INTERACTION_TYPE"], 1)

    def test_other_species_and_self(self):
        cross = list(HUMAN_ROW)
        cross[10] = "taxid:10116"
        self.collect(cross, {"MI:2373": 3})
        self_pair = list(HUMAN_ROW)
        self_pair[1] = self_pair[0]
        self.collect(self_pair, {"MI:2373": 3})
        self.assertEqual(self.interactions, [])
        self.assertEqual(ld.stats["human"]["MI:2373 andere Spezies"], 1)
        self.assertEqual(ld.stats["human"]["MI:2373 Gen mit sich selbst"], 1)

    def test_ecoli_needs_swissprot_on_both_sides(self):
        self.collect(ECOLI_ROW, {"MI:2373": 3}, "ecoli")
        self.assertEqual(self.interactions, [])
        self.assertEqual(ld.stats["ecoli"]["MI:2373 ohne Entrez-ID bzw. Accession"], 1)

    def test_ecoli_keeps_w3110_ids(self):
        row = list(ECOLI_ROW)
        row[3] += "|uniprot/swiss-prot:P0A884"
        self.collect(row, {"MI:2373": 3}, "ecoli")
        it, = self.interactions
        self.assertEqual((it["taxon"], it["a"], it["b"]), (ECOLI, (ECOLI, "P18196"), (ECOLI, "P0A884")))
        thya = self.genes.get(ECOLI, "P0A884")
        self.assertEqual(thya["fallback"], "thyA")
        self.assertIn(("ENTREZ", "12930870"), thya["aliases"])          # W3110-Entrez als Alias

    def test_merge_duplicates(self):
        sl = {"src": "2342182", "file": "sl", "mi": "MI:2370", "score": None, "throughput": "HTP", "cell": "HeLa",
              "pubmed": 27453043}
        mitab = {"src": "2342182", "file": "human", "mi": "MI:2370", "score": 1.5, "throughput": None,
                 "cell": None, "pubmed": 27453043}
        other = dict(mitab, src="999")
        no_id_1, no_id_2 = dict(mitab, src=None), dict(mitab, src=None)
        ld.stats["human"]["MI:2370 geladen"] = 2
        kept = ld.merge_duplicates([sl, mitab, other, no_id_1, no_id_2])
        self.assertEqual([k["src"] for k in kept], ["2342182", "999", None, None])
        self.assertEqual((kept[0]["throughput"], kept[0]["cell"], kept[0]["score"]), ("HTP", "HeLa", 1.5))
        self.assertEqual(ld.stats["human"]["MI:2370 geladen"], 1)
        self.assertEqual(ld.stats["human"]["MI:2370 schon in SL-Datei, zusammengeführt"], 1)


# ---------------------------------------------------------------------------------------------------------------------
# Lese-Funktionen mit kleinen Testdateien
# ---------------------------------------------------------------------------------------------------------------------

class SlFileTest(TempFiles):
    def sl_file(self):
        yeast = list(SL_ROW)
        yeast[0], yeast[16] = "1", "559292"
        self_pair = list(SL_ROW)
        self_pair[0], self_pair[2] = "2", "142"
        return self.file("sl.tsv", ["\t".join(r) for r in (SL_HEADER, SL_ROW, yeast, self_pair)])

    def test_reads_human_row(self):
        genes, pubs, interactions = ld.Genes(), {}, []
        ld.read_sl_file(self.sl_file(), genes, pubs, interactions, {"MI:2370": 1})
        it, = interactions
        self.assertEqual((it["src"], it["a"], it["b"], it["mi"], it["throughput"], it["cell"], it["score"]),
                         ("2342182", (HUMAN, "142"), (HUMAN, "672"), "MI:2370", "HTP", "HeLa", None))
        self.assertEqual(pubs, {27453043: ("Srivas R", 2016)})
        brca1 = genes.get(HUMAN, "672")
        self.assertEqual(brca1["symbol"], "BRCA1")
        self.assertTrue({("SYNONYM", "FANCS"), ("UNIPROT", "P38398")} <= brca1["aliases"])
        self.assertEqual(genes.by_xref(HUMAN, "NP_009225.1", ld.stats["t"]), "672")   # RefSeq für OMA gemerkt
        self.assertEqual(genes.by_xref(HUMAN, "E9PFZ0", ld.stats["t"]), "672")        # TrEMBL ebenso
        self.assertEqual(ld.stats["sl"]["andere Spezies"], 1)
        self.assertEqual(ld.stats["sl"]["Gen mit sich selbst"], 1)

    def test_skipped_without_mi2370_in_seed(self):
        interactions = []
        ld.read_sl_file(self.sl_file(), ld.Genes(), {}, interactions, {"MI:2373": 3})
        self.assertEqual(interactions, [])


class LookupFileTest(TempFiles):
    def test_uniprot_ecoli(self):
        path = self.file("uniprot.tsv", [
            "Entry\tEntry Name\tGene Names (primary)\tGene Names (ordered locus)\tGeneID\tRefSeq",
            "P0A6Z3\tHTPG_ECOLI\thtpG\tb0473 JW0462\t67173516;93776977;945099;\tNP_415006.1;WP_000678201.1;"])
        acc_by_id, acc_by_entrez, info = ld.read_uniprot_ecoli(path)
        for key in ("HTPG_ECOLI", "P0A6Z3", "NP_415006", "WP_000678201"):
            self.assertEqual(acc_by_id[key], "P0A6Z3", key)
        self.assertEqual(acc_by_entrez["945099"], "P0A6Z3")
        self.assertEqual(info["P0A6Z3"], {"symbol": "htpG", "bnum": "b0473",
                                          "entrez": ["67173516", "93776977", "945099"]})

    def test_essential(self):
        path = self.file("ess.tsv", [
            "Gene ID\tEssentiality (determined from multiple datasets)\tData Source",
            "122809\tNon-essential\tPMID:26472758", "672\tEssential\tPMID:1", "5\tConditional\tPMID:1"])
        self.assertEqual(ld.read_essential(path), {"122809": "N", "672": "Y", "5": None})

    def test_rat_gene_info(self):
        path = self.file("rat.tsv", [
            "#tax_id\tGeneID\tSymbol\tLocusTag\tSynonyms\tdbXrefs",
            "10116\t24525\tKras\t-\tK-ras|Kras2|c-Ki-ras|p21\tRGD:2981",
            "10116\t29261\tTyms\t-\t-\tRGD:3926",
            "9606\t3845\tKRAS\t-\t-\t-"])
        info = ld.read_rat_gene_info(path)
        self.assertEqual(info, {"24525": {"symbol": "Kras", "synonyms": ["K-ras", "Kras2", "c-Ki-ras", "p21"]},
                                "29261": {"symbol": "Tyms", "synonyms": []}})


class OrthologFileTest(TempFiles):
    def test_ncbi_rat_both_directions(self):
        path = self.file("ncbi.tsv", ["#tax_id\tGeneID\trelationship\tOther_tax_id\tOther_GeneID",
                                      "9606\t3845\tOrtholog\t10116\t24525",
                                      "10116\t24525\tOrtholog\t9606\t3845",
                                      "9606\t1\tOrtholog\t10090\t2"])
        pairs, human_with_rat = ld.read_ncbi_rat(path, ld.Genes())
        self.assertEqual(pairs, {((HUMAN, "3845"), (RAT, "24525"), "NCBI")})
        self.assertEqual(human_with_rat, {"3845"})
        self.assertEqual(ld.stats["ncbi_rat"]["doppelt"], 1)
        self.assertEqual(ld.stats["ncbi_rat"]["andere Spezies"], 1)

    def test_oma_rat(self):
        path = self.file("oma_rat.csv", [
            OMA_HEADER.format(g="RATNO"),
            "7298,29261,HUMAN1,RATNO1,TYMS_HUMAN,TYMS_RAT,1:1,,1,1",           # beide Entrez
            ",29261,HUMAN2,RATNO1,NP_001062.2,TYMS_RAT,1:1,,1,1",            # Mensch über RefSeq -> 7298, doppelt
            "1445,,HUMAN3,RATNO3,CSK_HUMAN,CSK_RAT,1:1,,1,1",                # Ratte ohne Entrez, NCBI kennt CSK
            "2,,HUMAN4,RATNO4,A2M_HUMAN,A0A8I6ANY2,1:1,,1,1",                # Ratte über OMA-ID
            ",5,HUMAN5,RATNO5,B4DMZ0,ABC_RAT,1:1,,1,1"])                     # Mensch nicht zuzuordnen
        genes = ld.Genes()
        genes.add_xref(HUMAN, "7298", "NP_001062")
        pairs = ld.read_oma_rat(path, genes, ncbi_human={"1445"})
        self.assertEqual(pairs, {((HUMAN, "7298"), (RAT, "29261"), "OMA"),
                                 ((HUMAN, "2"), (RAT, "RATNO4"), "OMA")})
        self.assertEqual(genes.get(RAT, "RATNO4")["id_type"], "OMA")
        self.assertEqual(genes.get(RAT, "RATNO4")["fallback"], "A0A8I6ANY2")
        self.assertIn(("OMA", "HUMAN2"), genes.get(HUMAN, "7298")["aliases"])
        s = ld.stats["oma_rat"]
        self.assertEqual((s["Mensch über UniProt/RefSeq zugeordnet"], s["doppelt"],
                          s["Ratte ohne Entrez-ID, NCBI kennt Ortholog"], s["Ratte ohne Entrez-ID, über OMA-ID geführt"],
                          s["Mensch ohne Entrez-ID, nicht zuzuordnen"]), (1, 1, 1, 1, 1))

    def test_oma_ecoli(self):
        path = self.file("oma_ecoli.csv", [
            OMA_HEADER.format(g="ECOLI"),
            ",93776977,HUMAN85033,ECOLI00437,NP_001258899.1,HTPG_ECOLI,m:1,,90.0,1707.79",   # HSP90AB1 über RefSeq
            ",945099,HUMAN85033,ECOLI00437,NP_001258899.1,HTPG_ECOLI,m:1,,90.0,1707.79",     # 2. Entrez: doppelt
            "3320,93776977,HUMAN21278,ECOLI00437,HS90A_HUMAN,HTPG_ECOLI,m:1,,90.0,1735.93",
            "7298,947498,HUMAN1,ECOLI1,TYMS_HUMAN,NP_417302.1,1:1,,1,1",                     # E. coli über RefSeq
            "7298,945099,HUMAN1,ECOLI2,TYMS_HUMAN,UNKNOWN_ECOLI,1:1,,1,1",                   # über Entrez
            "7298,1,HUMAN1,ECOLI3,TYMS_HUMAN,NOPE_ECOLI,1:1,,1,1"])                          # nicht im ID-Mapping
        genes = ld.Genes()
        genes.add_xref(HUMAN, "3326", "NP_001258899")
        acc_by_id = {"HTPG_ECOLI": "P0A6Z3", "P0A6Z3": "P0A6Z3", "NP_417302": "P0A884", "P0A884": "P0A884"}
        pairs = ld.read_oma_ecoli(path, genes, acc_by_id, {"945099": "P0A6Z3"})
        self.assertEqual(pairs, {((HUMAN, "3326"), (ECOLI, "P0A6Z3"), "OMA"),
                                 ((HUMAN, "3320"), (ECOLI, "P0A6Z3"), "OMA"),
                                 ((HUMAN, "7298"), (ECOLI, "P0A884"), "OMA"),
                                 ((HUMAN, "7298"), (ECOLI, "P0A6Z3"), "OMA")})
        s = ld.stats["oma_ecoli"]
        self.assertEqual(s["Mensch über UniProt/RefSeq zugeordnet"], 2)
        self.assertEqual(s["doppelt (mehrere Entrez-IDs je Protein)"], 1)
        self.assertEqual(s["E. coli-Protein nicht im ID-Mapping"], 1)


if __name__ == "__main__":
    unittest.main()
