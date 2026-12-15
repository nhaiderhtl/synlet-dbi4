#!/usr/bin/env bash
#
# Downloads all data files this project needs (BioGRID, OMA orthology, essentiality, E. coli ID mapping).
#
# Our species: Rattus norvegicus, Escherichia coli K-12 (all K12 strains) and Homo sapiens.
#
#   1. Synthetic lethality: BIOGRID-SYSTEM-5.0.263.tab3.zip    -> only the Synthetic_Lethality file
#                           (version given by the assignment; pinned via the release archive because
#                           "Latest-Release" moves on - on 2026-12-09 it was already 5.0.264)
#   2. Interactions:        BIOGRID-ORGANISM-4.4.225.mitab.zip -> only the files for our organisms
#   3. Orthology:           OMA pairs Homo sapiens <-> Rattus norvegicus / E. coli K-12 (MG1655), CSV with
#                           Entrez Gene IDs (the ID BioGRID uses) -- done by oma_pairs.py
#   4. Essentiality:        G-HumanEssential.tsv (SNAP BioData)
#   5. ID mapping E. coli:  UniProt table of E. coli K-12 MG1655 (accession, entry name, gene, b-number, Entrez, RefSeq).
#                           Needed because BioGRID's E. coli data is strain W3110 (own Entrez IDs) but OMA uses
#                           MG1655: the UniProt accession is the same in both strains and bridges the two.
#   6. Rat orthology (NCBI): gene_orthologs.gz (all species, ~130 MB) streamed and filtered to Homo sapiens <->
#                           Rattus norvegicus (Entrez <-> Entrez, ~17,000 rows). Complements OMA, which misses e.g.
#                           KRAS and loses orthologs whose human main isoform has no Entrez ID (e.g. CSK).
#   7. Rat gene names (NCBI): Rattus_norvegicus.gene_info (Entrez -> symbol, synonyms).
#                           NCBI files are not versioned: their Last-Modified dates go to NCBI-VERSION.txt.
#
# Only the needed files are extracted; the zips are deleted afterwards.
# BioGRID files get a ".csv" suffix appended (like the old txt_to_csv.sh); they stay TAB-separated.
#
# Usage:  data/install.sh            (run from anywhere; the data folders land in the project root)
#         data/install.sh --force    (re-download even if the files already exist)
#
# Requirements: curl or wget, unzip, gzip, awk, python3.  ~530 MB download, ~1.1 GB on disk (Homo sapiens alone is ~1 GB).

set -euo pipefail

BASE_URL="https://downloads.thebiogrid.org/Download/BioGRID"
# NOTE: the "/File/..." links on the website are HTML pages; the real zips live under "/Download/...".

SYSTEM_VERSION="5.0.263"
SYSTEM_URL="$BASE_URL/Release-Archive/BIOGRID-$SYSTEM_VERSION/BIOGRID-SYSTEM-$SYSTEM_VERSION.tab3.zip"
SYSTEM_DIR="BIOGRID-SYSTEM-$SYSTEM_VERSION.tab3"
SYSTEM_PATTERNS=(
    "BIOGRID-SYSTEM-Synthetic_Lethality-$SYSTEM_VERSION.tab3.txt"
)

ORGANISM_VERSION="4.4.225"
ORGANISM_URL="$BASE_URL/Release-Archive/BIOGRID-$ORGANISM_VERSION/BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab.zip"
ORGANISM_DIR="BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab"
ORGANISM_PATTERNS=(
    "BIOGRID-ORGANISM-Rattus_norvegicus-*.mitab.txt"
    "BIOGRID-ORGANISM-Escherichia_coli_K12*.mitab.txt"   # K12, K12_MC4100_BW2952, K12_MG1655, K12_W3110
    "BIOGRID-ORGANISM-Homo_sapiens-*.mitab.txt"
)

# OMA genome codes (https://omabrowser.org/api/genome/<CODE>/). ECOLI = E. coli K-12 substr. MG1655.
OMA_DIR="OMA-Orthology"
OMA_BASE_GENOME="HUMAN"
OMA_OTHER_GENOMES=(RATNO ECOLI)
OMA_VERSION_FILE="OMA-VERSION.txt"      # OMA has no versioned download: oma_pairs.py records the release here

ESSENTIAL_URL="https://snap.stanford.edu/biodata/datasets/10033/files/G-HumanEssential.tsv.gz"
ESSENTIAL_DIR="Essentiality"
ESSENTIAL_FILE="G-HumanEssential.tsv"

IDMAP_URL="https://rest.uniprot.org/uniprotkb/stream?query=proteome:UP000000625&fields=accession,id,gene_primary,gene_oln,xref_geneid,xref_refseq&format=tsv&compressed=true"
IDMAP_DIR="ID-Mapping"
IDMAP_FILE="UniProt-ECOLI-MG1655.tsv"

NCBI_DIR="NCBI-Orthology"
NCBI_ORTHO_URL="https://ftp.ncbi.nlm.nih.gov/gene/DATA/gene_orthologs.gz"
NCBI_ORTHO_FILE="NCBI-Orthologs-HUMAN-RATNO.tsv"
NCBI_INFO_URL="https://ftp.ncbi.nlm.nih.gov/gene/DATA/GENE_INFO/Mammalia/Rattus_norvegicus.gene_info.gz"
NCBI_INFO_FILE="Rattus_norvegicus.gene_info.tsv"
NCBI_VERSION_FILE="NCBI-VERSION.txt"

FORCE=0
[[ "${1:-}" == "--force" || "${1:-}" == "-f" ]] && FORCE=1

cd "$(dirname "$0")/.."        # Rohdaten liegen im Projektordner, nicht in data/

# --- helpers ---------------------------------------------------------------

die() { echo "Error: $*" >&2; exit 1; }

for tool in unzip gzip python3; do
    command -v "$tool" >/dev/null 2>&1 || die "'$tool' is not installed."
done
if command -v curl >/dev/null 2>&1; then
    download() { curl -fL --retry 3 --progress-bar -o "$2" "$1"; }
    stream() { curl -fsSL --retry 3 "$1"; }
    last_modified() { curl -fsSI "$1" | tr -d '\r' | sed -n 's/^[Ll]ast-[Mm]odified: //p'; }
elif command -v wget >/dev/null 2>&1; then
    download() { wget -q --show-progress -O "$2" "$1"; }
    stream() { wget -qO- "$1"; }
    last_modified() { wget -S --spider -q "$1" 2>&1 | sed -n 's/^ *[Ll]ast-[Mm]odified: //p'; }
else
    die "neither 'curl' nor 'wget' is installed."
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# already_present DIR PATTERN...  -> true if every pattern has a matching .csv file in DIR
already_present() {
    local dir="$1"; shift
    local p
    for p in "$@"; do
        compgen -G "$dir/$p.csv" >/dev/null || return 1
    done
}

# fetch NAME URL DIR PATTERN...
fetch() {
    local name="$1" url="$2" dir="$3"; shift 3

    if [[ $FORCE -eq 0 ]] && already_present "$dir" "$@"; then
        echo "==> $name: already present in $dir/ (use --force to re-download)"
        return
    fi

    local zip="$TMP_DIR/$name.zip"
    echo "==> Downloading $name ..."
    download "$url" "$zip"
    unzip -tq "$zip" >/dev/null 2>&1 || die "$url did not return a valid zip file."

    echo "==> Extracting needed files into $dir/ ..."
    mkdir -p "$dir"
    local extract="$TMP_DIR/$name"
    mkdir -p "$extract"
    unzip -o -j -q "$zip" "$@" -d "$extract" || die "expected files not found in $name.zip"

    local f
    for f in "$extract"/*; do
        mv -f "$f" "$dir/$(basename "$f").csv"
        echo "    $dir/$(basename "$f").csv"
    done
    rm -rf "$zip" "$extract"
}

# --- main ------------------------------------------------------------------

fetch "BIOGRID-SYSTEM-$SYSTEM_VERSION.tab3" "$SYSTEM_URL" "$SYSTEM_DIR" "${SYSTEM_PATTERNS[@]}"
fetch "BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab" "$ORGANISM_URL" "$ORGANISM_DIR" "${ORGANISM_PATTERNS[@]}"

# Orthology (OMA)
oma_done=1
for g in "${OMA_OTHER_GENOMES[@]}"; do
    [[ -f "$OMA_DIR/OMA-Pairs-$OMA_BASE_GENOME-$g.csv" ]] || oma_done=0
done
if [[ $FORCE -eq 0 && $oma_done -eq 1 ]]; then
    echo "==> OMA orthology: already present in $OMA_DIR/ (use --force to re-download)"
    # The pairs may predate the release file; fetch it alone instead of downloading all pairs again.
    if [[ ! -f "$OMA_DIR/$OMA_VERSION_FILE" ]]; then
        echo "==> $OMA_VERSION_FILE is missing, asking the OMA API for the release ..."
        python3 -I data/oma_pairs.py "$OMA_DIR" --version-only
    fi
else
    python3 -I data/oma_pairs.py "$OMA_DIR" "$OMA_BASE_GENOME" "${OMA_OTHER_GENOMES[@]}"
fi

# Essentiality
if [[ $FORCE -eq 0 && -f "$ESSENTIAL_DIR/$ESSENTIAL_FILE" ]]; then
    echo "==> Essentiality: already present in $ESSENTIAL_DIR/ (use --force to re-download)"
else
    echo "==> Downloading essentiality data ..."
    mkdir -p "$ESSENTIAL_DIR"
    download "$ESSENTIAL_URL" "$TMP_DIR/$ESSENTIAL_FILE.gz"
    gzip -dc "$TMP_DIR/$ESSENTIAL_FILE.gz" > "$TMP_DIR/$ESSENTIAL_FILE"
    mv -f "$TMP_DIR/$ESSENTIAL_FILE" "$ESSENTIAL_DIR/$ESSENTIAL_FILE"
    echo "    $ESSENTIAL_DIR/$ESSENTIAL_FILE"
fi

# ID mapping E. coli (UniProt)
if [[ $FORCE -eq 0 && -f "$IDMAP_DIR/$IDMAP_FILE" ]]; then
    echo "==> E. coli ID mapping: already present in $IDMAP_DIR/ (use --force to re-download)"
else
    echo "==> Downloading E. coli ID mapping (UniProt, K-12 MG1655) ..."
    mkdir -p "$IDMAP_DIR"
    download "$IDMAP_URL" "$TMP_DIR/$IDMAP_FILE.gz"
    gzip -dc "$TMP_DIR/$IDMAP_FILE.gz" > "$TMP_DIR/$IDMAP_FILE"
    mv -f "$TMP_DIR/$IDMAP_FILE" "$IDMAP_DIR/$IDMAP_FILE"
    echo "    $IDMAP_DIR/$IDMAP_FILE"
fi

# Rat orthology + gene names (NCBI)
if [[ $FORCE -eq 0 && -f "$NCBI_DIR/$NCBI_ORTHO_FILE" && -f "$NCBI_DIR/$NCBI_INFO_FILE" ]]; then
    echo "==> NCBI rat orthology: already present in $NCBI_DIR/ (use --force to re-download)"
else
    echo "==> Downloading NCBI orthologs (~130 MB, keeping only Homo sapiens <-> Rattus norvegicus) ..."
    mkdir -p "$NCBI_DIR"
    stream "$NCBI_ORTHO_URL" | gzip -dc \
        | awk -F'\t' 'NR == 1 || ($1 == "9606" && $4 == "10116") || ($1 == "10116" && $4 == "9606")' \
        > "$TMP_DIR/$NCBI_ORTHO_FILE"
    [[ $(wc -l < "$TMP_DIR/$NCBI_ORTHO_FILE") -gt 10000 ]] || die "NCBI orthologs: unexpectedly few human-rat rows."
    mv -f "$TMP_DIR/$NCBI_ORTHO_FILE" "$NCBI_DIR/$NCBI_ORTHO_FILE"
    echo "    $NCBI_DIR/$NCBI_ORTHO_FILE ($(($(wc -l < "$NCBI_DIR/$NCBI_ORTHO_FILE") - 1)) pairs)"

    echo "==> Downloading NCBI gene info Rattus norvegicus ..."
    download "$NCBI_INFO_URL" "$TMP_DIR/$NCBI_INFO_FILE.gz"
    gzip -dc "$TMP_DIR/$NCBI_INFO_FILE.gz" > "$TMP_DIR/$NCBI_INFO_FILE"
    mv -f "$TMP_DIR/$NCBI_INFO_FILE" "$NCBI_DIR/$NCBI_INFO_FILE"
    echo "    $NCBI_DIR/$NCBI_INFO_FILE"

    {
        echo "downloaded: $(date -u +%Y-%m-%d)"
        echo "gene_orthologs.gz last-modified: $(last_modified "$NCBI_ORTHO_URL" || echo unknown)"
        echo "Rattus_norvegicus.gene_info.gz last-modified: $(last_modified "$NCBI_INFO_URL" || echo unknown)"
    } > "$NCBI_DIR/$NCBI_VERSION_FILE"
    echo "    $NCBI_DIR/$NCBI_VERSION_FILE"
fi

echo "==> Done."
