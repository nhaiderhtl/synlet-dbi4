#!/usr/bin/env python3
"""
Load the raw data downloaded by ./install.sh into the Oracle schema from datenmodell/ddl.sql.

Order:  ddl.sql -> seed.sql -> python3 load_data.py     (see README.md, "Daten laden")

What gets loaded is driven by the seed:
  - SPECIES           only genes, interactions and orthologs of these species (NCBI taxon IDs)
  - INTERACTION_TYPE  only interactions whose PSI-MI code is listed there

Sources (all relative to the project folder, or --data-dir):
  BIOGRID-ORGANISM-*.mitab/*.mitab.txt.csv                    interactions, gene symbols, synonyms, UniProt IDs
  BIOGRID-SYSTEM-<v>.tab3/...Synthetic_Lethality-<v>...csv    SL interactions (+ throughput, cell line), v = 5.0.263
  OMA-Orthology/OMA-Pairs-<GENOME1>-<GENOME2>.csv             orthologs
  Essentiality/G-HumanEssential.tsv                           is_essential of human genes
  ID-Mapping/UniProt-ECOLI-MG1655.tsv                         E. coli: UniProt accession <-> name, symbol, Entrez

Genes are identified per species by one natural ID: Entrez Gene ID, for E. coli the UniProt accession (BioGRID's
E. coli data is strain W3110, OMA uses MG1655; only the UniProt accession is the same in both strains).
No OMA pair is lost: an OMA protein without that ID is matched to a known gene via its UniProt/RefSeq ID (index
built from BioGRID), otherwise it becomes a gene keyed by its OMA ID. The OMA orthology type is kept.

The script first reads everything into memory, then inserts all rows in ONE transaction (all or nothing), and at
the end prints how many rows each table got and how many source rows were dropped, by source and reason.

Connection: APP_USER, APP_USER_PASSWORD, ORACLE_DSN from the environment or from .env (see .env.example).

Usage:  python3 load_data.py            load everything (tables must be empty: run ddl.sql + seed.sql first)
        python3 load_data.py --check    only test the connection and print the seeded species

Requires the python-oracledb package (thin mode, no Oracle client needed): pip install -r requirements.txt
"""

import argparse
import csv
import glob
import os
import re
import sys
import time
from collections import Counter
from decimal import Decimal, InvalidOperation

SL_VERSION = "5.0.263"  # pinned like in install.sh (the assignment names this version)

# Bacterial strains are merged into one species (BioGRID: W3110 / MG1655 / BW2952, OMA: MG1655).
TAXON_ALIASES = {316407: 83333, 511145: 83333, 595496: 83333}

# Natural gene ID per species; every species not listed here uses Entrez.
KEY_TYPE = {83333: "UNIPROT"}

# OMA genome codes in the OMA file names -> NCBI taxon.
OMA_GENOMES = {"HUMAN": 9606, "RATNO": 10116, "ECOLI": 83333}

ESSENTIALITY_TAXON = 9606  # G-HumanEssential.tsv is human only
SL_FILE_TYPE = "MI:2370"  # rows of the SL file that are not in MITAB get this type

DATA_TABLES = ("GENE", "GENE_ALIAS", "PUBLICATION", "INTERACTION", "ORTHOLOGY")
SEED_TABLES = ("SPECIES", "INTERACTION_TYPE")
ALL_TABLES = ("SPECIES", "GENE", "GENE_ALIAS", "INTERACTION_TYPE", "PUBLICATION", "INTERACTION", "ORTHOLOGY")
IDENTITY_COLUMNS = {"GENE": "gene_id", "PUBLICATION": "publication_id", "INTERACTION": "interaction_id",
                    "ORTHOLOGY": "orthology_id"}

# Column widths from ddl.sql (VARCHAR2 in bytes)
MAX_SYMBOL, MAX_ALIAS, MAX_AUTHOR, MAX_CELL_LINE, MAX_SOURCE_ID = 50, 100, 200, 100, 50

BATCH_SIZE = 10_000


class LoadError(Exception):
    """Expected failure with a message for the user (no traceback)."""


# ---------------------------------------------------------------------------------------------------------------------
# Field parsers (pure functions, tested in test_load_data.py)
# ---------------------------------------------------------------------------------------------------------------------

def clean(value):
    """Strip; BioGRID's '-' and '' mean 'no value' -> None."""
    if value is None:
        return None
    value = value.strip()
    return None if value in ("", "-") else value


def pipe_list(value):
    """'a|b|-' -> ['a', 'b']"""
    return [v for v in (clean(x) for x in (value or "").split("|")) if v]


def parse_taxid(value):
    """'taxid:9606' or 'taxid:9606(human)' -> 9606; also plain '9606' (tab3)."""
    m = re.search(r"(-?\d+)", value or "")
    return int(m.group(1)) if m else None


def parse_mi(value):
    """'psi-mi:"MI:2373"("negative genetic interaction (sensu biogrid)")' -> 'MI:2373'"""
    m = re.search(r'"?(MI:\d+)"?', value or "")
    return m.group(1) if m else None


def parse_entrez(value):
    """'entrez gene/locuslink:6416' -> '6416'; tab3 '6416' -> '6416'."""
    value = clean(value)
    if value is None:
        return None
    value = value.rsplit(":", 1)[-1]
    return value if value.isdigit() else None


def parse_interaction_id(value):
    """'biogrid:2327796' -> '2327796'"""
    value = clean(value)
    if value is None:
        return None
    return value.split("|")[0].rsplit(":", 1)[-1]


def parse_score(value):
    """MITAB 'score:-20.0000002' -> Decimal('-20.0000002'); tab3 '-3.5' -> Decimal; '-' / missing -> None."""
    value = clean(value)
    if value is None:
        return None
    m = re.search(r"score:\s*([-+0-9.eE]+)", value)
    text = m.group(1) if m else value
    try:
        return Decimal(text)
    except InvalidOperation:
        return None


def parse_pubmed(value):
    """'pubmed:24895130' / 'PUBMED:12686605' -> 24895130; other identifiers (DOI ...) -> None."""
    m = re.search(r"pubmed:(\d+)", value or "", re.IGNORECASE)
    return int(m.group(1)) if m else None


def parse_author(value):
    """'"Babu M (2011)"' -> ('Babu M', 2011); 'Babu M' -> ('Babu M', None); '' / '-' -> (None, None)."""
    value = clean((value or "").strip().strip('"'))
    if value is None:
        return None, None
    m = re.match(r"^(.*?)\s*\((\d{4})\)$", value)
    if m:
        return (clean(m.group(1)), int(m.group(2)))
    return value, None


def parse_alt_ids(value):
    """
    MITAB 'Alt IDs Interactor': 'biogrid:112315|entrez gene/locuslink:MAP2K4|entrez gene/locuslink:SYSNAME|
    uniprot/swiss-prot:P45985|refseq:NP_003001'
    -> (symbol, systematic_name, [uniprot accessions], [refseq IDs]). The first locuslink entry is BioGRID's
    official symbol, the second (if any) the systematic name.
    """
    names, uniprot, refseq = [], [], []
    for entry in pipe_list(value):
        prefix, _, ident = entry.partition(":")
        if prefix == "entrez gene/locuslink":
            names.append(ident)
        elif prefix == "uniprot/swiss-prot":
            uniprot.append(ident)
        elif prefix == "refseq":
            refseq.append(ident)
    symbol = names[0] if names else None
    systematic = names[1] if len(names) > 1 else None
    return symbol, systematic, uniprot, refseq


def unversioned(value):
    """'NP_060741.3' -> 'NP_060741'; accessions without version stay as they are."""
    return value.split(".", 1)[0] if value else value


UNIPROT_ACCESSION = re.compile(r"^([OPQ][0-9][A-Z0-9]{3}[0-9]|[A-NR-Z][0-9]([A-Z][A-Z0-9]{2}[0-9]){1,2})$")


def is_uniprot_accession(value):
    return bool(value and UNIPROT_ACCESSION.match(value))


ORTHOLOG_TYPES = {"1:1": 0, "1:n": 1, "m:1": 1, "m:n": 2}  # rank: lower = more specific


def parse_ortholog_type(value):
    value = clean(value)
    return value if value in ORTHOLOG_TYPES else None


def flip_ortholog_type(value):
    """Type seen from the other gene: '1:n' <-> 'm:1'."""
    return {"1:n": "m:1", "m:1": "1:n"}.get(value, value)


def more_specific_type(old, new):
    """Of two orthology types keep the more specific one (1:1 before 1:n / m:1 before m:n; NULL last)."""
    if old is None:
        return new
    if new is None:
        return old
    return new if ORTHOLOG_TYPES[new] < ORTHOLOG_TYPES[old] else old


def parse_synonyms(value):
    """MITAB 'Aliases': 'entrez gene/locuslink:JNKK(gene name synonym)|...' -> ['JNKK', ...]"""
    result = []
    for entry in pipe_list(value):
        if entry.endswith("(gene name synonym)"):
            entry = entry[: -len("(gene name synonym)")]
            result.append(entry.partition(":")[2] if ":" in entry else entry)
    return [s for s in (clean(x) for x in result) if s]


def parse_throughput(value):
    """'High Throughput' -> 'HTP', 'Low Throughput' -> 'LTP', both or unknown -> None."""
    value = clean(value)
    return {"High Throughput": "HTP", "Low Throughput": "LTP"}.get(value)


def parse_cell_line(value):
    """tab3 'Qualifications': '...|Cell Line:  HELA|...' -> 'HELA'"""
    m = re.search(r"Cell Line:\s*([^|]+)", value or "")
    return clean(m.group(1)) if m else None


def parse_essential(value):
    """'Essential' -> 'Y', 'Non-essential' -> 'N', else None."""
    return {"essential": "Y", "non-essential": "N"}.get((value or "").strip().lower())


def parse_geneids(value):
    """UniProt table 'GeneID': '45138670;5061497;' -> ['45138670', '5061497']"""
    return [g for g in (x.strip() for x in (value or "").split(";")) if g.isdigit()]


def nbytes(value):
    return len(value.encode("utf-8"))


def species_of(taxon, species_ids):
    """NCBI taxon (incl. strain aliases) -> species_id from the seed, or None if not loaded."""
    if taxon is None:
        return None
    return species_ids.get(TAXON_ALIASES.get(taxon, taxon))


def key_type_of(taxon):
    return KEY_TYPE.get(TAXON_ALIASES.get(taxon, taxon), "ENTREZ")


# ---------------------------------------------------------------------------------------------------------------------
# In-memory model
# ---------------------------------------------------------------------------------------------------------------------

class Gene:
    __slots__ = ("gene_id", "species_id", "key_type", "key", "symbols", "essential", "aliases")

    def __init__(self, gene_id, species_id, key_type, key):
        self.gene_id = gene_id
        self.species_id = species_id
        self.key_type = key_type
        self.key = key
        self.symbols = {}  # source -> symbol (first one seen per source)
        self.essential = None
        self.aliases = {(key_type, key)}

    def add_alias(self, alias_type, value):
        value = clean(value)
        if value:
            self.aliases.add((alias_type, value))

    def set_symbol(self, source, symbol):
        symbol = clean(symbol)
        if symbol and source not in self.symbols:
            self.symbols[source] = symbol

    def symbol(self, too_long):
        """Pick the symbol by source priority; fallback: Entrez ID (E. coli: first Entrez, else the accession;
        OMA-keyed genes: OMA canonical ID, else the OMA ID)."""
        order = {"UNIPROT": ("UNIPROT", "SL", "MITAB"), "OMA": ("SL", "MITAB", "OMA")}.get(self.key_type,
                                                                                          ("SL", "MITAB"))
        for source in order:
            symbol = self.symbols.get(source)
            if symbol is None:
                continue
            if nbytes(symbol) <= MAX_SYMBOL:
                return symbol
            too_long[source] += 1
        if self.key_type == "ENTREZ":
            return self.key
        entrez = sorted(v for t, v in self.aliases if t == "ENTREZ")
        return entrez[0] if entrez else self.key


class Genes:
    """All genes, keyed by (species_id, natural ID). IDs are assigned on creation."""

    def __init__(self):
        self.by_key = {}
        self.next_id = 1

    def get(self, species_id, key):
        return self.by_key.get((species_id, key))

    def get_or_create(self, species_id, key_type, key):
        gene = self.by_key.get((species_id, key))
        if gene is None:
            gene = Gene(self.next_id, species_id, key_type, key)
            self.next_id += 1
            self.by_key[(species_id, key)] = gene
        return gene

    def __iter__(self):
        return iter(self.by_key.values())

    def __len__(self):
        return len(self.by_key)


class IdMapping:
    """E. coli UniProt table: lookups from OMA's IDs to the UniProt accession."""

    def __init__(self):
        self.accessions = set()
        self.by_name = {}  # THRC_ECOLI -> P00934
        self.by_entrez = {}  # MG1655 Entrez -> accession
        self.by_refseq = {}  # NP_414889 (no version) -> accession

    def choose(self, accessions):
        """Of several UniProt accessions prefer one that is in the table."""
        for acc in accessions:
            if acc in self.accessions:
                return acc
        return accessions[0] if accessions else None

    def resolve_oma(self, canonical_id, entrez):
        """OMA E. coli side -> accession: entry name, accession itself, RefSeq, Entrez via GeneID; else None."""
        if canonical_id in self.by_name:
            return self.by_name[canonical_id]
        if canonical_id in self.accessions:
            return canonical_id
        if canonical_id and unversioned(canonical_id) in self.by_refseq:
            return self.by_refseq[unversioned(canonical_id)]
        return self.by_entrez.get(entrez) if entrez else None


class Data:
    def __init__(self, species_ids, type_ids):
        self.species_ids = species_ids  # taxon -> species_id
        self.type_ids = type_ids  # 'MI:2370' -> type_id
        self.genes = Genes()
        self.idmap = IdMapping()
        self.interactions = {}  # source_record_id -> dict
        self.mitab_seen = set()  # every BioGRID interaction ID seen in MITAB (loaded or dropped)
        self.publications = {}  # pubmed -> (author, year), first seen wins
        self.orthologs = {}  # (gene_id_1, gene_id_2) -> [gene_id_1, species_id_1, gene_id_2, species_id_2, type]
        self.xref = {}  # (species_id, UniProt accession / RefSeq without version) -> set of genes (from BioGRID)
        self.oma_proteins = {}  # how an OMA protein was resolved -> set of (genome, OMA ID)
        self.dropped = Counter()  # (source, reason) -> rows
        self.symbol_too_long = Counter()
        self.merged = 0  # SL-file rows merged into a MITAB row (not a loss)

    def drop(self, source, reason, n=1):
        self.dropped[(source, reason)] += n

    def add_xref(self, gene, value):
        value = clean(value)
        if value:
            self.xref.setdefault((gene.species_id, unversioned(value)), set()).add(gene)


# ---------------------------------------------------------------------------------------------------------------------
# Readers
# ---------------------------------------------------------------------------------------------------------------------

def read_idmapping(path, data):
    """E. coli UniProt table -> one gene per accession (symbol = gene_primary) + lookup tables for OMA."""
    species_id = data.species_ids.get(83333)
    if species_id is None:
        return
    with open(path, encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            acc = clean(row["Entry"])
            if not acc:
                continue
            gene = data.genes.get_or_create(species_id, "UNIPROT", acc)
            gene.set_symbol("UNIPROT", row.get("Gene Names (primary)"))
            for locus in (row.get("Gene Names (ordered locus)") or "").split():
                gene.add_alias("SYNONYM", locus)
            entrez_ids = parse_geneids(row.get("GeneID"))
            for e in entrez_ids:
                gene.add_alias("ENTREZ", e)
                data.idmap.by_entrez.setdefault(e, acc)
            for refseq in (row.get("RefSeq") or "").split(";"):
                if clean(refseq):
                    data.idmap.by_refseq.setdefault(unversioned(refseq.strip()), acc)
            data.idmap.accessions.add(acc)
            name = clean(row.get("Entry Name"))
            if name:
                data.idmap.by_name[name] = acc


def read_essentiality(path, data):
    species_id = data.species_ids.get(ESSENTIALITY_TAXON)
    source = "Essentiality"
    if species_id is None:
        data.drop(source, "Spezies nicht im Seed", sum(1 for _ in open(path, encoding="utf-8")) - 1)
        return
    with open(path, encoding="utf-8", newline="") as f:
        for row in csv.reader(f, delimiter="\t"):
            if row[0] == "Gene ID":
                continue
            entrez = parse_entrez(row[0])
            essential = parse_essential(row[1] if len(row) > 1 else None)
            if entrez is None or essential is None:
                data.drop(source, "keine ID / unbekannter Wert")
                continue
            data.genes.get_or_create(species_id, "ENTREZ", entrez).essential = essential


def mitab_gene(data, cache, taxon, id_field, alt_field, alias_field):
    """Gene of one MITAB side (created + harvested on first sight), or None (species not loaded / no ID)."""
    cache_key = (taxon, id_field)
    if cache_key in cache:
        return cache[cache_key]
    gene = None
    species_id = species_of(taxon, data.species_ids)
    if species_id is not None:
        symbol, systematic, uniprot, refseq = parse_alt_ids(alt_field)
        entrez = parse_entrez(id_field)
        key_type = key_type_of(taxon)
        key = data.idmap.choose(uniprot) if key_type == "UNIPROT" else entrez
        if key:
            gene = data.genes.get_or_create(species_id, key_type, key)
            gene.set_symbol("MITAB", symbol)
            gene.add_alias("ENTREZ", entrez)
            gene.add_alias("SYNONYM", systematic)
            for acc in uniprot:
                gene.add_alias("UNIPROT", acc)
            for xref in uniprot + refseq:
                data.add_xref(gene, xref)
            for syn in parse_synonyms(alias_field):
                gene.add_alias("SYNONYM", syn)
    cache[cache_key] = gene
    return gene


def check_pair(data, source, type_id, taxon_a, taxon_b, gene_a, gene_b):
    """Common filter for MITAB and SL rows. Returns True if the pair can be loaded, else counts the reason."""
    if type_id is None:
        data.drop(source, "Art nicht im Seed")
        return False
    sp_a, sp_b = species_of(taxon_a, data.species_ids), species_of(taxon_b, data.species_ids)
    if sp_a is None or sp_b is None:
        data.drop(source, "Spezies nicht im Seed")
        return False
    if sp_a != sp_b:
        data.drop(source, "verschiedene Spezies")
        return False
    if gene_a is None or gene_b is None:
        data.drop(source, "keine ID")
        return False
    if gene_a is gene_b:
        data.drop(source, "Selbst-Interaktion")
        return False
    return True


def add_interaction(data, source_id, type_id, gene_a, gene_b, pubmed, author, year, throughput, score, cell_line):
    if gene_a.gene_id > gene_b.gene_id:
        gene_a, gene_b = gene_b, gene_a
    if pubmed is not None and pubmed not in data.publications:
        data.publications[pubmed] = (author, year)
    data.interactions[source_id] = {
        "species_id": gene_a.species_id, "gene_a": gene_a.gene_id, "gene_b": gene_b.gene_id, "type_id": type_id,
        "pubmed": pubmed, "throughput": throughput, "score": score, "cell_line": cell_line,
    }


def read_mitab(path, data, progress):
    source = "MITAB " + re.sub(r"^BIOGRID-ORGANISM-|-[\d.]+\.mitab\.txt\.csv$", "", os.path.basename(path))
    gene_cache, type_cache = {}, {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for n, line in enumerate(f, 1):
            if n % 250_000 == 0:
                progress(f"    {n:,} Zeilen ...")
            if line.startswith("#"):
                continue
            c = line.rstrip("\n").split("\t")
            if len(c) < 15:
                data.drop(source, "Zeile unvollständig")
                continue
            taxon_a, taxon_b = parse_taxid(c[9]), parse_taxid(c[10])
            # genes are harvested from every row (all types), for symbols and synonyms
            gene_a = mitab_gene(data, gene_cache, taxon_a, c[0], c[2], c[4])
            gene_b = mitab_gene(data, gene_cache, taxon_b, c[1], c[3], c[5])

            source_id = parse_interaction_id(c[13])
            if source_id in data.mitab_seen:
                data.drop(source, "schon in anderer MITAB-Datei")
                continue
            data.mitab_seen.add(source_id)
            if c[11] not in type_cache:
                type_cache[c[11]] = data.type_ids.get(parse_mi(c[11]))
            type_id = type_cache[c[11]]
            if not check_pair(data, source, type_id, taxon_a, taxon_b, gene_a, gene_b):
                continue
            author, year = parse_author(c[7])
            add_interaction(data, source_id, type_id, gene_a, gene_b, parse_pubmed(c[8]), author, year,
                            None, parse_score(c[14]), None)


def sl_gene(data, taxon, row, side):
    species_id = species_of(taxon, data.species_ids)
    if species_id is None:
        return None
    key_type = key_type_of(taxon)
    entrez = parse_entrez(row[f"Entrez Gene Interactor {side}"])
    uniprot = pipe_list(row[f"SWISS-PROT Accessions Interactor {side}"])
    key = data.idmap.choose(uniprot) if key_type == "UNIPROT" else entrez
    if not key:
        return None
    gene = data.genes.get_or_create(species_id, key_type, key)
    gene.set_symbol("SL", row[f"Official Symbol Interactor {side}"])
    gene.add_alias("ENTREZ", entrez)
    gene.add_alias("SYNONYM", row[f"Systematic Name Interactor {side}"])
    for acc in uniprot:
        gene.add_alias("UNIPROT", acc)
    for column in ("SWISS-PROT", "TREMBL", "REFSEQ"):
        for xref in pipe_list(row[f"{column} Accessions Interactor {side}"]):
            data.add_xref(gene, xref)
    for syn in pipe_list(row[f"Synonyms Interactor {side}"]):
        gene.add_alias("SYNONYM", syn)
    return gene


def read_sl(path, data):
    """SL file (tab3): adds throughput / cell line to MITAB rows, loads rows MITAB does not have as MI:2370."""
    source = f"SL {SL_VERSION}"
    sl_type = data.type_ids.get(SL_FILE_TYPE)
    with open(path, encoding="utf-8", errors="replace") as f:
        header = f.readline().rstrip("\n").lstrip("#").split("\t")
        for line in f:
            row = dict(zip(header, line.rstrip("\n").split("\t")))
            taxon_a = parse_taxid(row["Organism ID Interactor A"])
            taxon_b = parse_taxid(row["Organism ID Interactor B"])
            gene_a = sl_gene(data, taxon_a, row, "A")
            gene_b = sl_gene(data, taxon_b, row, "B")
            source_id = clean(row["BioGRID Interaction ID"])
            throughput = parse_throughput(row["Throughput"])
            cell_line = parse_cell_line(row["Qualifications"])

            existing = data.interactions.get(source_id)
            if existing is not None:  # merge into the MITAB row
                existing["throughput"] = existing["throughput"] or throughput
                existing["cell_line"] = existing["cell_line"] or cell_line
                if existing["score"] is None:
                    existing["score"] = parse_score(row["Score"])
                data.merged += 1
                continue
            if source_id in data.mitab_seen:
                data.drop(source, "in MITAB schon verworfen")
                continue
            if not check_pair(data, source, sl_type, taxon_a, taxon_b, gene_a, gene_b):
                continue
            author, year = parse_author(row["Author"])
            add_interaction(data, source_id, sl_type, gene_a, gene_b, parse_pubmed(row["Publication Source"]),
                            author, year, throughput, parse_score(row["Score"]), cell_line)


def oma_gene(data, genome, entrez, oma_id, canonical_id):
    """
    Gene of one OMA side (D13): natural ID (Entrez / E. coli accession); else the one BioGRID gene with this
    UniProt/RefSeq canonical ID; else a gene keyed by the OMA ID. None only if the row has no OMA ID at all.
    """
    taxon = OMA_GENOMES[genome]
    species_id = data.species_ids.get(taxon)
    key_type = key_type_of(taxon)
    entrez, oma_id, canonical = parse_entrez(entrez), clean(oma_id), clean(canonical_id)
    key = data.idmap.resolve_oma(canonical, entrez) if key_type == "UNIPROT" else entrez
    if key:
        gene, how = data.genes.get_or_create(species_id, key_type, key), "über Entrez/Accession"
    else:
        matches = data.xref.get((species_id, unversioned(canonical))) if canonical else None
        if matches and len(matches) == 1:
            gene, how = next(iter(matches)), "über UniProt/RefSeq einem Gen zugeordnet"
        elif oma_id:
            gene, how = data.genes.get_or_create(species_id, "OMA", oma_id), "neues Gen mit OMA-ID als Schlüssel"
            gene.set_symbol("OMA", canonical)
            if is_uniprot_accession(canonical):
                gene.add_alias("UNIPROT", canonical)
        else:
            return None
    gene.add_alias("OMA", oma_id)
    gene.add_alias("ENTREZ", entrez)
    data.oma_proteins.setdefault(how, set()).add((genome, oma_id))
    return gene


def read_oma(path, data):
    m = re.match(r"OMA-Pairs-([A-Z0-9]+)-([A-Z0-9]+)\.csv$", os.path.basename(path))
    g1, g2 = m.group(1), m.group(2)
    source = f"OMA {g1}-{g2}"
    with open(path, encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f))
    if g1 not in OMA_GENOMES or g2 not in OMA_GENOMES:
        data.drop(source, "OMA-Genom unbekannt", len(rows))
        return
    if data.species_ids.get(OMA_GENOMES[g1]) is None or data.species_ids.get(OMA_GENOMES[g2]) is None:
        data.drop(source, "Spezies nicht im Seed", len(rows))
        return
    for row in rows:
        a = oma_gene(data, g1, row[f"Entrez Gene {g1}"], row[f"OMA ID {g1}"], row[f"Canonical ID {g1}"])
        b = oma_gene(data, g2, row[f"Entrez Gene {g2}"], row[f"OMA ID {g2}"], row[f"Canonical ID {g2}"])
        if a is None or b is None:
            data.drop(source, "keine OMA-ID")
            continue
        otype = parse_ortholog_type(row.get("Orthology Type"))
        if a.species_id > b.species_id:
            a, b, otype = b, a, flip_ortholog_type(otype)
        pair = (a.gene_id, b.gene_id)
        existing = data.orthologs.get(pair)
        if existing is not None:  # several OMA protein pairs -> same gene pair: keep the most specific type
            existing[4] = more_specific_type(existing[4], otype)
            data.drop(source, "doppeltes Paar")
            continue
        data.orthologs[pair] = [a.gene_id, a.species_id, b.gene_id, b.species_id, otype]


# ---------------------------------------------------------------------------------------------------------------------
# Files, connection, preconditions
# ---------------------------------------------------------------------------------------------------------------------

def find_files(data_dir):
    """All input files; raises LoadError with a hint if something is missing."""
    def need(pattern, what):
        found = sorted(glob.glob(os.path.join(data_dir, pattern)))
        if not found:
            raise LoadError(f"{what} fehlt ({pattern}). Bitte ./install.sh ausführen.")
        return found

    sl_all = glob.glob(os.path.join(data_dir, "BIOGRID-SYSTEM-*.tab3",
                                   "BIOGRID-SYSTEM-Synthetic_Lethality-*.tab3.txt.csv"))
    sl = [p for p in sl_all if os.path.basename(p) == f"BIOGRID-SYSTEM-Synthetic_Lethality-{SL_VERSION}.tab3.txt.csv"]
    if not sl:
        versions = sorted({re.sub(r".*Lethality-(.+)\.tab3\.txt\.csv$", r"\1", p) for p in sl_all}) or ["keine"]
        raise LoadError(f"SL-Datei in Version {SL_VERSION} fehlt (gefunden: {', '.join(versions)}). "
                        f"Bitte ./install.sh --force ausführen.")
    return {
        "idmap": need(os.path.join("ID-Mapping", "UniProt-ECOLI-MG1655.tsv"), "E. coli ID-Mapping")[0],
        "essentiality": need(os.path.join("Essentiality", "G-HumanEssential.tsv"), "Essentialitätsdatei")[0],
        "mitab": need(os.path.join("BIOGRID-ORGANISM-*.mitab", "*.mitab.txt.csv"), "BioGRID-Organismus-Dateien"),
        "sl": sorted(sl)[0],
        "oma": need(os.path.join("OMA-Orthology", "OMA-Pairs-*.csv"), "OMA-Orthologe"),
    }


def read_env_file(path):
    """Minimal .env parser: KEY=VALUE lines, # comments, optional quotes. Environment variables win."""
    values = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, _, value = line.partition("=")
                values[key.strip()] = value.strip().strip('"').strip("'")
    values.update({k: v for k, v in os.environ.items() if k in ("APP_USER", "APP_USER_PASSWORD", "ORACLE_DSN")})
    return values


def connect(env):
    try:
        import oracledb
    except ImportError:
        raise LoadError("Python-Paket 'oracledb' fehlt: pip install -r requirements.txt") from None
    missing = [k for k in ("APP_USER", "APP_USER_PASSWORD", "ORACLE_DSN") if not env.get(k)]
    if missing:
        raise LoadError(f"Verbindungsdaten fehlen: {', '.join(missing)} (in .env setzen, Vorlage .env.example)")
    try:
        return oracledb.connect(user=env["APP_USER"], password=env["APP_USER_PASSWORD"], dsn=env["ORACLE_DSN"])
    except oracledb.Error as e:
        raise LoadError(f"Keine Verbindung zu {env['ORACLE_DSN']}: {e}") from None


def table_counts(cur, tables):
    counts = {}
    for t in tables:
        cur.execute(f"SELECT COUNT(*) FROM {t}")
        counts[t] = cur.fetchone()[0]
    return counts


def read_seed(cur):
    """Checks the preconditions in the database and returns ({taxon: species_id}, {mi_code: type_id})."""
    try:
        counts = table_counts(cur, ALL_TABLES)
    except Exception as e:  # noqa: BLE001 - e.g. ORA-00942 table missing
        raise LoadError(f"Schema fehlt oder ist unvollständig ({e}). Bitte zuerst ddl.sql und seed.sql ausführen.")
    filled = [t for t in DATA_TABLES if counts[t]]
    if filled:
        raise LoadError(f"Tabellen nicht leer: {', '.join(filled)}. Zum Neuladen erst ddl.sql und seed.sql ausführen.")
    empty = [t for t in SEED_TABLES if not counts[t]]
    if empty:
        raise LoadError(f"Spezies oder Interaktionsarten fehlen ({', '.join(empty)} leer). "
                        f"Bitte zuerst seed.sql ausführen.")
    cur.execute("SELECT ncbi_taxon_id, species_id FROM species")
    species_ids = {int(t): int(s) for t, s in cur}
    cur.execute("SELECT psi_mi_code, type_id FROM interaction_type")
    type_ids = {code: int(t) for code, t in cur}
    return species_ids, type_ids


# ---------------------------------------------------------------------------------------------------------------------
# Writing
# ---------------------------------------------------------------------------------------------------------------------

def build_rows(data):
    """Turns the in-memory model into row tuples for the 5 data tables (all checks done here, before INSERT)."""
    genes, aliases = [], []
    for g in data.genes:
        genes.append((g.gene_id, g.species_id, g.symbol(data.symbol_too_long), g.essential))
        for alias_type, value in sorted(g.aliases):
            if nbytes(value) > MAX_ALIAS:
                data.drop("Aliase", "zu lang (> 100 Byte)")
                continue
            aliases.append((g.gene_id, alias_type, value))

    used_pubmed = sorted({i["pubmed"] for i in data.interactions.values() if i["pubmed"] is not None})
    publication_ids = {p: n for n, p in enumerate(used_pubmed, 1)}
    publications = []
    for pubmed in used_pubmed:
        author, year = data.publications[pubmed]
        if author and nbytes(author) > MAX_AUTHOR:
            author = author.encode("utf-8")[:MAX_AUTHOR].decode("utf-8", "ignore")
        publications.append((publication_ids[pubmed], pubmed, author, year))

    interactions = []
    for n, (source_id, i) in enumerate(sorted(data.interactions.items(), key=lambda kv: int(kv[0])), 1):
        cell_line = i["cell_line"]
        if cell_line and nbytes(cell_line) > MAX_CELL_LINE:
            cell_line = cell_line.encode("utf-8")[:MAX_CELL_LINE].decode("utf-8", "ignore")
        interactions.append((n, i["species_id"], i["gene_a"], i["gene_b"], i["type_id"],
                             publication_ids.get(i["pubmed"]), source_id, i["throughput"], i["score"], cell_line))

    orthologs = [(n,) + tuple(row) for n, row in enumerate(sorted(data.orthologs.values(), key=lambda r: r[:4]), 1)]
    return {"GENE": genes, "GENE_ALIAS": aliases, "PUBLICATION": publications, "INTERACTION": interactions,
            "ORTHOLOGY": orthologs}


INSERTS = {
    "GENE": "INSERT INTO gene (gene_id, species_id, symbol, is_essential) VALUES (:1, :2, :3, :4)",
    "GENE_ALIAS": "INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (:1, :2, :3)",
    "PUBLICATION": "INSERT INTO publication (publication_id, pubmed_id, first_author, pub_year) "
                   "VALUES (:1, :2, :3, :4)",
    "INTERACTION": "INSERT INTO interaction (interaction_id, species_id, gene_a_id, gene_b_id, type_id, "
                   "publication_id, source_record_id, throughput, score, cell_line) "
                   "VALUES (:1, :2, :3, :4, :5, :6, :7, :8, :9, :10)",
    "ORTHOLOGY": "INSERT INTO orthology (orthology_id, gene_id_1, species_id_1, gene_id_2, species_id_2, "
                 "ortholog_type) VALUES (:1, :2, :3, :4, :5, :6)",
}


def input_sizes(table):
    """Explicit bind types, so batches whose first row has NULLs are typed correctly."""
    import oracledb
    num = oracledb.DB_TYPE_NUMBER
    return {
        "GENE": (num, num, MAX_SYMBOL, 1),
        "GENE_ALIAS": (num, 10, MAX_ALIAS),
        "PUBLICATION": (num, num, MAX_AUTHOR, num),
        "INTERACTION": (num, num, num, num, num, num, MAX_SOURCE_ID, 3, num, MAX_CELL_LINE),
        "ORTHOLOGY": (num, num, num, num, num, 3),
    }[table]


def write_all(conn, rows, progress):
    """All INSERTs in one transaction; on any error ROLLBACK and re-raise."""
    cur = conn.cursor()
    try:
        for table in DATA_TABLES:
            data = rows[table]
            for start in range(0, len(data), BATCH_SIZE):
                cur.setinputsizes(*input_sizes(table))
                cur.executemany(INSERTS[table], data[start:start + BATCH_SIZE])
            progress(f"    {table:<12} {len(data):>9,} Zeilen")
        conn.commit()
    except Exception:
        conn.rollback()
        raise


def advance_identities(conn):
    """After explicit IDs: move each identity past the highest ID (DDL -> only after COMMIT)."""
    cur = conn.cursor()
    for table, column in IDENTITY_COLUMNS.items():
        cur.execute(f"ALTER TABLE {table} MODIFY {column} GENERATED BY DEFAULT ON NULL AS IDENTITY "
                    f"(START WITH LIMIT VALUE)")


def report(cur, data):
    print("\n==> Zeilen je Tabelle")
    for table, count in table_counts(cur, ALL_TABLES).items():
        print(f"    {table:<17} {count:>9,}")
    print(f"\n    SL-Datei-Zeilen mit MITAB-Zeile zusammengeführt: {data.merged:,}")
    print("\n==> OMA-Proteine (je Genom), wie sie einem Gen zugeordnet wurden")
    for how, proteins in sorted(data.oma_proteins.items()):
        for genome, count in sorted(Counter(g for g, _ in proteins).items()):
            print(f"    {genome:<6} {how:<44} {count:>9,}")
    print("\n==> Nicht geladene Quellzeilen (je Quelle und Grund)")
    for (source, reason), count in sorted(data.dropped.items()):
        print(f"    {source:<38} {reason:<34} {count:>9,}")
    for source, count in sorted(data.symbol_too_long.items()):
        print(f"    {'Symbole (' + source + ')':<38} {'zu lang (> 50 Byte)':<34} {count:>9,}")
    fallback = sum(1 for g in data.genes if not g.symbols)  # OMA-keyed genes have their canonical ID as symbol
    print(f"    {'Gene':<38} {'kein Symbol, Fallback-ID':<34} {fallback:>9,}")


# ---------------------------------------------------------------------------------------------------------------------

def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description="Rohdaten in das Oracle-Schema laden (nach ddl.sql und seed.sql).")
    ap.add_argument("--check", action="store_true", help="nur Verbindung testen und Spezies ausgeben")
    ap.add_argument("--data-dir", default=here, help="Ordner mit den Daten von install.sh (Standard: Projektordner)")
    ap.add_argument("--env-file", default=os.path.join(here, ".env"), help="Verbindungsdaten (Standard: .env)")
    args = ap.parse_args(argv)

    started = time.time()

    def progress(msg):
        print(f"[{time.time() - started:6.1f}s] {msg}", flush=True)

    try:
        conn = connect(read_env_file(args.env_file))
        cur = conn.cursor()
        if args.check:
            cur.execute("SELECT ncbi_taxon_id, scientific_name, common_name FROM species ORDER BY species_id")
            print("Verbindung OK. Spezies im Seed:")
            for taxon, name, common in cur:
                print(f"    {taxon:>6}  {name} ({common})")
            return 0

        files = find_files(args.data_dir)
        species_ids, type_ids = read_seed(cur)
        progress(f"Seed: {len(species_ids)} Spezies, Interaktionsarten {', '.join(sorted(type_ids))}")
        data = Data(species_ids, type_ids)

        progress("Lese ID-Mapping und Essentialität ...")
        read_idmapping(files["idmap"], data)
        read_essentiality(files["essentiality"], data)
        for path in files["mitab"]:
            progress(f"Lese {os.path.basename(path)} ...")
            read_mitab(path, data, progress)
        progress(f"Lese {os.path.basename(files['sl'])} ...")
        read_sl(files["sl"], data)
        for path in files["oma"]:
            progress(f"Lese {os.path.basename(path)} ...")
            read_oma(path, data)

        rows = build_rows(data)
        progress("Schreibe in die Datenbank (eine Transaktion) ...")
        try:
            write_all(conn, rows, progress)
        except Exception as e:  # noqa: BLE001 - write_all already rolled back
            raise LoadError(f"Datenbankfehler, ROLLBACK, keine Daten gespeichert: {e}") from None
        progress("COMMIT. Setze Identity-Spalten weiter ...")
        try:
            advance_identities(conn)
        except Exception as e:  # noqa: BLE001 - data is committed; tell the user how to fix it by hand
            print(f"WARNUNG: Identity-Spalten nicht weitergesetzt ({e}). Die Daten sind geladen; manuell: "
                  f"ALTER TABLE <t> MODIFY <id> GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE)",
                  file=sys.stderr)
        report(cur, data)
        progress("Fertig.")
        return 0
    except LoadError as e:
        print(f"Abbruch: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
