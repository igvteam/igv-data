#!/usr/bin/env bash
# Builds a mirror of the "genomes" and "data" trees from this repository.
#
# Usage: buildMirror.sh [options] <output directory> [<host>]
#
#   <output directory>  becomes the document root: <output>/genomes/... is served
#                       as <host>/genomes/..., and <output>/data/... as <host>/data/...
#   <host>              base URL the mirror will be served from, default
#                       https://igv.org.  A bare host name is assumed to be https.
#                       A path is allowed, e.g. https://myserver/igv-data.
#
# Options:
#   --no-lists          leave the genome list files (see LISTS below) out of the
#                       mirror: they are not unpacked.  They rarely change, so with
#                       --update this leaves the deployed copies as they are.  A new
#                       mirror needs them.
#   --local             build from this checkout with git, rather than downloading.
#                       Use it to mirror work that is not pushed yet.
#   --ref <ref>         git ref to build from, implies --local.  Default "main".
#   --url <url>         download the tarball from here instead of the release asset.
#   --update            write into an existing mirror.  Without it an existing mirror
#                       is left alone, so a mistyped output directory cannot damage one.
#
# The two trees are downloaded as one tarball built by .github/workflows/genomes-tarball.yml
# and attached to the "genomes-latest" release, so curl and tar are the only requirements.
#
# data/test is not mirrored.  It is test data for IGV development, most of the size of
# the repository, and nothing in the mirrored trees refers to it.  The tarball leaves it
# out, and it is skipped when building from a checkout.
#
# The trees are unpacked and rewritten in a temporary directory, and only copied into the
# mirror once they are complete, so a failed download cannot leave a half updated mirror.
# The copy writes each file in place rather than replacing it, which needs no more than
# write permission on the file, and leaves the permissions of a file that is already
# there alone.  Nothing is ever deleted from the mirror: files in the new trees replace
# their counterparts, and anything else is left as it is.
#
# The repository is the source of truth and every internal URL in it points at
# raw.githubusercontent.com.  This script produces a copy for another host: URLs into
# the repository's genomes and data trees are repointed at <host>.  References outside
# the repository -- the genome data files under igv.org/genomes/data, for one -- are
# left alone.
#
# https://igv.org serves the same trees, but is not maintained with this script: some
# of the genome lists there are served through usage counters, which a plain copy
# would overwrite.

set -euo pipefail

RAW_PREFIX="https://raw.githubusercontent.com/igvteam/igv-data/refs/heads/main"
DEFAULT_HOST="https://igv.org"
DEFAULT_URL="https://github.com/igvteam/igv-data/releases/download/genomes-latest/igv-data.tar.gz"

# The genome server lists, relative to the genomes/ directory.  web/genomes.json and
# legacy/genomes.json are not here: they are always safe to copy.  Note this is an
# explicit list, not a "genomes.*" glob: the genomes.txt files under hubs/ are UCSC hub
# genomesFile declarations, named by the hub.txt that references them.
LISTS=(
    genomes2.tsv
    genomes3.tsv
    legacy/genomes.tab
    legacy/genomes.tsv
    legacy/genomes.txt
)

usage() {
    echo "Usage: $0 [--no-lists] [--update] [--local] [--ref <ref>] [--url <url>] <output directory> [<host>]" >&2
    exit 1
}

lists=1
update=0
local_build=0
REF="main"
URL="$DEFAULT_URL"

# The top level directories that are mirrored, and the one subtree that is not.
TREES=(genomes data)
SKIP="data/test"

while [ $# -gt 0 ]; do
    case "$1" in
        --no-lists) lists=0; shift ;;
        --update) update=1; shift ;;
        --local) local_build=1; shift ;;
        --ref) [ $# -ge 2 ] || usage; REF="$2"; local_build=1; shift 2 ;;
        --url) [ $# -ge 2 ] || usage; URL="$2"; shift 2 ;;
        -h | --help) usage ;;
        -*) echo "ERROR: unknown option: $1" >&2; usage ;;
        *) break ;;
    esac
done

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    usage
fi

OUT="$1"
HOST="${2:-$DEFAULT_HOST}"

# Accept a bare host name, and ignore a trailing slash.
case "$HOST" in
    http://* | https://*) ;;
    *) HOST="https://$HOST" ;;
esac
HOST="${HOST%/}"

if [ $update -eq 0 ]; then
    for tree in "${TREES[@]}"; do
        if [ -e "$OUT/$tree" ]; then
            echo "ERROR: $OUT/$tree already exists.  Pass --update to write into it." >&2
            exit 1
        fi
    done
fi

# The staging directory is the one thing this script removes, and it made it.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# --no-lists is done by not unpacking the lists, so a deployed copy is never touched.
EXCLUDES=(--exclude "$SKIP")
if [ $lists -eq 0 ]; then
    for list in "${LISTS[@]}"; do
        EXCLUDES=("${EXCLUDES[@]}" --exclude "genomes/$list")
    done
fi

if [ $local_build -eq 1 ]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
    ROOT="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel)"

    if ! git -C "$ROOT" rev-parse --verify --quiet "$REF^{commit}" > /dev/null; then
        echo "ERROR: no such ref: $REF" >&2
        exit 1
    fi

    echo "Building from $REF ($(git -C "$ROOT" rev-parse --short "$REF")) in $ROOT"
    git -C "$ROOT" archive "$REF" "${TREES[@]}" |
        tar -x "${EXCLUDES[@]}" -C "$STAGE"
else
    echo "Downloading $URL"
    if ! curl -f -s -S -L "$URL" | tar -xz "${EXCLUDES[@]}" -C "$STAGE"; then
        echo "ERROR: could not download and unpack the tarball" >&2
        echo "       It is published by .github/workflows/genomes-tarball.yml; use --local to" >&2
        echo "       build from this checkout instead." >&2
        exit 1
    fi
fi

STAGED=()
for tree in "${TREES[@]}"; do
    if [ ! -d "$STAGE/$tree" ]; then
        echo "ERROR: no $tree directory in the unpacked tree" >&2
        exit 1
    fi
    STAGED=(${STAGED[@]+"${STAGED[@]}"} "$STAGE/$tree")
done

# Repoint the internal URLs, while the trees are still staged.  Binary files are
# skipped by grep -I, and files without a match are left untouched.  The trailing
# slash keeps the match to this branch, and not one whose name merely starts with it.
edited=0
while IFS= read -r file; do
    sed "s|$RAW_PREFIX/|$HOST/|g" "$file" > "$file.new"
    mv "$file.new" "$file"
    edited=$((edited + 1))
done < <(grep -rIl "$RAW_PREFIX/" "${STAGED[@]}" || true)

echo "Repointed URLs in $edited file(s) to $HOST"

# Anything still pointing at the repository on raw.githubusercontent is a URL this
# script does not know how to map, another branch for instance.
if remaining="$(grep -rIoh "https://raw.githubusercontent.com/igvteam/igv-data/[^\"' ,)<]*" "${STAGED[@]}" | sort -u)" \
   && [ -n "$remaining" ]; then
    echo "WARNING: unmapped raw.githubusercontent URLs remain:" >&2
    echo "$remaining" | sed 's|^|    |' >&2
fi

# A reference into the tree that is not mirrored has been repointed at a file that
# will not be there.
if dangling="$(grep -rIoh "$HOST/$SKIP/[^\"' ,)<]*" "${STAGED[@]}" | sort -u)" \
   && [ -n "$dangling" ]; then
    echo "WARNING: references into $SKIP, which is not mirrored:" >&2
    echo "$dangling" | sed 's|^|    |' >&2
fi

if [ $lists -eq 0 ]; then
    kept=0
    for list in "${LISTS[@]}"; do
        [ -f "$OUT/genomes/$list" ] && kept=$((kept + 1))
    done
    if [ $kept -eq 0 ]; then
        echo "Left out ${#LISTS[@]} genome list file(s)"
    else
        echo "Left out ${#LISTS[@]} genome list file(s), $kept already in the mirror and untouched"
    fi
fi

# Copy the staged trees into the mirror.  "-R ... /." copies the contents of the
# directory, so an existing mirror is written into rather than nested inside itself.
for tree in "${TREES[@]}"; do
    mkdir -p "$OUT/$tree"
    if ! cp -R "$STAGE/$tree/." "$OUT/$tree/"; then
        echo "ERROR: could not copy the new tree into $OUT/$tree" >&2
        echo "       Every file it replaces has to be writable by $(id -un)." >&2
        exit 1
    fi

    # A file the copy created takes its mode from the archive, which is 644, so without
    # this the next person to update the mirror -- not necessarily this user -- would not
    # be able to write it.  A file owned by someone else cannot be chmod'ed from here.
    if ! chmod -R a+rwX "$OUT/$tree" 2> /dev/null; then
        echo "WARNING: could not set permissions on every file in $tree, some are owned by another user" >&2
    fi
done

echo "Mirror written to $OUT, to be served as $HOST/genomes and $HOST/data"
