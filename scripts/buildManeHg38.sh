#!/bin/bash
#
# Build the hg38 MANE transcript file IGV and igv.js use to locate HGVS notations (genome json properties
# "maneBbURL" and "maneTrixURL"), from UCSC's current mane.bb.
#
# UCSC's file can not be used directly.  It places some transcripts (64 in MANE 1.5, including SHANK3 and SLC37A4)
# only on fix and alt sequences, which are not in the hg38 reference IGV loads.  Those are left out here, they are
# then found on the chromosome through the RefSeq annotation.
#
# Requires the UCSC tools bigBedToBed, bigBedInfo and bedToBigBed on the PATH
# (https://hgdownload.soe.ucsc.edu/admin/exe/).
#
# Usage: buildManeHg38.sh [output directory]     (default the current directory)
#
# Writes mane.1.0.bb, mane.1.0.ix and mane.1.0.ixx, which replace the files of those names in
# https://igv.org/genomes/data/hg38/.  The names are kept, whatever the MANE version, as genome files saved by
# released versions of IGV refer to them.

set -euo pipefail

OUT=${1:-.}
UCSC=https://hgdownload.soe.ucsc.edu
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

curl -sf -o "$TMP/mane.bb" $UCSC/gbdb/hg38/mane/mane.bb
curl -sf -o "$TMP/chrom.sizes" $UCSC/goldenPath/hg38/bigZips/hg38.chrom.sizes

# Chromosomes only, fix, alt and other sequences have an underscore in the name
bigBedToBed "$TMP/mane.bb" stdout | awk -F'\t' '$1 !~ /_/' | LC_ALL=C sort -k1,1 -k2,2n > "$TMP/mane.bed"
bigBedInfo -as "$TMP/mane.bb" | sed -n '/^table /,/^ *)/p' > "$TMP/mane.as"
FIELDS=$(head -1 "$TMP/mane.bed" | awk -F'\t' '{print NF}')

# The name index allows a transcript to be found by accession
bedToBigBed -type=bed12+$((FIELDS - 12)) -tab -as="$TMP/mane.as" -extraIndex=name "$TMP/mane.bed" "$TMP/chrom.sizes" "$OUT/mane.1.0.bb"

# The search index for gene and RefSeq names is used as it is
curl -sf -o "$OUT/mane.1.0.ix" $UCSC/gbdb/hg38/mane/mane.ix
curl -sf -o "$OUT/mane.1.0.ixx" $UCSC/gbdb/hg38/mane/mane.ixx

echo "Wrote mane.1.0.bb, mane.1.0.ix and mane.1.0.ixx to $OUT ($(wc -l < "$TMP/mane.bed" | tr -d ' ') transcripts)"
