#!/usr/bin/env bash
#
# Removes the data downloaded by data/install.sh.
#
# Only files that install.sh creates are deleted. Anything else in the data folders (e.g. your own
# "modified_..." copies) is kept, and a folder is only removed once it is empty.
#
# Usage:  data/clean.sh        (lists what will be deleted and asks for confirmation)
#         data/clean.sh -y     (no confirmation)

set -euo pipefail
shopt -s nullglob

cd "$(dirname "$0")/.."        # Rohdaten liegen im Projektordner, nicht in data/

# The BioGRID versions come from data/install.sh, so both scripts always mean the same files. Without this, the
# patterns would also match an older release left over next to them (e.g. BIOGRID-SYSTEM-LATEST.tab3/).
SYSTEM_VERSION="$(sed -n 's/^SYSTEM_VERSION="\([^"]*\)".*/\1/p' data/install.sh)"
ORGANISM_VERSION="$(sed -n 's/^ORGANISM_VERSION="\([^"]*\)".*/\1/p' data/install.sh)"
[[ -n "$SYSTEM_VERSION" && -n "$ORGANISM_VERSION" ]] ||
    { echo "Error: could not read SYSTEM_VERSION / ORGANISM_VERSION from data/install.sh." >&2; exit 1; }

# Must match what install.sh writes.
FILES=(
    BIOGRID-SYSTEM-$SYSTEM_VERSION.tab3/BIOGRID-SYSTEM-Synthetic_Lethality-$SYSTEM_VERSION.tab3.txt.csv
    BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab/BIOGRID-ORGANISM-Rattus_norvegicus-$ORGANISM_VERSION.mitab.txt.csv
    BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab/BIOGRID-ORGANISM-Escherichia_coli_K12*.mitab.txt.csv
    BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab/BIOGRID-ORGANISM-Homo_sapiens-$ORGANISM_VERSION.mitab.txt.csv
    OMA-Orthology/OMA-Pairs-*.csv
    OMA-Orthology/*.part
    OMA-Orthology/OMA-VERSION.txt
    NCBI-Orthology/NCBI-Orthologs-HUMAN-RATNO.tsv
    NCBI-Orthology/Rattus_norvegicus.gene_info.tsv
    NCBI-Orthology/NCBI-VERSION.txt
    Essentiality/G-HumanEssential.tsv
    ID-Mapping/UniProt-ECOLI-MG1655.tsv
)
DIRS=(BIOGRID-SYSTEM-$SYSTEM_VERSION.tab3 BIOGRID-ORGANISM-$ORGANISM_VERSION.mitab
      OMA-Orthology NCBI-Orthology Essentiality ID-Mapping)

# keep only paths that exist (non-glob entries like the .tsv stay in the list even when missing)
existing=()
for f in "${FILES[@]}"; do [[ -e "$f" ]] && existing+=("$f"); done
FILES=("${existing[@]}")

if [[ ${#FILES[@]} -eq 0 ]]; then
    echo "Nothing to clean."
    exit 0
fi

echo "These downloaded files will be deleted:"
du -ch "${FILES[@]}" | sed 's/^/    /'

if [[ "${1:-}" != "-y" ]]; then
    read -r -p "Continue? [y/N] " answer
    [[ "$answer" == [yYjJ]* ]] || { echo "Aborted."; exit 1; }
fi

rm -f -- "${FILES[@]}"

for d in "${DIRS[@]}"; do
    [[ -d "$d" ]] || continue
    if rmdir -- "$d" 2>/dev/null; then
        echo "Removed $d/"
    else
        echo "Kept    $d/ (contains files not created by install.sh):"
        for f in "$d"/*; do echo "            $f"; done
    fi
done

echo "Done. Run data/install.sh to download everything again."
