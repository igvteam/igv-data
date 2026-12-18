#!/bin/bash
#
# Build refSeqHistorical.bb, the superseded RefSeq transcript versions IGV and igv.js use to locate HGVS
# notations (genome json property "rsdbURL"), from UCSC's ncbiRefSeqHistorical table.  UCSC's own
# gbdb/hg38/ncbiRefSeq/refSeqHistorical.bb is not kept up to date and has wrong coding bounds for many transcripts.
#
# Requires the UCSC tools genePredToBigGenePred and bedToBigBed on the PATH
# (https://hgdownload.soe.ucsc.edu/admin/exe/).
#
# Usage: buildRefSeqHistorical.sh [output file]     (default refSeqHistorical.bb)
#
# The result replaces https://igv.org/genomes/data/hg38/refSeqHistorical.bb.  hg38 is the only assembly with
# this table.

set -euo pipefail

OUT=${1:-refSeqHistorical.bb}
UCSC=https://hgdownload.soe.ucsc.edu
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

curl -sf -o "$TMP/hist.txt.gz" $UCSC/goldenPath/hg38/database/ncbiRefSeqHistorical.txt.gz
curl -sf -o "$TMP/chrom.sizes" $UCSC/goldenPath/hg38/bigZips/latest/hg38.chrom.sizes

# Drop the bin column.  A transcript can be aligned to alt and fix sequences as well as a chromosome, keep one
# row for each accession, the chromosome if there is one, as a search by name returns a single feature.
gunzip -c "$TMP/hist.txt.gz" | cut -f2- > "$TMP/all.gp"
awk -F'\t' 'NR==FNR { if (!($1 in chr) || (chr[$1] ~ /_/ && $2 !~ /_/)) { chr[$1] = $2; row[$1] = FNR }; next }
            row[$1] == FNR' "$TMP/all.gp" "$TMP/all.gp" > "$TMP/hist.gp"

genePredToBigGenePred "$TMP/hist.gp" stdout | LC_ALL=C sort -k1,1 -k2,2n > "$TMP/hist.bgp"

cat > "$TMP/bigGenePred.as" <<'AS'
table bigGenePred
"bigGenePred gene models"
   (
   string chrom;       "Reference sequence chromosome or scaffold"
   uint   chromStart;  "Start position in chromosome"
   uint   chromEnd;    "End position in chromosome"
   string name;        "Name or ID of item, ideally both human readable and unique"
   uint score;         "Score (0-1000)"
   char[1] strand;     "+ or - for strand"
   uint thickStart;    "Start of where display should be thick (start codon)"
   uint thickEnd;      "End of where display should be thick (stop codon)"
   uint reserved;       "RGB value (use R,G,B string in input file)"
   int blockCount;     "Number of blocks"
   int[blockCount] blockSizes; "Comma separated list of block sizes"
   int[blockCount] chromStarts; "Start positions relative to chromStart"
   string name2;       "Alternative/human readable name"
   string cdsStartStat; "Status of CDS start annotation (none, unknown, incomplete, or complete)"
   string cdsEndStat;   "Status of CDS end annotation (none, unknown, incomplete, or complete)"
   int[blockCount] exonFrames; "Exon frame {0,1,2}, or -1 if no frame for exon"
   string type;        "Transcript type"
   string geneName;    "Primary identifier for gene"
   string geneName2;   "Alternative/human readable gene name"
   string geneType;    "Gene type"
   )
AS

bedToBigBed -type=bed12+8 -tab -as="$TMP/bigGenePred.as" -extraIndex=name "$TMP/hist.bgp" "$TMP/chrom.sizes" "$OUT"

echo "Wrote $OUT ($(wc -l < "$TMP/hist.gp" | tr -d ' ') transcripts)"
