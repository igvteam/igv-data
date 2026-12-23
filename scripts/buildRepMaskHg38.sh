#!/bin/bash
#
# Build the hg38 RepeatMasker tracks, one bigBed file per repeat class, from UCSC's rmsk table.  These are the
# "Repeat Masker" tracks of the hg38 hub (genomes/hubs/hg38/trackDb.txt) and of the IGV 2.x "Load from Server"
# menu (genomes/legacy/xml/hg38/hg38_annotations.xml).
#
# Each file is bed6+6:  chrom, start, end, repeat name, score, strand, then the class, family, Smith-Waterman
# score and the mismatch, deletion and insertion rates of the table.
#
#  - The score is 1000 less the mismatches, deletions and insertions per thousand bases, the value the UCSC
#    browser shades the repeats of its RepeatMasker track by: the more a repeat has diverged the lighter it is.
#    The Smith-Waterman score can not be the bed score, it runs far above the limit of 1000.
#  - Classes RepeatMasker is unsure of ("DNA?", "LTR?", "RC?", "SINE?") are written to the file of the class.
#    The class column keeps the question mark.
#  - Only sequences of the hg38 reference IGV loads are kept.  The UCSC table also covers the fix and alt
#    sequences of later patch releases.
#
# Requires the UCSC tool bedToBigBed on the PATH (https://hgdownload.soe.ucsc.edu/admin/exe/).
#
# Usage: buildRepMaskHg38.sh [output directory] [rmsk.txt.gz]
#
#   output directory   default the current directory
#   rmsk.txt.gz        a local copy of the UCSC table, downloaded if not given
#
# Writes <class>.bb for each class, to be uploaded to https://igv.org/genomes/data/hg38/repmask/.

set -euo pipefail

OUT=${1:-.}
RMSK=${2:-}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

if [ -z "$RMSK" ]; then
    RMSK="$TMP/rmsk.txt.gz"
    curl -sf -o "$RMSK" https://hgdownload.soe.ucsc.edu/goldenPath/hg38/database/rmsk.txt.gz
fi
curl -sf -o "$TMP/chrom.sizes" https://igv.org/genomes/data/hg38/hg38.chrom.sizes

mkdir -p "$OUT" "$TMP/bed"

cat > "$TMP/rmsk.as" <<'AS'
table rmsk
"RepeatMasker repeats"
    (
    string chrom;      "Chromosome"
    uint chromStart;   "Start position"
    uint chromEnd;     "End position"
    string name;       "Name of repeat"
    uint score;        "1000 less the mismatches, deletions and insertions per thousand bases"
    char[1] strand;    "Strand, - if the repeat matches the reverse complement"
    string repClass;   "Class of repeat"
    string repFamily;  "Family of repeat"
    uint swScore;      "Smith-Waterman alignment score"
    uint milliDiv;     "Base mismatches per thousand"
    uint milliDel;     "Bases deleted per thousand"
    uint milliIns;     "Bases inserted per thousand"
    )
AS

# rmsk columns: 2 swScore, 3 milliDiv, 4 milliDel, 5 milliIns, 6 genoName, 7 genoStart, 8 genoEnd, 10 strand,
# 11 repName, 12 repClass, 13 repFamily
gzip -dc "$RMSK" | awk -F'\t' -v OFS='\t' -v dir="$TMP/bed" '
    NR == FNR { known[$1]; next }
    $6 in known {
        class = $12
        sub(/\?$/, "", class)
        score = 1000 - $3 - $4 - $5
        if (score < 0) score = 0
        print $6, $7, $8, $11, score, $10, $12, $13, $2, $3, $4, $5 > (dir "/" class ".bed")
    }' "$TMP/chrom.sizes" -

for BED in "$TMP"/bed/*.bed; do
    CLASS=$(basename "$BED" .bed)
    LC_ALL=C sort -k1,1 -k2,2n -o "$BED" "$BED"
    bedToBigBed -type=bed6+6 -tab -as="$TMP/rmsk.as" "$BED" "$TMP/chrom.sizes" "$OUT/$CLASS.bb" 2> "$TMP/log" ||
        { cat "$TMP/log" >&2; exit 1; }
    echo "$CLASS.bb  $(wc -l < "$BED" | tr -d ' ') repeats"
done
