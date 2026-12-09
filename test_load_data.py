"""
Unit tests for the parsers in load_data.py (no database needed).

    python3 -m unittest test_load_data -v

The sample values are copied from the real downloaded files.
"""

import unittest
from decimal import Decimal

import load_data as ld

# One W3110 MITAB row (E. coli MI:2373) and one human MITAB row, as in the files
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


class TaxonTest(unittest.TestCase):
    SPECIES = {9606: 1, 10116: 2, 83333: 3}

    def test_strains_map_to_k12(self):
        for strain in (83333, 511145, 316407, 595496):
            self.assertEqual(ld.species_of(strain, self.SPECIES), 3)

    def test_other_species_not_loaded(self):
        self.assertIsNone(ld.species_of(559292, self.SPECIES))  # yeast
        self.assertIsNone(ld.species_of(None, self.SPECIES))

    def test_key_type(self):
        self.assertEqual(ld.key_type_of(316407), "UNIPROT")
        self.assertEqual(ld.key_type_of(9606), "ENTREZ")
        self.assertEqual(ld.key_type_of(559292), "ENTREZ")  # any new species: Entrez

    def test_parse_taxid(self):
        self.assertEqual(ld.parse_taxid("taxid:316407"), 316407)
        self.assertEqual(ld.parse_taxid("taxid:9606(human)"), 9606)
        self.assertEqual(ld.parse_taxid("9606"), 9606)


class MitabTest(unittest.TestCase):
    def test_entrez(self):
        self.assertEqual(ld.parse_entrez(ECOLI_ROW[0]), "12931104")
        self.assertEqual(ld.parse_entrez("7298"), "7298")
        self.assertIsNone(ld.parse_entrez("-"))

    def test_alt_ids_with_uniprot(self):
        self.assertEqual(ld.parse_alt_ids(ECOLI_ROW[2]), ("minC", "Y75_p1148", ["P18196"], ["YP_489443"]))

    def test_alt_ids_without_uniprot(self):
        self.assertEqual(ld.parse_alt_ids(ECOLI_ROW[3]), ("thyA", "Y75_p2779", [], ["YP_491010"]))

    def test_alt_ids_symbol_only(self):
        value = "biogrid:112315|entrez gene/locuslink:MAP2K4|uniprot/swiss-prot:P45985|refseq:NP_003001"
        self.assertEqual(ld.parse_alt_ids(value), ("MAP2K4", None, ["P45985"], ["NP_003001"]))

    def test_synonyms(self):
        self.assertEqual(ld.parse_synonyms(ECOLI_ROW[5]), ["ECK2822", "JW2795"])
        self.assertEqual(ld.parse_synonyms("-"), [])
        self.assertEqual(ld.parse_synonyms("entrez gene/locuslink:La/SSB(gene name synonym)"), ["La/SSB"])

    def test_mi(self):
        self.assertEqual(ld.parse_mi(ECOLI_ROW[11]), "MI:2373")
        self.assertEqual(ld.parse_mi('psi-mi:"MI:0915"(physical association)'), "MI:0915")

    def test_score(self):
        self.assertEqual(ld.parse_score(ECOLI_ROW[14]), Decimal("-20.0000002"))
        self.assertEqual(ld.parse_score("score:-24.621"), Decimal("-24.621"))
        self.assertIsNone(ld.parse_score("-"))

    def test_publication(self):
        self.assertEqual(ld.parse_pubmed(ECOLI_ROW[8]), 21685956)
        self.assertEqual(ld.parse_author(ECOLI_ROW[7]), ("Babu M", 2011))
        self.assertEqual(ld.parse_author(""), (None, None))

    def test_interaction_id(self):
        self.assertEqual(ld.parse_interaction_id(ECOLI_ROW[13]), "1108752")


class SlFileTest(unittest.TestCase):
    def test_throughput(self):
        self.assertEqual(ld.parse_throughput("High Throughput"), "HTP")
        self.assertEqual(ld.parse_throughput("Low Throughput"), "LTP")
        self.assertIsNone(ld.parse_throughput("High Throughput|Low Throughput"))

    def test_cell_line(self):
        self.assertEqual(ld.parse_cell_line(
            "CRISPR GI screen|Cell Line:  HELA|Experimental Setup: Negative Selection"), "HELA")
        self.assertEqual(ld.parse_cell_line("CRISPR GI screen|Cell Line:T47D"), "T47D")
        self.assertIsNone(ld.parse_cell_line("RNAi screen"))
        self.assertIsNone(ld.parse_cell_line("-"))

    def test_score_and_publication(self):
        self.assertIsNone(ld.parse_score("-"))
        self.assertEqual(ld.parse_score("-3.5"), Decimal("-3.5"))
        self.assertEqual(ld.parse_pubmed("PUBMED:12686605"), 12686605)
        self.assertIsNone(ld.parse_pubmed("DOI:10.1000/xyz"))
        self.assertEqual(ld.parse_author("Goehring AS (2003)"), ("Goehring AS", 2003))

    def test_pipe_list(self):
        self.assertEqual(ld.pipe_list("PPF3|SHE5|formin BNI1|L000000190"),
                         ["PPF3", "SHE5", "formin BNI1", "L000000190"])
        self.assertEqual(ld.pipe_list("-"), [])


class OtherFilesTest(unittest.TestCase):
    def test_essential(self):
        self.assertEqual(ld.parse_essential("Essential"), "Y")
        self.assertEqual(ld.parse_essential("Non-essential"), "N")
        self.assertIsNone(ld.parse_essential("Essentiality (determined from multiple datasets)"))

    def test_geneids(self):
        self.assertEqual(ld.parse_geneids("45138670;5061497;93032982;"), ["45138670", "5061497", "93032982"])
        self.assertEqual(ld.parse_geneids(""), [])

    def test_oma_resolution(self):
        idmap = ld.IdMapping()
        idmap.accessions = {"P00934", "P0A884"}
        idmap.by_name = {"THRC_ECOLI": "P00934"}
        idmap.by_entrez = {"947498": "P0A884"}
        idmap.by_refseq = {"NP_414889": "P51025"}
        self.assertEqual(idmap.resolve_oma("THRC_ECOLI", "945198"), "P00934")  # entry name
        self.assertEqual(idmap.resolve_oma("P0A884", ""), "P0A884")  # bare accession
        self.assertEqual(idmap.resolve_oma("NP_999999.1", "947498"), "P0A884")  # via Entrez
        self.assertEqual(idmap.resolve_oma("NP_414889.1", ""), "P51025")  # via RefSeq, version ignored
        self.assertIsNone(idmap.resolve_oma("NP_415161.1", "1"))
        self.assertEqual(idmap.choose(["Q00000", "P0A884"]), "P0A884")  # prefer the one in the table


class OrthologyTest(unittest.TestCase):
    def test_unversioned(self):
        self.assertEqual(ld.unversioned("NP_060741.3"), "NP_060741")
        self.assertEqual(ld.unversioned("A0A8I6ANY2"), "A0A8I6ANY2")

    def test_uniprot_accession(self):
        for acc in ("A0A8I6ANY2", "P0A884", "Q6P2Q0"):
            self.assertTrue(ld.is_uniprot_accession(acc), acc)
        for other in ("NP_060741.3", "ENSRNOP00000090946.1", "TALDO_HUMAN", None):
            self.assertFalse(ld.is_uniprot_accession(other), other)

    def test_type(self):
        self.assertEqual(ld.parse_ortholog_type("m:n"), "m:n")
        self.assertIsNone(ld.parse_ortholog_type("2:2"))
        self.assertEqual(ld.flip_ortholog_type("1:n"), "m:1")
        self.assertEqual(ld.flip_ortholog_type("m:1"), "1:n")
        self.assertEqual(ld.flip_ortholog_type("1:1"), "1:1")

    def test_most_specific_type(self):
        self.assertEqual(ld.more_specific_type("m:n", "1:1"), "1:1")
        self.assertEqual(ld.more_specific_type("1:n", "m:n"), "1:n")
        self.assertEqual(ld.more_specific_type(None, "m:n"), "m:n")
        self.assertEqual(ld.more_specific_type("1:1", None), "1:1")

    def _data(self):
        data = ld.Data({9606: 1, 10116: 2, 83333: 3}, {})
        return data

    def test_oma_gene_resolution(self):
        data = self._data()
        human = data.genes.get_or_create(1, "ENTREZ", "7298")
        data.add_xref(human, "NP_001062.1")
        # 1) Entrez
        self.assertIs(ld.oma_gene(data, "HUMAN", "7298", "HUMAN00001", "TYMS_HUMAN"), human)
        # 2) no Entrez, RefSeq matches exactly one BioGRID gene
        self.assertIs(ld.oma_gene(data, "HUMAN", "", "HUMAN00002", "NP_001062.2"), human)
        # 3) nothing matches -> gene keyed by OMA ID, symbol = canonical ID, UNIPROT alias
        rat = ld.oma_gene(data, "RATNO", "", "RATNO00071", "A0A8I6ANY2")
        self.assertEqual((rat.key_type, rat.key, rat.species_id), ("OMA", "RATNO00071", 2))
        self.assertEqual(rat.symbol(ld.Counter()), "A0A8I6ANY2")
        self.assertIn(("UNIPROT", "A0A8I6ANY2"), rat.aliases)
        self.assertIn(("OMA", "HUMAN00002"), human.aliases)

    def test_ambiguous_match_creates_oma_gene(self):
        data = self._data()
        for entrez in ("1", "2"):
            data.add_xref(data.genes.get_or_create(1, "ENTREZ", entrez), "NP_000001")
        gene = ld.oma_gene(data, "HUMAN", "", "HUMAN00009", "NP_000001.1")
        self.assertEqual(gene.key_type, "OMA")


class GeneSymbolTest(unittest.TestCase):
    def test_priority_and_fallback(self):
        too_long = ld.Counter()
        human = ld.Gene(1, 1, "ENTREZ", "7298")
        self.assertEqual(human.symbol(too_long), "7298")  # fallback: Entrez
        human.set_symbol("MITAB", "TYMS_old")
        human.set_symbol("SL", "TYMS")
        self.assertEqual(human.symbol(too_long), "TYMS")  # SL file wins over MITAB

        ecoli = ld.Gene(2, 3, "UNIPROT", "P0A884")
        self.assertEqual(ecoli.symbol(too_long), "P0A884")  # no Entrez: accession
        ecoli.add_alias("ENTREZ", "947498")
        self.assertEqual(ecoli.symbol(too_long), "947498")
        ecoli.set_symbol("MITAB", "thyA_w3110")
        ecoli.set_symbol("UNIPROT", "thyA")
        self.assertEqual(ecoli.symbol(too_long), "thyA")  # UniProt table wins for E. coli

    def test_too_long_symbol_skipped(self):
        too_long = ld.Counter()
        g = ld.Gene(1, 1, "ENTREZ", "1")
        g.set_symbol("SL", "x" * 51)
        g.set_symbol("MITAB", "OK1")
        self.assertEqual(g.symbol(too_long), "OK1")
        self.assertEqual(too_long["SL"], 1)


if __name__ == "__main__":
    unittest.main()
