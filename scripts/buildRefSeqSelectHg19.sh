#!/bin/bash
#
# Build ncbiRefSeqSelect.bb for hg19, the RefSeq Select transcripts IGV and igv.js use to locate HGVS notations
# (genome json property "maneBbURL"), from UCSC's ncbiRefSeqSelect table.  UCSC does not distribute this table
# as a bigBed.
#
# Requires the UCSC tool bedToBigBed on the PATH (https://hgdownload.soe.ucsc.edu/admin/exe/).
#
# Usage: buildRefSeqSelectHg19.sh [output file]     (default ncbiRefSeqSelect.bb)
#
# The result replaces https://igv.org/genomes/data/hg19/ncbiRefSeqSelect.bb.

set -euo pipefail

OUT=${1:-ncbiRefSeqSelect.bb}
UCSC=https://hgdownload.soe.ucsc.edu
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

curl -sf -o "$TMP/select.txt.gz" $UCSC/goldenPath/hg19/database/ncbiRefSeqSelect.txt.gz
curl -sf -o "$TMP/chrom.sizes" $UCSC/goldenPath/hg19/bigZips/hg19.chrom.sizes

# A transcript can be aligned to haplotype sequences as well as a chromosome, keep one row for each accession,
# the chromosome if there is one, as a search by name returns a single feature.
gunzip -c "$TMP/select.txt.gz" | awk -F'\t' '$3 !~ /_alt|_fix/' > "$TMP/all.txt"
awk -F'\t' 'NR==FNR { if (!($2 in chr) || (chr[$2] ~ /_/ && $3 !~ /_/)) { chr[$2] = $3; row[$2] = FNR }; next }
            row[$2] == FNR' "$TMP/all.txt" "$TMP/all.txt" > "$TMP/select.txt"

# Convert the gene table (genePred with a leading bin column) to bigGenePred, skipping alt and fix sequences
cat "$TMP/select.txt" | awk 'BEGIN {OFS="\t"} {
    chrom = $3

    # Skip chromosomes containing _alt or _fix
    if (chrom ~ /_alt|_fix/) next

    chromStart = $5
    chromEnd = $6
    name = $2
    score = 0
    strand = $4
    thickStart = $7
    thickEnd = $8
    reserved = 0
    blockCount = $9

    # Process exon positions (remove trailing commas)
    exonStarts = $10
    exonEnds = $11
    gsub(/,$/, "", exonStarts)
    gsub(/,$/, "", exonEnds)

    # Convert exonStarts/exonEnds to blockSizes and chromStarts (relative to chromStart)
    split(exonStarts, starts, ",")
    split(exonEnds, ends, ",")

    blockSizes = ""
    blockStarts = ""
    for(i=1; i<=blockCount; i++) {
        if(i>1) {
            blockSizes = blockSizes","
            blockStarts = blockStarts","
        }
        blockSizes = blockSizes (ends[i] - starts[i])
        blockStarts = blockStarts (starts[i] - chromStart)
    }

    chromStarts = blockStarts

    name2 = ""
    cdsStartStat = $14
    cdsEndStat = $15
    exonFrames = $16
    type = "unknown"
    geneName = $13
    geneName2 = ""
    geneType = "unknown"

    print chrom, chromStart, chromEnd, name, score, strand, thickStart, thickEnd, reserved, blockCount, blockSizes, chromStarts, name2, cdsStartStat, cdsEndStat, exonFrames, type, geneName, geneName2, geneType
}' | LC_ALL=C sort -k1,1 -k2,2n > "$TMP/select.bgp"

cat > "$TMP/bigGenePred.as" <<'AS'
table bigGenePred
"bigGenePred gene models"
    (
    string chrom;       	"Reference sequence chromosome or scaffold"
    uint   chromStart;  	"Start position in chromosome"
    uint   chromEnd;    	"End position in chromosome"
    string name;        	"Name or ID of item, ideally both human-readable and unique"
    uint score;         	"Score (0-1000)"
    char[1] strand;     	"+ or - for strand"
    uint thickStart;    	"Start of where display should be thick (start codon)"
    uint thickEnd;      	"End of where display should be thick (stop codon)"
    uint reserved;       	"RGB value (use R,G,B string in input file)"
    int blockCount;     	"Number of blocks"
    int[blockCount] blockSizes; "Comma separated list of block sizes"
    int[blockCount] chromStarts;"Start positions relative to chromStart"
    string name2;       	"Alternative/human readable name"
    string cdsStartStat; 	"Status of CDS start annotation (none, unknown, incomplete, or complete)"
    string cdsEndStat;   	"Status of CDS end annotation (none, unknown, incomplete, or complete)"
    int[blockCount] exonFrames; "Reading frame of the start of the CDS region of the exon, in the direction of transcription (0,1,2), or -1 if there is no CDS region."
    string type;        	"Transcript type"
    string geneName;    	"Primary identifier for gene"
    string geneName2;   	"Alternative/human-readable gene name"
    string geneType;    	"Gene type"
    )
AS

# The name index allows a transcript to be found by accession
bedToBigBed -type=bed12+8 -tab -as="$TMP/bigGenePred.as" -extraIndex=name "$TMP/select.bgp" "$TMP/chrom.sizes" "$OUT"

echo "Wrote $OUT ($(wc -l < "$TMP/select.bgp" | tr -d ' ') transcripts)"
