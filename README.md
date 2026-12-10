# igv-data

Data, hubs, and genome definitions supporting [IGV](https://github.com/igvteam/igv), [igv.js](https://github.com/igvteam/igv.js), and [igv-webappp](https://github.com/igvteam/igv-webapp).

The genome definitions and hubs in this repository reference each other by their
raw.githubusercontent.com URLs, so a checkout works as is.  A copy served from another
host needs those URLs repointed at that host, which is what 'scripts/buildMirror.sh' does.
https://igv.org/genomes and https://igv.org/data are such a copy, for sites that are
unwilling to whitelist raw.githubusercontent.com.  igv.org has a deployment script of its
own, as some of the genome lists there are served through usage counters.

## Hosting the genome data

Below are steps for setting up a host for the genome data.  The instructions assume you have a server
with base url 'https://myGenomeServer/igv-data' to an 'igv-data' directory.  Adjust step 2 as needed for
your actual server url.

1. Download 'scripts/buildMirror.sh' and 'scripts/verifyMirror.py' from this repository
2. Run it

   ```buildMirror.sh /tmp/mirror https://myGenomeServer/igv-data```

3. Check it, which follows the genome lists, the hubs they reference, and the references
   into the 'data' directory

   ```verifyMirror.py /tmp/mirror https://myGenomeServer/igv-data```

4. Copy the 'genomes' and 'data' directories written to /tmp/mirror to the 'igv-data'
   directory on your server.

The script needs nothing but curl and tar: it downloads the current 'genomes' and 'data'
trees as a tarball published by the 'genomes tarball' workflow, at

```
https://github.com/igvteam/igv-data/releases/download/genomes-latest/igv-data.tar.gz
```

and repoints the URLs in it at the host given on the command line.  The mirror is about
170 MB.  'data/test', test data for IGV development and most of the size of the repository,
is not part of it: nothing in the mirrored trees refers to it.  Run it from a checkout
with '--local' to mirror work that is not pushed yet, or with '--ref <ref>' for a particular
branch or tag; both use git rather than the download.

To refresh a mirror later, run the same command with '--update'.  Without that option an
existing mirror is left alone, so a mistyped output directory cannot damage one.  The script
never deletes anything: the files in the new tree replace their counterparts, and everything
else in the mirror, including files the site has added itself, is left as it is.

The new tree is unpacked and rewritten in a temporary directory and only copied into the
mirror once it is complete, so an interrupted download cannot leave a half updated mirror.
The copy writes each file in place, which needs no more than write permission on the file
itself, and leaves the permissions of a file that is already there alone.

A file the copy creates takes its mode from the archive, which is 644, so the mirror is
left world readable and writable -- an update is not always run by the same person.  A file
owned by another user can be written but not chmod'ed from here; if an old mirror refuses to
update, one 'chmod -R a+rwX' by its owner settles it.

The genome server lists ('genomes2.tsv', 'genomes3.tsv', and 'genomes.tsv', 'genomes.txt'
and 'genomes.tab' under 'legacy') are included.  They rarely change, so '--no-lists' leaves
them out of the mirror; they are not unpacked at all, so on an update the deployed copies are
untouched.  'web/genomes.json' and 'legacy/genomes.json' are always copied.

Only URLs that point into the mirrored trees are rewritten.  References to files outside
this repository are left alone, among them the sequence and annotation files under
https://igv.org/genomes/data.

You should now have a server hosting the genome data.  What clients do with it is described below.

## Using the mirror

### IGV desktop

Users point the 'Genome server URL' on the Advanced tab of the IGV preferences window, accessed
from the "View > Preferences" menu, at the genome list file in the mirror.  Which list file
depends on the IGV version -- they are described in 'genomes/README.txt', and for versions
older than 2.17 in 'genomes/legacy/readme.txt'.  For IGV 3.0 and later that is 'genomes3.tsv':

```
https://myGenomeServer/igv-data/genomes/genomes3.tsv
```

Alternatively, in lieu of editing the genome server url interactively the following line can be added to the user's pref.properties file
located in the 'igv' folder under the user home directory.  Adjust the value for the IGV version as above.

```
IGV.genome.sequence.dir=https://myGenomeServer/igv-data/genomes/genomes3.tsv
```

### igv.js and igv-webapp

Point the "genomes" property of the igv.js configuration at the genome list in the mirror:

```
const config = {
    genomes: "https://myGenomeServer/igv-data/genomes/web/genomes.json",
    ...
}
```

igv-webapp takes the same property in its own configuration.


Note: the hosted genome data files do not contain any sequence or annotation,  only configuration and meta data in the form of text and json files.   These files reference sequence and annotation files hosted elsewhere, primarily the UCSC Genome Browser servers.
