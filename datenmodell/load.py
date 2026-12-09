#!/usr/bin/env python3
"""
SynLet: Rohdaten (./install.sh) -> Oracle-Tabellen GENE, GENE_ALIAS, PUBLICATION, INTERACTION, ORTHOLOGY.

Reihenfolge:  ddl.sql -> seed.sql -> load.py -> views.sql -> sl_api.sql -> (optional) test_load.sql

Ablauf (siehe openspec/changes/archive/2026-12-09-load-data-and-views/design.md, D1-D7, und
openspec/changes/archive/2026-12-09-add-ncbi-rat-orthologs/design.md für die NCBI-Orthologe):
  1. prüfen, ob alle Rohdateien da sind (sonst Abbruch, bevor etwas geschrieben wird)
  2. alle Dateien lesen und im Speicher abgleichen (Gene über Entrez bzw. UniProt, nie über Namen)
  3. in EINER Transaktion: alte Daten löschen (DELETE), alles neu einfügen, COMMIT; bei Fehler ROLLBACK
  4. Identity-Spalten hinter die vergebenen IDs setzen
SPECIES und INTERACTION_TYPE (seed.sql) werden nur gelesen, nie verändert. Welche Interaktionsarten geladen werden,
bestimmt INTERACTION_TYPE: aus allen BioGRID-Dateien jede Zeile mit einer dort eingetragenen PSI-MI-Art.

Verbindung über Umgebungsvariablen ORACLE_DSN, APP_USER, APP_USER_PASSWORD (dieselben wie docker-compose.yml)
(oder eine Datei .env im Projektordner, Vorlage: .env.example).

Aufruf:  .venv/bin/python datenmodell/load.py              (Orthologe aus OMA + NCBI)
         .venv/bin/python datenmodell/load.py --no-ncbi    (nur OMA, wie in der Angabe)
"""

import csv
import math
import os
import re
import sys
import time
from collections import Counter, defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FILES = {
    "sl": "BIOGRID-SYSTEM-5.0.263.tab3/BIOGRID-SYSTEM-Synthetic_Lethality-5.0.263.tab3.txt.csv",
    "human": "BIOGRID-ORGANISM-4.4.225.mitab/BIOGRID-ORGANISM-Homo_sapiens-4.4.225.mitab.txt.csv",
    "rat": "BIOGRID-ORGANISM-4.4.225.mitab/BIOGRID-ORGANISM-Rattus_norvegicus-4.4.225.mitab.txt.csv",
    "ecoli": "BIOGRID-ORGANISM-4.4.225.mitab/BIOGRID-ORGANISM-Escherichia_coli_K12_W3110-4.4.225.mitab.txt.csv",
    "oma_rat": "OMA-Orthology/OMA-Pairs-HUMAN-RATNO.csv",
    "oma_ecoli": "OMA-Orthology/OMA-Pairs-HUMAN-ECOLI.csv",
    "uniprot": "ID-Mapping/UniProt-ECOLI-MG1655.tsv",
    "essential": "Essentiality/G-HumanEssential.tsv",
    "ncbi_rat": "NCBI-Orthology/NCBI-Orthologs-HUMAN-RATNO.tsv",
    "rat_gene_info": "NCBI-Orthology/Rattus_norvegicus.gene_info.tsv",
}

HUMAN, RAT, ECOLI = 9606, 10116, 83333          # NCBI-Taxonomie wie in seed.sql
# BioGRID-Taxon -> unsere Spezies; die E. coli-Stämme W3110 (BioGRID) und MG1655 (OMA) sind eine Spezies 83333
TAXON_OF = {str(HUMAN): HUMAN, str(RAT): RAT, str(ECOLI): ECOLI, "316407": ECOLI, "511145": ECOLI}
SL_FILE_TYPE = "MI:2370"                         # die SL-Datei enthält nur "Synthetic Lethality"

# Zelllinien in der Spalte "Qualifications" der SL-Datei (gleiche Liste wie im Notebook, Abschnitt 4.3)
CELL_LINES = [
    (r"T47D", "T47D"),
    (r"HELA", "HeLa"),
    (r"DLD-?1", "DLD-1"),
    (r"HCT-?116", "HCT116"),
    (r"PLC-PRF-5", "PLC/PRF/5"),
    (r"UM-SCC-47", "UM-SCC-47"),
]

MAX_SYMBOL, MAX_ALIAS, MAX_AUTHOR, MAX_CELL = 50, 100, 200, 100
BATCH = 10_000

csv.field_size_limit(sys.maxsize)
stats = defaultdict(Counter)                     # stats[datei][grund] = Anzahl


def log(msg):
    print(msg, flush=True)


# ---------------------------------------------------------------------------------------------------------------------
# Hilfsfunktionen zum Parsen
# ---------------------------------------------------------------------------------------------------------------------

def mitab_values(field, prefix):
    """'biogrid:1|entrez gene/locuslink:MINC|uniprot/swiss-prot:P18196' -> Werte mit diesem Präfix, in Reihenfolge."""
    if not field or field == "-":
        return []
    return [part[len(prefix):] for part in field.split("|") if part.startswith(prefix)]


def mitab_synonyms(field):
    """Aliases-Spalte: 'entrez gene/locuslink:HCKIE(gene name synonym)|...' -> ['HCKIE', ...]"""
    out = []
    for v in mitab_values(field, "entrez gene/locuslink:"):
        if v.endswith("(gene name synonym)"):
            out.append(v[: -len("(gene name synonym)")])
    return out


def taxid(field):
    return field.split(":", 1)[1].split("(")[0] if ":" in field else field


def mi_code(field):
    m = re.search(r"MI:\d+", field)
    return m.group(0) if m else None


def parse_author(text):
    """'Goehring AS (2003)' -> ('Goehring AS', 2003)"""
    text = (text or "").strip().strip('"')
    if not text or text == "-":
        return None, None
    m = re.match(r"^(.*?)\s*\((\d{4})\)\s*$", text)
    if m:
        return m.group(1)[:MAX_AUTHOR] or None, int(m.group(2))
    return text[:MAX_AUTHOR], None


def parse_pubmed(text):
    m = re.search(r"pubmed:(\d+)", text or "", flags=re.I)
    return int(m.group(1)) if m else None


def parse_score(text):
    m = re.search(r"score:(-?\d+(?:\.\d+)?(?:[eE]-?\d+)?)", text or "")
    return float(m.group(1)) if m else None


def parse_number(text):
    """TAB-3.0-Spalte 'Score': '-3.5' -> -3.5, '-' oder leer -> None."""
    try:
        value = float(text)
    except (TypeError, ValueError):
        return None
    return value if math.isfinite(value) else None


def throughput(text):
    has_high, has_low = "High Throughput" in text, "Low Throughput" in text
    if has_high and not has_low:
        return "HTP"
    if has_low and not has_high:
        return "LTP"
    return None                                  # beides oder unbekannt


def unversioned(value):
    """'NP_060741.3' -> 'NP_060741'; IDs ohne Version bleiben, wie sie sind."""
    return value.split(".", 1)[0]


def cell_lines(qualifications):
    found = [name for pat, name in CELL_LINES if re.search(pat, qualifications or "", flags=re.I)]
    return ", ".join(found)[:MAX_CELL] if found else None


# ---------------------------------------------------------------------------------------------------------------------
# Gene: Schlüssel (Taxon, externe ID) -> Gen-Datensatz
# ---------------------------------------------------------------------------------------------------------------------

class Genes:
    def __init__(self):
        self.by_key = {}                         # (taxon, ext_id) -> dict
        self.xref = defaultdict(set)             # (taxon, UniProt/RefSeq ohne Version) -> {ext_id} laut BioGRID

    def add_xref(self, taxon, ext_id, value):
        """UniProt-/RefSeq-ID eines Gens merken, damit OMA-Proteine ohne Entrez-ID zugeordnet werden können."""
        value = (value or "").strip()
        if value and value != "-":
            self.xref[(taxon, unversioned(value))].add(ext_id)

    def by_xref(self, taxon, canonical_id, s):
        """
        OMA-Protein ohne Entrez-ID -> Entrez-ID des einen BioGRID-Gens mit dieser UniProt-/RefSeq-ID (Canonical ID),
        sonst None. Passt die ID auf mehrere Gene, bleibt sie unaufgelöst (keine Raterei).
        """
        canonical_id = (canonical_id or "").strip()
        matches = self.xref.get((taxon, unversioned(canonical_id))) if canonical_id else None
        if not matches:
            return None
        if len(matches) > 1:
            s["UniProt/RefSeq passt auf mehrere Gene"] += 1
            return None
        return next(iter(matches))

    def get(self, taxon, ext_id, id_type=None):
        """
        Gen holen oder anlegen. ext_id: Entrez (Mensch, Ratte) bzw. UniProt-Accession (E. coli).
        Ausnahme: Ratten-Gene, die in OMA keine Entrez-ID haben, werden über ihre OMA-ID geführt (id_type='OMA').
        """
        key = (taxon, ext_id)
        g = self.by_key.get(key)
        if g is None:
            id_type = id_type or ("UNIPROT" if taxon == ECOLI else "ENTREZ")
            g = {"taxon": taxon, "ext_id": ext_id, "id_type": id_type, "symbol": None, "fallback": None,
                 "essential": None, "aliases": {(id_type, ext_id)}}
            self.by_key[key] = g
        return g

    def __iter__(self):
        return iter(self.by_key.values())

    def __len__(self):
        return len(self.by_key)


# ---------------------------------------------------------------------------------------------------------------------
# 1. Lookup-Daten lesen (erzeugen selbst keine Gene)
# ---------------------------------------------------------------------------------------------------------------------

def read_uniprot_ecoli(path):
    """
    UniProt E. coli MG1655 -> (acc_by_id, acc_by_entrez, info).
      acc_by_id:     UniProt-Name (THYA_ECOLI), Accession selbst und RefSeq ohne Version -> Accession
      acc_by_entrez: MG1655-Entrez-ID -> Accession
      info:          Accession -> Symbol, b-Nummer, Entrez-IDs
    """
    acc_by_id, acc_by_entrez, info = {}, {}, {}
    with open(path, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            acc = row["Entry"].strip()
            acc_by_id[row["Entry Name"].strip()] = acc
            acc_by_id[acc] = acc
            for refseq in (row.get("RefSeq") or "").split(";"):
                if refseq.strip():
                    acc_by_id.setdefault(unversioned(refseq.strip()), acc)
            loci = row["Gene Names (ordered locus)"].split()
            info[acc] = {
                "symbol": row["Gene Names (primary)"].strip() or None,
                "bnum": next((l for l in loci if re.fullmatch(r"b\d{4}", l)), None),
                "entrez": [e.strip() for e in row["GeneID"].split(";") if e.strip()],
            }
            for e in info[acc]["entrez"]:
                acc_by_entrez.setdefault(e, acc)
            stats["uniprot"]["gelesen"] += 1
    return acc_by_id, acc_by_entrez, info


def read_mitab_genes(path, taxon_str, key, collect=None):
    """
    Symbole, Synonyme, Swiss-Prot- und RefSeq-IDs aller Gene einer Spezies aus einer BioGRID-MITAB-Datei.
    collect(row) wird für jede Zeile aufgerufen (zum Mitnehmen von Interaktionen in einem Durchgang).
    """
    info = {}
    t0 = time.time()
    with open(path, encoding="utf-8") as f:
        next(f)
        for n, line in enumerate(f, 1):
            row = line.rstrip("\n").split("\t")
            if len(row) < 15:
                stats[key]["Zeile unvollständig"] += 1
                continue
            for side in (0, 1):
                if taxid(row[9 + side]) != taxon_str:
                    continue
                entrez = mitab_values(row[side], "entrez gene/locuslink:")
                if not entrez or entrez[0] in info:
                    continue
                alt = row[2 + side]
                names = mitab_values(alt, "entrez gene/locuslink:")
                info[entrez[0]] = {
                    "symbol": names[0] if names else None,
                    "synonyms": mitab_synonyms(row[4 + side]),
                    "uniprot": mitab_values(alt, "uniprot/swiss-prot:"),
                    "refseq": mitab_values(alt, "refseq:"),
                }
            if collect:
                collect(row)
            if n % 250_000 == 0:
                log(f"    {key}: {n:,} Zeilen ({time.time() - t0:.0f}s)")
    stats[key]["Gene mit Symbol gefunden"] = len(info)
    return info


def read_essential(path):
    ess = {}
    with open(path, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            v = row["Essentiality (determined from multiple datasets)"].strip()
            ess[row["Gene ID"].strip()] = {"Essential": "Y", "Non-essential": "N"}.get(v)
    return ess


# ---------------------------------------------------------------------------------------------------------------------
# 2. Interaktionen
# ---------------------------------------------------------------------------------------------------------------------

def species_of(taxon_id):
    """NCBI-Taxon aus BioGRID ('9606', '316407', ...) -> unsere Spezies (HUMAN, RAT, ECOLI) oder None."""
    return TAXON_OF.get(taxon_id.strip())


def read_sl_file(path, genes, pubs, interactions, types):
    """
    BioGRID SL-Datei (TAB 3.0): alle Zeilen, deren beide Gene zur selben unserer Spezies gehören, als MI:2370
    (die Datei enthält nur diese Art). Steht MI:2370 nicht in INTERACTION_TYPE, wird nichts geladen.
    Gene: Entrez-ID, bei E. coli die erste Swiss-Prot-Accession.
    """
    s = stats["sl"]
    if SL_FILE_TYPE not in types:
        s[f"{SL_FILE_TYPE} nicht in INTERACTION_TYPE, Datei übersprungen"] += 1
        return
    with open(path, newline="", encoding="utf-8") as f:
        r = csv.reader(f, delimiter="\t")
        next(r)
        for row in r:
            taxon = species_of(row[15])
            if taxon is None or taxon != species_of(row[16]):
                s["andere Spezies"] += 1
                continue
            if taxon == ECOLI:
                ka = next((v for v in row[23].split("|") if v and v != "-"), None)
                kb = next((v for v in row[26].split("|") if v and v != "-"), None)
            else:
                ka, kb = row[1].strip(), row[2].strip()
                ka, kb = (ka if ka.isdigit() else None), (kb if kb.isdigit() else None)
            if not ka or not kb:
                s["ohne Entrez-ID bzw. Accession"] += 1
                continue
            if ka == kb:
                s["Gen mit sich selbst"] += 1
                continue
            for key, entrez, sym, syn, sp, xrefs in ((ka, row[1], row[7], row[9], row[23], row[23:26]),
                                                     (kb, row[2], row[8], row[10], row[26], row[26:29])):
                g = genes.get(taxon, key)
                for column in xrefs:                        # SWISS-PROT, TREMBL, REFSEQ (für OMA ohne Entrez)
                    for v in column.split("|"):
                        genes.add_xref(taxon, key, v)
                if taxon == ECOLI:
                    if entrez.strip().isdigit():
                        g["aliases"].add(("ENTREZ", entrez.strip()))
                    if sym and sym != "-" and not g["fallback"]:
                        g["fallback"] = sym
                elif sym and sym != "-":
                    g["symbol"] = sym                       # SL-Datei (5.0.263) ist neuer als die MITAB
                for v in syn.split("|"):
                    if v and v != "-":
                        g["aliases"].add(("SYNONYM", v))
                for v in sp.split("|"):
                    if v and v != "-":
                        g["aliases"].add(("UNIPROT", v))
            pm = parse_pubmed(row[14])
            if pm:
                pubs.setdefault(pm, parse_author(row[13]))
            interactions.append({
                "src": row[0].strip(), "taxon": taxon, "a": (taxon, ka), "b": (taxon, kb), "mi": SL_FILE_TYPE,
                "pubmed": pm, "throughput": throughput(row[17]), "score": parse_number(row[18]),
                "cell": cell_lines(row[20]), "file": "sl",
            })
            s["geladen"] += 1


def mitab_interaction(row, taxon, key_a, key_b, mi, file_key, pubs, score=None):
    pm = parse_pubmed(row[8])
    if pm:
        pubs.setdefault(pm, parse_author(row[7]))
    src = (mitab_values(row[13], "biogrid:") or [None])[0]
    return {"src": src, "taxon": taxon, "a": key_a, "b": key_b, "mi": mi, "pubmed": pm,
            "throughput": None, "score": score, "cell": None, "file": file_key}


def mitab_gene_key(row, side, taxon):
    """Schlüssel eines MITAB-Interaktors: Entrez-ID, bei E. coli die erste Swiss-Prot-Accession."""
    if taxon == ECOLI:
        return (mitab_values(row[2 + side], "uniprot/swiss-prot:") or [None])[0]
    return (mitab_values(row[side], "entrez gene/locuslink:") or [None])[0]


def interaction_collector(file_key, genes, pubs, interactions, types):
    """
    MITAB-Zeile -> Interaktion, wenn ihre Art in INTERACTION_TYPE steht (seed.sql) und beide Gene zur selben unserer
    Spezies gehören. Welche Arten geladen werden, entscheidet also allein der Seed, nicht dieses Skript.
    """
    s = stats[file_key]

    def collect(row):
        mi = mi_code(row[11])
        if mi not in types:
            s["Art nicht in INTERACTION_TYPE"] += 1
            return
        taxon = species_of(taxid(row[9]))
        if taxon is None or taxon != species_of(taxid(row[10])):
            s[f"{mi} andere Spezies"] += 1
            return
        a, b = mitab_gene_key(row, 0, taxon), mitab_gene_key(row, 1, taxon)
        if not a or not b:
            s[f"{mi} ohne Entrez-ID bzw. Accession"] += 1
            return
        if a == b:
            s[f"{mi} Gen mit sich selbst"] += 1
            return
        for side, key in ((0, a), (1, b)):
            g = genes.get(taxon, key)
            if taxon == ECOLI:                              # W3110-Entrez und -Symbol, UniProt kennt nur MG1655
                for e in mitab_values(row[side], "entrez gene/locuslink:"):
                    g["aliases"].add(("ENTREZ", e))
                names = mitab_values(row[2 + side], "entrez gene/locuslink:")
                if names and not g["fallback"]:
                    g["fallback"] = names[0]                # BioGRID-Symbol, falls UniProt keins hat
        interactions.append(mitab_interaction(row, taxon, (taxon, a), (taxon, b), mi, file_key, pubs,
                                              score=parse_score(row[14])))
        s[f"{mi} geladen"] += 1

    return collect


def read_mitab_interactions(path, collect):
    """MITAB-Datei nur nach Interaktionen durchgehen (E. coli: Gen-Infos kommen aus der UniProt-Tabelle)."""
    with open(path, encoding="utf-8") as f:
        next(f)
        for line in f:
            row = line.rstrip("\n").split("\t")
            if len(row) >= 15:
                collect(row)


def merge_duplicates(interactions):
    """
    Dieselbe BioGRID-Interaktion kann in der SL-Datei und in einer MITAB-Datei stehen. Die erste Zeile (SL-Datei,
    neuere Version) bleibt; fehlende Angaben (Score, Durchsatz, Zelllinie, PubMed) kommen aus der späteren.
    """
    kept, by_src = [], {}
    for it in interactions:
        first = by_src.get(it["src"]) if it["src"] else None
        if first is None:
            if it["src"]:
                by_src[it["src"]] = it
            kept.append(it)
            continue
        for field in ("score", "throughput", "cell", "pubmed"):
            if first[field] is None:
                first[field] = it[field]
        where = "SL-Datei" if first["file"] == "sl" else "anderer Datei"
        loaded = "geladen" if it["file"] == "sl" else f"{it['mi']} geladen"
        stats[it["file"]][loaded] -= 1
        stats[it["file"]][f"{it['mi']} schon in {where}, zusammengeführt"] += 1
    return kept


# ---------------------------------------------------------------------------------------------------------------------
# 3. Orthologe (OMA)
# ---------------------------------------------------------------------------------------------------------------------

def read_rat_gene_info(path):
    """NCBI gene_info der Ratte: Entrez -> Symbol, Synonyme."""
    info = {}
    with open(path, encoding="utf-8") as f:
        next(f)
        for line in f:
            row = line.rstrip("\n").split("\t")
            if len(row) < 5 or row[0] != str(RAT):
                stats["rat_gene_info"]["Zeile unvollständig oder andere Spezies"] += 1
                continue
            syn = [] if row[4] == "-" else row[4].split("|")
            info[row[1]] = {"symbol": row[2], "synonyms": syn}
    stats["rat_gene_info"]["Gene"] = len(info)
    return info


def read_ncbi_rat(path, genes):
    """NCBI Orthologs Mensch <-> Ratte (Entrez <-> Entrez). Liefert die Paare und die menschlichen Gene mit Ortholog."""
    s, pairs, human_with_rat = stats["ncbi_rat"], set(), set()
    with open(path, encoding="utf-8") as f:
        next(f)
        for line in f:
            row = line.rstrip("\n").split("\t")
            if len(row) < 5:
                s["Zeile unvollständig"] += 1
                continue
            if row[0] == str(HUMAN) and row[3] == str(RAT):
                eh, er = row[1], row[4]
            elif row[0] == str(RAT) and row[3] == str(HUMAN):
                eh, er = row[4], row[1]
            else:
                s["andere Spezies"] += 1
                continue
            genes.get(HUMAN, eh)
            genes.get(RAT, er)
            key = ((HUMAN, eh), (RAT, er), "NCBI")
            if key in pairs:
                s["doppelt"] += 1
                continue
            pairs.add(key)
            human_with_rat.add(eh)
            s["geladen"] += 1
    return pairs, human_with_rat


def read_oma_rat(path, genes, ncbi_human=frozenset()):
    """
    OMA Mensch <-> Ratte. Fehlt einer Seite die Entrez-ID (oft, weil OMA eine Isoform ohne Entrez-ID als
    Haupt-Isoform führt), wird ihre Canonical ID (UniProt/RefSeq) über BioGRID genau einem Gen zugeordnet.
    Ratten-Gene, die so nicht zuzuordnen sind, werden über die OMA-ID geführt, außer NCBI kennt für das menschliche
    Gen schon ein Ratten-Ortholog (sonst stünde dasselbe Ratten-Gen zweimal in GENE, design.md D4).
    """
    s, pairs = stats["oma_rat"], set()
    with open(path, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            eh, er = row["Entrez Gene HUMAN"].strip(), row["Entrez Gene RATNO"].strip()
            if not eh:
                eh = genes.by_xref(HUMAN, row["Canonical ID HUMAN"], s)
                if not eh:
                    s["Mensch ohne Entrez-ID, nicht zuzuordnen"] += 1   # nie in BioGRID
                    continue
                s["Mensch über UniProt/RefSeq zugeordnet"] += 1
            if not er:
                er = genes.by_xref(RAT, row["Canonical ID RATNO"], s)
                if er:
                    s["Ratte über UniProt/RefSeq zugeordnet"] += 1
            if not er and eh in ncbi_human:
                s["Ratte ohne Entrez-ID, NCBI kennt Ortholog"] += 1
                continue
            h = genes.get(HUMAN, eh)
            if er:
                r = genes.get(RAT, er)
            else:                                         # Ratte hat keine Interaktionen: OMA-ID genügt als Schlüssel
                er = row["OMA ID RATNO"]
                r = genes.get(RAT, er, id_type="OMA")
                s["Ratte ohne Entrez-ID, über OMA-ID geführt"] += 1
            h["aliases"].add(("OMA", row["OMA ID HUMAN"]))
            r["aliases"].add(("OMA", row["OMA ID RATNO"]))
            h["fallback"] = h["fallback"] or row["Canonical ID HUMAN"]
            r["fallback"] = r["fallback"] or re.sub(r"_RAT$", "", row["Canonical ID RATNO"])
            key = ((HUMAN, eh), (RAT, er), "OMA")
            if key in pairs:
                s["doppelt"] += 1
                continue
            pairs.add(key)
            s["geladen"] += 1
    return pairs


def read_oma_ecoli(path, genes, acc_by_id, acc_by_entrez):
    """
    OMA Mensch <-> E. coli. E. coli-Seite -> UniProt-Accession über UniProt-Name, Accession, RefSeq oder Entrez
    (ID-Mapping); menschliche Seite ohne Entrez-ID wie in read_oma_rat über UniProt/RefSeq aus BioGRID.
    """
    s, pairs = stats["oma_ecoli"], set()
    with open(path, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            eh = row["Entrez Gene HUMAN"].strip()
            canonical = row["Canonical ID ECOLI"].strip()
            acc = (acc_by_id.get(canonical) or acc_by_id.get(unversioned(canonical))
                   or acc_by_entrez.get(row["Entrez Gene ECOLI"].strip()))
            if not eh:
                eh = genes.by_xref(HUMAN, row["Canonical ID HUMAN"], s)
                if not eh:
                    s["Mensch ohne Entrez-ID, nicht zuzuordnen"] += 1
                    continue
                s["Mensch über UniProt/RefSeq zugeordnet"] += 1
            if not acc:
                s["E. coli-Protein nicht im ID-Mapping"] += 1
                continue
            h, e = genes.get(HUMAN, eh), genes.get(ECOLI, acc)
            h["aliases"].add(("OMA", row["OMA ID HUMAN"]))
            e["aliases"].add(("OMA", row["OMA ID ECOLI"]))
            h["fallback"] = h["fallback"] or row["Canonical ID HUMAN"]
            key = ((HUMAN, eh), (ECOLI, acc), "OMA")
            if key in pairs:
                s["doppelt (mehrere Entrez-IDs je Protein)"] += 1
                continue
            pairs.add(key)
            s["geladen"] += 1
    return pairs


# ---------------------------------------------------------------------------------------------------------------------
# 4. Gene vervollständigen: Symbol, Aliase, Essentialität
# ---------------------------------------------------------------------------------------------------------------------

def finish_genes(genes, human_info, rat_info, rat_ncbi, uni_info, essential):
    for g in genes:
        t, ext = g["taxon"], g["ext_id"]
        if t == HUMAN:
            hi = human_info.get(ext)
            if hi:
                g["symbol"] = g["symbol"] or hi["symbol"]
                g["aliases"].update(("SYNONYM", v) for v in hi["synonyms"])
                g["aliases"].update(("UNIPROT", v) for v in hi["uniprot"])
            g["essential"] = essential.get(ext)
        elif t == RAT:
            # Symbol zuerst aus NCBI gene_info (alle Ratten-Gene), dann aus BioGRID (nur Gene mit Interaktionen)
            for ri in (rat_ncbi.get(ext), rat_info.get(ext)):
                if ri:
                    g["symbol"] = g["symbol"] or ri["symbol"]
                    g["aliases"].update(("SYNONYM", v) for v in ri["synonyms"])
        else:
            ui = uni_info.get(ext)
            if ui:
                g["symbol"] = ui["symbol"] or g["symbol"]
                g["aliases"].update(("ENTREZ", e) for e in ui["entrez"])
                if ui["bnum"]:
                    g["aliases"].add(("SYNONYM", ui["bnum"]))
            if g["fallback"] and g["fallback"] != g["symbol"]:
                g["aliases"].add(("SYNONYM", g["fallback"]))   # W3110-Symbol aus BioGRID
        if not g["symbol"]:
            g["symbol"] = g["fallback"] or ext
            stats["gene"]["Symbol aus Ersatzwert"] += 1
        g["symbol"] = g["symbol"][:MAX_SYMBOL]


def alias_rows(genes, ids):
    """GENE_ALIAS-Zeilen; eine Entrez-/UniProt-ID gehört pro Spezies höchstens einem Gen."""
    owner, rows = {}, []
    for g in genes:
        gid = ids[(g["taxon"], g["ext_id"])]
        own = (g["id_type"], g["ext_id"])
        for typ, val in sorted(g["aliases"], key=lambda a: a != own):   # eigene Haupt-ID zuerst
            val = (val or "").strip()
            if not val or val == "-" or (typ == "SYNONYM" and val == g["symbol"]):
                continue
            if len(val) > MAX_ALIAS:
                stats["gene_alias"]["zu lang"] += 1
                continue
            if typ in ("ENTREZ", "UNIPROT"):
                k = (g["taxon"], typ, val)
                if owner.setdefault(k, gid) != gid:
                    stats["gene_alias"][f"{typ} schon bei anderem Gen"] += 1
                    continue
            rows.append((gid, typ, val))
    return rows


# ---------------------------------------------------------------------------------------------------------------------
# 5. Schreiben
# ---------------------------------------------------------------------------------------------------------------------

def connect():
    env_file = os.path.join(ROOT, ".env")
    if os.path.exists(env_file):
        with open(env_file, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    os.environ.setdefault(k.strip(), v.strip())
    missing = [v for v in ("ORACLE_DSN", "APP_USER", "APP_USER_PASSWORD") if not os.environ.get(v)]
    if missing:
        sys.exit(f"Fehler: Umgebungsvariablen fehlen: {', '.join(missing)} (Vorlage: .env.example)")
    import oracledb
    return oracledb.connect(user=os.environ["APP_USER"], password=os.environ["APP_USER_PASSWORD"],
                            dsn=os.environ["ORACLE_DSN"])


def insert(cur, sql, rows, label):
    for i in range(0, len(rows), BATCH):
        cur.executemany(sql, rows[i:i + BATCH])
    log(f"    {label}: {len(rows):,} Zeilen")


def main():
    t0 = time.time()
    use_ncbi = "--no-ncbi" not in sys.argv[1:]
    unknown = [a for a in sys.argv[1:] if a != "--no-ncbi"]
    if unknown:
        sys.exit(f"Fehler: unbekannte Option {unknown[0]} (erlaubt: --no-ncbi)")
    files = {k: v for k, v in FILES.items() if use_ncbi or k != "ncbi_rat"}
    paths = {k: os.path.join(ROOT, v) for k, v in files.items()}
    missing = [files[k] for k, p in paths.items() if not os.path.exists(p)]
    if missing:
        sys.exit("Fehler: Rohdaten fehlen:\n  " + "\n  ".join(missing) + "\nZuerst ./install.sh ausführen.")

    conn = connect()
    cur = conn.cursor()
    species = dict(cur.execute("SELECT ncbi_taxon_id, species_id FROM species").fetchall())
    types = dict(cur.execute("SELECT psi_mi_code, type_id FROM interaction_type").fetchall())
    for t in (HUMAN, RAT, ECOLI):
        if t not in species:
            sys.exit(f"Fehler: Spezies {t} fehlt in SPECIES (seed.sql ausführen).")
    if not types:
        sys.exit("Fehler: INTERACTION_TYPE ist leer (seed.sql ausführen).")

    genes, pubs, interactions = Genes(), {}, []

    log("==> Lese UniProt-Tabelle E. coli ...")
    acc_by_id, acc_by_entrez, uni_info = read_uniprot_ecoli(paths["uniprot"])
    log(f"==> Interaktionsarten laut INTERACTION_TYPE: {', '.join(sorted(types))}")
    log("==> Lese SL-Datei ...")
    read_sl_file(paths["sl"], genes, pubs, interactions, types)
    log("==> Lese Mensch-Organismusdatei (Symbole, Synonyme, Interaktionen), ~1 GB ...")
    human_info = read_mitab_genes(paths["human"], str(HUMAN), "human",
                                  collect=interaction_collector("human", genes, pubs, interactions, types))
    log("==> Lese Ratten-Organismusdatei (Symbole, Interaktionen) ...")
    rat_info = read_mitab_genes(paths["rat"], str(RAT), "rat",
                                collect=interaction_collector("rat", genes, pubs, interactions, types))
    for taxon, info in ((HUMAN, human_info), (RAT, rat_info)):    # für OMA-Proteine ohne Entrez-ID
        for entrez, gi in info.items():
            for v in gi["uniprot"] + gi["refseq"]:
                genes.add_xref(taxon, entrez, v)
    log("==> Lese E. coli W3110 (Interaktionen) ...")
    read_mitab_interactions(paths["ecoli"], interaction_collector("ecoli", genes, pubs, interactions, types))
    interactions = merge_duplicates(interactions)
    log("==> Lese NCBI gene_info der Ratte (Symbole) ...")
    rat_ncbi = read_rat_gene_info(paths["rat_gene_info"])
    orth, ncbi_human = set(), frozenset()
    if use_ncbi:
        log("==> Lese NCBI-Orthologe Mensch <-> Ratte ...")
        orth, ncbi_human = read_ncbi_rat(paths["ncbi_rat"], genes)
    else:
        log("==> --no-ncbi: NCBI-Orthologe werden nicht geladen")
    log("==> Lese OMA-Orthologe ...")
    orth |= read_oma_rat(paths["oma_rat"], genes, ncbi_human)
    orth |= read_oma_ecoli(paths["oma_ecoli"], genes, acc_by_id, acc_by_entrez)
    log("==> Lese Essentialität ...")
    essential = read_essential(paths["essential"])
    # Alle bekannten menschlichen Gene anlegen, auch ohne SL oder Ortholog: Suche über Synonyme (H13 -> HM13)
    # und Essentialität sollen für jedes Gen funktionieren.
    for entrez in list(human_info) + list(essential):
        genes.get(HUMAN, entrez)
    finish_genes(genes, human_info, rat_info, rat_ncbi, uni_info, essential)

    # --- IDs vergeben ------------------------------------------------------------------------------------------------
    ids = {}
    gene_rows = []
    for gid, g in enumerate(sorted(genes, key=lambda g: (g["taxon"], g["ext_id"])), 1):
        ids[(g["taxon"], g["ext_id"])] = gid
        gene_rows.append((gid, species[g["taxon"]], g["symbol"], None, g["essential"]))
    a_rows = alias_rows(genes, ids)

    # nur Veröffentlichungen, auf die eine Interaktion verweist
    used = sorted({it["pubmed"] for it in interactions if it["pubmed"] is not None})
    pub_ids, pub_rows = {}, []
    for pid, pm in enumerate(used, 1):
        author, year = pubs[pm]
        pub_ids[pm] = pid
        pub_rows.append((pid, pm, author, year))

    int_rows = []
    for it in interactions:
        a, b = sorted((ids[it["a"]], ids[it["b"]]))
        int_rows.append((len(int_rows) + 1, species[it["taxon"]], a, b, types[it["mi"]],
                         pub_ids.get(it["pubmed"]), it["src"], it["throughput"], it["score"], it["cell"]))

    orth_rows = []
    for k1, k2, source in sorted(orth):
        (g1, s1), (g2, s2) = sorted(((ids[k1], species[k1[0]]), (ids[k2], species[k2[0]])), key=lambda x: x[1])
        orth_rows.append((len(orth_rows) + 1, g1, s1, g2, s2, source))

    # --- schreiben ---------------------------------------------------------------------------------------------------
    log("==> Schreibe in die Datenbank (eine Transaktion) ...")
    try:
        for t in ("orthology", "interaction", "publication", "gene_alias", "gene"):
            cur.execute(f"DELETE FROM {t}")
        insert(cur, "INSERT INTO gene (gene_id, species_id, symbol, full_name, is_essential) "
                    "VALUES (:1, :2, :3, :4, :5)", gene_rows, "GENE")
        insert(cur, "INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (:1, :2, :3)", a_rows, "GENE_ALIAS")
        insert(cur, "INSERT INTO publication (publication_id, pubmed_id, first_author, pub_year) "
                    "VALUES (:1, :2, :3, :4)", pub_rows, "PUBLICATION")
        insert(cur, "INSERT INTO interaction (interaction_id, species_id, gene_a_id, gene_b_id, type_id, "
                    "publication_id, source_record_id, throughput, score, cell_line) "
                    "VALUES (:1, :2, :3, :4, :5, :6, :7, :8, :9, :10)", int_rows, "INTERACTION")
        insert(cur, "INSERT INTO orthology (orthology_id, gene_id_1, species_id_1, gene_id_2, species_id_2, source) "
                    "VALUES (:1, :2, :3, :4, :5, :6)", orth_rows, "ORTHOLOGY")
        conn.commit()
    except Exception:
        conn.rollback()
        log("FEHLER: alles zurückgerollt, der vorherige Datenstand ist unverändert.")
        raise

    # IDs wurden selbst vergeben -> Identity-Spalten dahinter setzen, damit spätere INSERTs ohne ID nicht kollidieren
    for table, col in (("gene", "gene_id"), ("publication", "publication_id"),
                       ("interaction", "interaction_id"), ("orthology", "orthology_id")):
        cur.execute(f"ALTER TABLE {table} MODIFY {col} GENERATED BY DEFAULT ON NULL AS IDENTITY "
                    f"(START WITH LIMIT VALUE)")
    conn.close()

    # --- Bericht -----------------------------------------------------------------------------------------------------
    log("\n==> Bericht: geladen / übersprungen pro Quelle")
    for key in ("sl", "human", "rat", "ecoli", "rat_gene_info", "ncbi_rat", "oma_rat", "oma_ecoli", "uniprot",
                "gene", "gene_alias"):
        if stats[key]:
            label = FILES.get(key, key.upper())
            log(f"  {label}")
            for reason, n in sorted(((r, n) for r, n in stats[key].items() if n), key=lambda x: -x[1]):
                log(f"      {reason:<45} {n:>10,}")
    by_taxon = Counter(g["taxon"] for g in genes)
    log(f"\n  Gene: Mensch {by_taxon[HUMAN]:,}, Ratte {by_taxon[RAT]:,}, E. coli {by_taxon[ECOLI]:,}")
    by_source = Counter(r[5] for r in orth_rows)
    log(f"  Orthologe: OMA {by_source['OMA']:,}, NCBI {by_source['NCBI']:,}")
    log(f"  Fertig in {time.time() - t0:.0f}s.")


if __name__ == "__main__":
    main()
