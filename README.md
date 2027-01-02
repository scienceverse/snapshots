# Scienceverse snapshots

This repository holds regularly updated copies ("snapshots") of public
information that tools checking scientific papers need to look up often:
study registrations from ClinicalTrials.gov, the WHO's registry network and
the OSF, and a set of smaller databases (FLoRA, Retraction Watch, journal
names from Wikidata, and the Problematic Paper Screener's lists). The copies
are cut into small files so that one record can be fetched quickly, they
hold no personal contact details, and a computer on the EOSC EU Node
updates them automatically and puts them in two public places: EOSC storage
and the `data` branch of this repository.

## How the parts fit together

The diagram below is the same in the README of each of the five
repositories of this project. The highlighted box is this repository.

```mermaid
flowchart LR
  REG[Study registries<br/>ClinicalTrials.gov, WHO ICTRP, OSF, PROSPERO]
  DBS[Other databases<br/>FLoRA, Retraction Watch, Wikidata]
  PRE[Preprint servers<br/>PsyArXiv, medRxiv and 5 more]
  JRN[Journal corpora<br/>scienceverse/papers]
  REPO[Data repositories<br/>OSF, GitHub, Zenodo ...]
  EOSC[EOSC computer eosc-small<br/>eosc-server]
  SNAP[snapshots<br/>GitHub + EOSC storage]
  PRIV[snapshots-private]
  MC[metacheck R package]
  SURF[SURF server metacheckserve<br/>surf-research-cloud]
  SITES[7 preprint report sites<br/>GitHub, every hour]
  CORPUS[Corpus runs<br/>server_corpus.R]
  PC[pCloud<br/>metacheck_downloads]
  SVDB[scienceverse-database<br/>nightly build + website]
  REG & DBS --> EOSC
  EOSC -->|public files| SNAP
  EOSC -->|contact details| PRIV
  SNAP --> MC --> SURF
  SNAP -->|registrations search| SVDB
  PRE --> SITES --> SURF
  JRN --> CORPUS --> SURF
  SURF -->|downloads| REPO
  SURF & SITES -->|crates, files, reports| PC
  PC --> SVDB
  SVDB -->|search API copy| SURF
  classDef here fill:#ffd54f,stroke:#e65100,stroke-width:3px
  class SNAP here
```

### The parts

- **Study registries**: ClinicalTrials.gov, the WHO International Clinical
  Trials Registry Platform (ICTRP), OSF Registries and PROSPERO, the public
  websites where studies are registered before they are run.
- **Other databases**: FLoRA (replications and reproductions), the
  Retraction Watch database, journal names from Wikidata, and the
  Problematic Paper Screener's lists, which metacheck uses to check
  references.
- **Preprint servers**: PsyArXiv, medRxiv, SocArXiv, EdArXiv, EcoEvoRxiv,
  MetaArXiv and SportRxiv, whose new preprints are checked one at a time.
- **Journal corpora**: collections of published journal articles in
  scienceverse/papers, checked in large batches.
- **Data repositories**: OSF, GitHub, Zenodo and other places where authors
  share their data and code; the SURF server downloads these files.
- **EOSC computer `eosc-small`**: a virtual computer on the EOSC EU Node,
  reachable over Tailscale (a private network between the project's
  computers). It runs the scheduled updates of the snapshots and the Uptime
  Kuma dashboard that watches all services. Repository
  scienceverse/eosc-server (private) holds its set-up and dashboard files.
- **scienceverse/snapshots** (public): the snapshots themselves; code and
  documentation on branch `main`, data on branch `data` and in the EOSC
  storage container `metacheck`.
- **scienceverse/snapshots-private** (private): the personal contact details
  left out of the public snapshots; its only other copy is the non-public
  EOSC storage container `metacheck-private`.
- **metacheck** (R package, branch `dev`): checks papers; reads the snapshots
  (`prereg_check`, `FLoRA()`, `retractionwatch()`, `ref_accuracy`), from the
  EOSC copy first and from GitHub when the EOSC cannot be reached.
- **SURF server `metacheckserve`** (scienceverse/surf-research-cloud): runs
  the metacheck app, its web interface and API, a sandbox in which shared
  code is run, and a copy of the Scienceverse Database search API.
- **7 preprint report sites** (Lakens/psyarxiv_metacheck to
  Lakens/sportrxiv_metacheck): every hour, a GitHub Actions run sends one
  new preprint to the SURF server and stores the files and RO-Crates on
  pCloud.
- **Corpus runs**: scienceverse-database's `scripts/server_corpus.R` sends a
  corpus from scienceverse/papers to the SURF server, with the results kept
  for the database.
- **pCloud** (`Applications/metacheck/metacheck_downloads/<site>/<id>/`): for
  each study, its RO-Crate, `files.zip`, `code.jsonl.gz`, results and report.
- **scienceverse/scienceverse-database** (public): every night at 03:41 UTC
  it builds the Scienceverse Database website on GitHub Pages from the
  crates on pCloud; its Registrations tab searches the snapshots' search
  database on the EOSC.

### Where this repository sits

This repository is the store between the registries and databases on the
left of the diagram and everything that uses them on the right. The EOSC
computer fetches the sources, turns them into the files described below,
removes personal contact details (which go to snapshots-private), and
writes the result to two public places: the storage container `metacheck`
on the EOSC and the `data` branch of this repository on GitHub. Both hold
exactly the same files in the same folders. metacheck, and through it the
SURF server, reads single records from these files instead of asking the
registries themselves; the Scienceverse Database website searches all
registrations through a database the EOSC computer builds from the same
files. The rule for readers is "EOSC first, GitHub as fallback": a reader
asks the EOSC storage first and turns to GitHub only when the EOSC does not
answer.

## Why this repository exists

Many public resources that scientists need have no bulk download, or one
that is hard to use. Their websites are made for a person who reads one
page at a time. A tool such as metacheck, which compares a paper with its
preregistration or checks whether a cited paper was retracted, needs the
same information for thousands of papers, again and again. If every run
asked the original website for every record, it would be slow, it would
put load on public services that were not built for it, and some sites
block such use. This repository keeps one structured, regularly updated
copy that any tool can read instead.

The copy is made on these principles:

- **Small files, one lookup each.** A registry is split into
  [Parquet](https://parquet.apache.org/) files (a compressed file format
  for tables, which R, Python and most data tools can read) of at most about
  2,000 records, named by the first characters of the record's number. To
  find one record, a reader downloads one file of about 1 MB, not the whole
  registry.
- **Small updates.** An update writes only the files whose records changed,
  so updates are quick and the history kept by GitHub stays manageable.
- **One structure per topic.** Records from different registries share the
  same first columns (for example `date_registered`, `date_start`,
  `sample_size` and `primary_outcomes`), so they can be combined and
  compared.
- **An index of numbers.** A study often has numbers in several registries.
  A crosswalk (a table that links the numbers) finds a record by any of
  them.
- **Polite and open collection.** Data are collected with the owner's
  consent where it is needed, with an honest description of the program in
  every request, and with few requests at a time. The scripts that make
  each snapshot are public, so every snapshot can be rebuilt and checked.
- **No personal contact information.** Names, e-mail addresses, phone
  numbers, ORCIDs, affiliations and account ids of the people who
  registered or ran a study are not published. They are not needed to study
  the research, and a public table of hundreds of thousands of names and
  addresses could be misused (for unwanted e-mail, for example). They are
  kept apart, in scienceverse/snapshots-private. Organisations, such as
  sponsors and funders, are published.
- **Credit and terms.** Every collection names its source and the source's
  terms of use, in `manifest.json`. Follow those terms when you reuse the
  data. WHO ICTRP data, for example, may not be used commercially.

## What the repository contains

A Git repository can hold several branches: separate lines of files that
share one repository. This repository uses two:

| Branch | Holds | Written by |
|---|---|---|
| `main` | the code that makes the snapshots, and the documentation (this file and `registries/README.md`) | people, by hand |
| `data` | the snapshots themselves, in the folders `registries/` and `databases/` | the EOSC computer, automatically |

Other branches that may appear on GitHub are working branches for changes
in progress; they play no part in the snapshots.

### Branch `main`

| File | What it is and does |
|---|---|
| `README.md` | this description |
| `registries/README.md` | the full description of the study registrations: sources, folders, every column, how to find a record, what is left out and why |
| `registries/publish.R` | turns the tables made by metacheck's download scripts into the files of `registries/` (one folder per registry, the crosswalk, the OSF's questions and templates, `fields.tsv` and `manifest.json`), and writes the personal contact details into a separate private folder of the same layout. Writes only the files whose records changed. |
| `registries/private.R` | the rules that decide what is personal contact information: which columns, which answers in the OSF's JSON text, and the pattern that finds e-mail addresses in all other text. Used by `publish.R` and `split_existing.R`. It stops with an error if an e-mail address is left in a public column. |
| `registries/search_db.R` | builds the search database of all public registrations (one SQLite database file with a full-text index, cut into pieces of 10 MB) that the Registrations tab of the Scienceverse Database website searches |
| `registries/split_existing.R` | splits an existing copy of `registries/` into its public and private parts, file by file. Used once, for files written before the split existed; it remains as a repair tool for any copy that still holds personal details. |
| `registries/eosc/update.sh` | the program the EOSC computer runs for each update: download, build, publish, check, upload (see "How the snapshots are updated") |
| `registries/eosc/checks.R` | the checks `update.sh` runs: that a ClinicalTrials.gov download is complete, that the new files are complete and match their checksums, and that 200 records can be looked up at each public address |
| `registries/eosc/snapshots-update@.service` | the systemd service (a description of a program for Linux's service manager) that runs `update.sh <source>` as user `ubuntu` |
| `registries/eosc/snapshots-ctgov.timer`, `-ictrp.timer`, `-osf.timer`, `-databases.timer`, `-prospero.timer`, `-aspredicted.timer` | the systemd timers (schedules kept by Linux's service manager) that start the service for each source |
| `registries/eosc/site_code.sh`, `snapshots-sitecode.service`, `snapshots-sitecode.timer` | not a registry: copies the code search and the variables of the Scienceverse Database website from its GitHub release `code-index` to the EOSC container, every 2 hours (see "The website's code search and variables") |
| `registries/eosc/backup.sh`, `snapshots-backup.service`, `snapshots-backup.timer` | not a registry: copies the stored downloads and the private tables of the EOSC computer to pCloud every week (see "The weekly copy to pCloud") |
| `databases/publish.R` | fetches the smaller databases (FLoRA, Retraction Watch, Wikidata journal names, the Problematic Paper Screener's lists), checks them, and writes `databases/` with its `manifest.json`; with the argument `online <address>` it checks that the files at a public address are the ones written |

The download scripts themselves are not in this repository. They are in
metacheck's `data-raw/` folder (`ctgov_snapshot.R`, `ictrp_snapshot.R`,
`osf_snapshot.R`, `prospero_snapshot.R`), because they use metacheck's own
functions to read registry records, so that the snapshots and metacheck
read a record in the same way.

### Branch `data`

```
README.md                       a short note on what the branch is
registries/
  manifest.json                 every file, with its records, size and checksum;
                                the prefix length of each registry; sources and terms
  fields.tsv                    which item of each source fills which column
  ctgov/NCT0458.parquet ...     ClinicalTrials.gov, 801 files
  anzctr/ chictr/ cris/ ctri/
  irct/ itmctr/ jrct/ lbctr/
  omon/ pactr/ rebec/ repec/
  rpcec/ slctr/ tctr/ umin/     16 registries from the WHO ICTRP, 926 files
  osf/2c.parquet ...            OSF Registries, 1,023 files
  prospero/CRD42011001.parquet ...  PROSPERO, 1,944 files
  osf_questions.parquet         the wording of each OSF template's questions
  osf_templates.parquet         each OSF template as the OSF gives it
  crosswalk/euctr.parquet ...   30 files: numbers given as secondary ids, by registry
databases/
  manifest.json                 version, source, licence, records and checksums of each database
  flora/flora.csv
  retractionwatch/retractionwatch.csv
  journals/journal_names.csv, journal_successions.csv, journal_links.csv
  pps/tortured.csv, scigen.csv, mathgen.csv, sbir.csv, dada.csv, suspect.csv, citejacked.csv
```

The registries folder is described in full, column by column, in
[registries/README.md](registries/README.md). The databases folder is
described below, as it has no README of its own.

What is in the snapshots now (from `registries/manifest.json`):

| Source | Registries | Records | Files | Size | Updated |
|---|---|---|---|---|---|
| ClinicalTrials.gov | 1 (`ctgov`) | 616,730 | 801 | 920 MB | weekly, Saturday |
| WHO ICTRP | 16 (see registries/README.md) | 496,546 | 926 | 324 MB | weekly, Monday |
| OSF Registries | 1 (`osf`) | 330,207 | 1,023 | 2.6 GB | weekly, Thursday |
| PROSPERO | 1 (`prospero`) | 531,727 | 1,944 | 0.9 GB | daily |
| AsPredicted | 1 (`aspredicted`) | 60,583 | 1,025 | 0.1 GB | daily |
| **Total** | 20 | 2,035,793 | 5,719 | 4.9 GB | |

PROSPERO and AsPredicted were first published on 21 December 2026. The crosswalk holds 88,992
numbers in 30 files.

Each update adds new commits (saved versions) to the `data` branch. Do not
rely on commit ids to find a version; use `registries/manifest.json` and
`databases/manifest.json`, which give the date of each snapshot and a
checksum of every file.

### The databases folder

`databases/publish.R` fetches four databases every day. For each it first
asks whether the source has a new version, and downloads and rebuilds only
when it has, or when the metacheck code that summarises it changed. A
database whose source fails keeps its last copy; the others go on. The
update counts as failed only when all four fail.

| Folder | Source | What is stored | Columns | Used by | Licence |
|---|---|---|---|---|---|
| `flora/` | FLoRA, the FORRT Library of Reproduction and Replication Attempts: the `output/flora.csv` that FORRT prepares every night in github.com/forrtproject/flora-validation | metacheck's summary of it (`.FLoRA_summarise()`), 3,101 rows | `doi_o`, `apa_ref_o` (DOI and reference of the original study), `doi_r`, `apa_ref_r`, `url_r`, `title_r`, `alt_identifier_r` (the same for the replication or reproduction), `outcome` (such as successful, failed, mixed, or the result of a computational reproduction), `outcome_quote` (the words the outcome is based on), `type` (replication or reproduction) | metacheck's `FLoRA()` and its replication check | CC BY 4.0 |
| `retractionwatch/` | the Retraction Watch database, published every night by Crossref in gitlab.com/crossref/retraction-watch-data (`retraction_watch.csv`, about 70 MB) | metacheck's summary (`.rw_summarise()`): one row per DOI, 65,757 rows | `doi`; `retractionwatch` (the kinds of notice for that paper, separated by `;`: Retraction, Expression of concern, Correction, Reinstatement); `retraction_date` (their dates, in the same order) | metacheck's `retractionwatch()` | as Crossref publishes it |
| `journals/` | Wikidata, queried through QLever's copy of Wikidata, items with an ISSN | three lists made by metacheck's own query functions | `journal_names.csv`: `title` (journal names that look like conference names, 15,064); `journal_successions.csv`: `item` (Wikidata item number), `name` (a name of that journal; 54,592 rows); `journal_links.csv`: `from`, `to` (a journal and the journal that continued it, 7,022 links) | metacheck's `ref_accuracy` module | CC0 |
| `pps/` | the Problematic Paper Screener's seven fingerprint lists (dbrech.irit.fr) | the lists as the Screener sends them: `tortured.csv` (tortured phrases, 8,356), `scigen.csv`, `mathgen.csv`, `sbir.csv`, `dada.csv` (text of known paper generators), `suspect.csv` (suspect phrases), `citejacked.csv` (hijacked journals) | `Fingerprint` (or `Fingerprint - Tortured Phrase`), `Expected Text` where the list has it, `Nb Retrieved Papers`, and `Comment` in `citejacked.csv` | metacheck's `tortured_phrases` module, which reads this copy before asking the Screener | none stated; the Screener invites everyone to screen against its lists |

`databases/manifest.json` has the date of the last change (`updated`) and,
for each database: `title`, `source` (the address of the exact file used),
`version` (the date of that version), `prepared_at` (when the source made
it), `commit` (the source's commit, where it has one), `releases` (FLoRA's
archived versions), `licence`, `records_source` (rows in the source),
`sha256_source` (the source file's checksum, used to tell whether it
changed), `summarised_by` (the metacheck version that made the summary),
`sha256_code` (FLoRA and Retraction Watch: a checksum of the code that
made the summary, used to tell whether that changed),
`records` (rows stored), `columns`, `files` (each with `path`, `bytes`,
`sha256` and `md5`), and `checked_at`, the time the daily update last found
the database current. A database whose source did not change for weeks
still has a recent `checked_at`; one whose `checked_at` is more than a few
days old means the daily update has stopped.

## How the snapshots are updated

### The computer

All updates run on `eosc-small`, a virtual computer (2 processors, 8 GB of
memory) on the EOSC EU Node, under Ubuntu Linux, user `ubuntu`. It can be
reached over Tailscale at `100.70.51.47`. Its set-up, and the dashboard that
watches it, are described in scienceverse/eosc-server. The folders the
updates use are:

| Folder on the EOSC computer | What it holds |
|---|---|
| `~/snapshots_work` | a link to `/mnt/fast/snapshots_work`, on a separate 196 GB disk |
| `~/snapshots_work/snapshots` | a copy of this repository's `main` branch: the code that runs |
| `~/snapshots_work/public` | a copy of the `data` branch, with only its last commit (a shallow copy, as the history is large and is kept on GitHub) |
| `~/snapshots_work/private` | a copy of snapshots-private's `main` branch, also with only its last commit |
| `~/snapshots_work/data` | the stored downloads of each source (`ctgov/`, `ictrp/`, `osf/`, `prospero/`), on which each update builds, plus `manifest_before.json` and `summary_<source>.txt` of the last update |
| `~/snapshots_work/search` | the last search database that was built |
| `~/snapshots_work/logs` | one log per source per month, such as `ctgov-2026-12.log` |
| `~/snapshots_work/last_<source>.txt` | the result of the last update of that source, one line |
| `~/snapshots_work/lock` | the lock file that lets one update run at a time |
| `~/metacheck` | a copy of metacheck's `dev` branch: the download scripts and the functions they use |

Uploads use three kinds of access, all kept on the EOSC computer and never
in a repository:

- **GitHub**: two deploy keys (an SSH key that gives access to one
  repository only), one for scienceverse/snapshots and one for
  scienceverse/snapshots-private, both with write access and both named
  "eosc-small updates (write)" on GitHub. The computer reaches them through
  the SSH host names `github-snapshots` and `github-snapshots-private`.
- **EOSC storage**: the rclone remote `eosc-s3` (rclone is a program that
  copies files to and from storage services). It writes to the S3 storage
  of the EOSC EU Node. S3 storage keeps files in "containers" (also called
  buckets): flat stores of files that can be read over the web, where a
  file's name can contain slashes, so that it looks like a folder.

### The schedule

The updates are started by systemd timers. All times are UTC. A timer
marked `Persistent=true` makes up a missed run as soon as the computer is
running again.

| Timer | When | Runs | What it updates |
|---|---|---|---|
| `snapshots-databases.timer` | every day, 05:00 | `update.sh databases` | `databases/` (after FORRT's nightly build of FLoRA) |
| `snapshots-ictrp.timer` | Monday, 03:00 | `update.sh ictrp` | the 16 registries from the WHO ICTRP: trials registered in the last 90 days |
| `snapshots-ictrp-check.timer` | 2 January, April, July and October, 07:00 | `update.sh ictrp-check` | the same registries: every trial exported again and compared with the table, to find trials changed after their registration (about ten hours of downloads), then the ictrp update |
| `snapshots-osf.timer` | Thursday, 03:00 | `update.sh osf` | OSF Registries |
| `snapshots-ctgov.timer` | Saturday, 03:00 | `update.sh ctgov` | ClinicalTrials.gov |
| `snapshots-prospero.timer` | every day, 19:00 | `update.sh prospero` | PROSPERO: the reviews registered since the last update |
| `snapshots-aspredicted.timer` | every day, 11:00 | `update.sh aspredicted` | AsPredicted: the preregistrations added to AsPredicted's backup at the Internet Archive, read from their PDF files; nothing is published when there are none |
| `snapshots-backup.timer` | Sunday, 09:00 | `backup.sh` (through `snapshots-backup.service`) | the copy of the stored downloads and the private tables to pCloud (see below) |
| `snapshots-sitecode.timer` | every 2 hours, at :20 | `site_code.sh` (through `snapshots-sitecode.service`) | the Scienceverse Database website's code search and variables in the container (see below) |

Only one update runs at a time. A second one waits for the lock, for at
most 12 hours, and then gives up and reports a failure. `site_code.sh` has
its own lock and runs beside the updates. The downloads of the three-monthly
ICTRP check also run beside the other updates, as they take many hours and
change nothing but their own folder (`data/ictrp/check/<day>/`); the check
waits for its turn only when its downloads are done. WHO agreed to one
request at a time, so the check and the weekly ICTRP download share a lock
of their own (`~/snapshots_work/who.lock`): a weekly update that starts
while the check downloads makes its table without downloading.

### The website's code search and variables

The Scienceverse Database website (scienceverse/scienceverse-database, on
GitHub Pages) has a search of the studies' code and a search of their
variables. The code search is a database file of about 320 MB in pieces of
10 MB, plus the code texts in about 3,400 small files; the variables are two
files of together about 325 MB (`vars.json` and `vars_stats.json`). Together
they were most of the website, while GitHub Pages allows at most 1 GB. The
website's nightly build therefore puts them, packed, on the release
`code-index` of that repository: `code-index.tar.gz` and `vars-index.tar`,
each followed by its checksum (`.sha256`). `registries/eosc/site_code.sh`,
run every 2 hours on the EOSC computer, compares each checksum with the one
it copied last. When one is new, it downloads and checks the packed file,
unpacks it, checks that every piece is there, and copies the pieces to the
public container `metacheck`: the code search to `site-code/`, the variables
to `site-vars/`. The variables are stored compressed (gzip, about 30 MB) and
sent with `Content-Encoding: gzip`, so that a browser unpacks them itself.
Last it writes the descriptions that the website reads first,
`site-code/code.json` and `site-vars/vars.json`, with the full addresses of
the pieces and `Cache-Control: no-cache`. The pieces' names carry a tag that
changes whenever their content changes, so a new index never replaces a file
that an open page reads; the pieces of the index before stay, older ones are
removed. Each run writes one line to `status/sitecode_update.txt` and
`~/snapshots_work/last_sitecode.txt`, and its output to
`~/snapshots_work/logs/sitecode-<year>-<month>.log`. Nothing in them is
personal: the code is what the studies shared, the variables their names,
labels and statistics.

### The weekly copy to pCloud

The published files are in four places, but the stored downloads they are
built from (`~/snapshots_work/data/<source>/`) are only on the EOSC computer:
PROSPERO's records of reviews it no longer lists, every OSF and ICTRP download,
the AsPredicted tables. `registries/eosc/backup.sh`, every Sunday at 09:00,
packs each source's folder and the private tables (`~/snapshots_work/private`,
without its git store, which is on GitHub) into one tar file each, and copies
them to pCloud, folder `Applications/metacheck/backups/eosc-small/`, with rclone
(remote `pcloud`). `current/<name>.tar` is the newest copy of each folder, with
its checksum (`.tar.sha256`); a copy a newer one replaced moves to
`old/<day>/` and is kept for 5 weeks. `current/kuma/` holds Uptime Kuma's
database as its nightly copy in the EOSC container has it. The tar files list
their files in a fixed order, so an unchanged folder gives the same file and is
not sent again. The folders are packed while the registry updates wait for the
lock (about 10 minutes); the upload runs after it is given back. Each run
writes one line to `status/backup_update.txt` and
`~/snapshots_work/last_backup.txt` (counts and sizes only), and its output to
`~/snapshots_work/logs/backup-<year>-<month>.log`. To restore a folder:
`rclone copy pcloud:backups/eosc-small/current/<name>.tar .` and
`tar -xf <name>.tar -C ~/snapshots_work/data` (`-C ~/snapshots_work` for
`private.tar`).

### What one update does

`registries/eosc/update.sh <source>` is the whole update. Every step writes
to the month's log. A step that fails stops the update; nothing is
uploaded until every check has passed; an update started again goes on from
the stored downloads.

**Before anything else**, it stops if the work disk has less than 2 GB
free. It updates its own copy of this repository (`git pull`; a failure
stops the update), and its copy of metacheck's `dev` branch (a failure is
noted, and the copy that is there is used). It removes the personal tokens
`OSF_PAT` and `GITHUB_PAT` from its environment, so that downloads never use
a personal account.

**For `databases`**: it makes `~/snapshots_work/public` equal to the `data`
branch on GitHub, runs `databases/publish.R`, commits and sends (pushes) the
changes to the `data` branch, uploads `databases/` to the EOSC container
`metacheck`, and then runs `databases/publish.R online` twice: once against
the EOSC address and once against GitHub at the new commit. Each check
downloads the manifest and every file and compares them with the files
written. The upload and the checks also run when nothing changed, so a
place that missed an earlier upload gets it now.

**For a registry** (`ctgov`, `ictrp`, `osf`, `prospero`):

1. **Download and build** the source's table, with metacheck's scripts:

   | Source | Download | Build |
   |---|---|---|
   | `ctgov` | `ctgov_snapshot.R auto`: the studies changed since the last download; every 182 days all studies again; then `checks.R ctgov fetch` checks that every download is complete | `ctgov_snapshot.R build`, only when a download is newer than the table |
   | `ictrp` | `ictrp_snapshot.R update` (the months of the last 90 days again) and `gaps` (any days no stored export covers) | `ictrp_snapshot.R build`, Parquet only; it takes the exports of a finished check |
   | `ictrp-check` | first `ictrp_snapshot.R check` (every trial of the 16 registries again, by the start of its number; then a comparison with the table), then as `ictrp` | as `ictrp` |
   | `osf` | `osf_snapshot.R update` (registrations made since the last download), `templates` (the questions of each template), `contributors` (long lists of contributors) | `osf_snapshot.R build` |
   | `prospero` | `prospero_snapshot.R list` and `fetch` (new reviews only) | `prospero_snapshot.R build`, with 2 processor cores, Parquet only: only the folders of downloads with new reviews are read |

   The ICTRP check writes `data/ictrp/check/<day>/report.txt`: per registry
   the trials compared, changed, new and not covered, and the number of trials
   changed per item. It is copied to `status/ictrp_check_report.txt` in the
   EOSC container. `changes.parquet` beside it lists every changed item with
   its old and new text, and `old_versions.parquet` keeps the replaced rows.
   When more than a fifth of the compared trials changed, the check's exports
   are not taken into the table and the log says so; after reading the
   report, `ICTRP_CHECK_ACCEPT=1 update.sh ictrp` takes them.

   With `SNAPSHOTS_PUBLISH_ONLY=1` this step is skipped, and the table that
   is already there is published.
2. **Publish into copies of what is online.** It makes `public` and
   `private` equal to their branches on GitHub, keeps the public manifest as
   `manifest_before.json`, stops if the private manifest is missing (without
   it the other registries' private files would be dropped), and runs
   `registries/publish.R` with `SNAPSHOTS_SOURCES=<source>`, so that only
   this source's files change and every other registry keeps its files,
   manifest entries and crosswalk rows. Then `checks.R <source> files`
   checks the result: no registry has disappeared from the manifest; every
   registry has a private part; the source has at least 99% of the records
   it had before; the record counts of files, days of changes and the index
   of changes add up; every file the public and private manifests list is
   there and matches its sha256 checksum (a fingerprint of the file's
   contents); and `contact` is not a public column. It writes a one-line
   summary, such as "616730 records (616522 before) of 1 registry, 801 of
   801 files new or changed, snapshot date 2026-12-20".
3. **Upload**, private part first, then public, and GitHub before the EOSC:
   the private files to snapshots-private (`main`) and to the EOSC container
   `metacheck-private`, then the public files to the `data` branch and to
   the EOSC container `metacheck`. On GitHub, the changes are committed in
   parts of at most about 1 GB (GitHub refuses a single push over 2 GB),
   with `manifest.json` and `fields.tsv` in the last commit, so that the
   manifest never names a file that is not yet there. On the EOSC, the data
   files are copied first, compared with the local ones, then the manifest
   is copied, and only then are files no longer listed removed.
4. **Look records up** at both public addresses: `checks.R <source> online`
   picks one record from each of 200 files (a quarter of them from files of
   changes, where there are any), looks each up through metacheck's own
   reader at the EOSC address, and then at GitHub at the new commit (an
   address by commit is not held in GitHub's cache), and checks that each
   record equals the row in the file written.
5. **Rebuild the search database** of all registries' public records with
   `registries/search_db.R`, and upload it to the EOSC container's folder
   `search/`: first the new pieces, then `registrations.json` (which names
   them, and is sent with "Cache-Control: no-cache" so that browsers always
   ask for the newest), then old pieces are removed, and finally it checks
   that the first piece online begins as an SQLite database does. The
   published files are already online at this point, so a failure here is
   reported as a warning with the update and does not make the update
   count as failed.
6. **Tidy up**: `public` and `private` are made equal to GitHub again with
   only their last commit, to free disk space. A warning is added if less
   than 5 GB is free.

At the end, the result is written to `~/snapshots_work/last_<source>.txt`
and uploaded to `status/<source>_update.txt` in the EOSC container
`metacheck`, for example:

```
2026-12-20T10:06:37Z OK ctgov update: 616730 records (616522 before) of 1 registry, 801 of 801 files new or changed, snapshot date 2026-12-20; free disk: 157G
```

A failed update writes `FAILED` and the step that failed in the same place.

### Where the copies go

| Copy | Address | Who can read it |
|---|---|---|
| EOSC container `metacheck`, folders `registries/`, `databases/`, `search/`, `status/` | `https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/` | everyone; the container's file list can also be read |
| GitHub, branch `data` of this repository | `https://raw.githubusercontent.com/scienceverse/snapshots/data/` | everyone |
| EOSC container `metacheck-private`, folder `registries_private/` | not public | holders of the EOSC storage keys |
| GitHub, scienceverse/snapshots-private, branch `main` | private repository | members with access |
| The EOSC computer's working copies | `~/snapshots_work/public` and `~/snapshots_work/private` | the computer's users |

### How to see whether the updates work

- The status files: `https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/status/ctgov_update.txt`,
  and the same for `ictrp_update.txt`, `osf_update.txt` and
  `databases_update.txt` (a file appears after a source's first update).
- The `generated` field of `registries/manifest.json` and the `checked_at`
  fields of `databases/manifest.json`.
- The commit messages of the `data` branch, which carry each update's
  summary line.
- The Uptime Kuma dashboard on the EOSC computer (scienceverse/eosc-server)
  watches four things of the snapshots: that the EOSC copy of
  `registries/manifest.json` can be reached, that it was generated in the
  last 35 days, that `status/ctgov_update.txt` reports `OK ctgov update`, and
  that the GitHub copy of `registries/manifest.json` can be reached.
- On the EOSC computer: `systemctl list-timers 'snapshots-*'` shows the next
  and last run of each timer, and `~/snapshots_work/logs/` the logs.

## How to read and use the snapshots

### Addresses

The same file is at the same path under both public addresses:

```
https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/registries/ctgov/NCT0458.parquet
https://raw.githubusercontent.com/scienceverse/snapshots/data/registries/ctgov/NCT0458.parquet
```

Use the EOSC address first, and GitHub when the EOSC does not answer. To
download everything at once, use
`https://github.com/scienceverse/snapshots/archive/refs/heads/data.zip`
(about 4 GB), or copy the EOSC container with rclone or any S3 program.

### Finding one record

1. Read `registries/manifest.json`. For the registry you want, take its
   `prefix_length`.
2. Take the first `prefix_length` characters of the registration number
   (in the form metacheck's `registration_ids()` gives, such as
   `NCT04582994`), and write every character other than a letter, a digit
   or `-` as `_`.
3. The record is in `registries/<registry>/<those characters>.parquet`, in
   the row whose `id` is the number.

A number that a registry knows only as another registry's secondary id
(such as a EudraCT number of a trial registered on ClinicalTrials.gov) is
in `registries/crosswalk/<registry of that number>.parquet`, which gives
the registry and number of the record that holds it.
[registries/README.md](registries/README.md) gives the details, including
the files of changes of ClinicalTrials.gov and the OSF.

In R, with the arrow package:

```r
base <- "https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck"
m <- jsonlite::read_json(file.path(base, "registries/manifest.json"))
id <- "NCT04580043"
len <- m$registries$ctgov$prefix_length
file <- paste0(gsub("[^A-Za-z0-9-]", "_", substr(id, 1, len)), ".parquet")
tmp <- tempfile(fileext = ".parquet")
download.file(file.path(base, "registries/ctgov", file), tmp, mode = "wb")
x <- arrow::read_parquet(tmp)
x[x$id == id, ]
```

In Python, `pandas.read_parquet()` or `pyarrow` read the same files; duckdb
can query them directly over the web.

### Through metacheck

metacheck reads the snapshots by itself; you do not need to download
anything. `prereg_check` and the registry readers look a registration up in
the snapshots before they ask the registry (for ClinicalTrials.gov, the
registries of the WHO ICTRP and the OSF); `FLoRA()`, `retractionwatch()`,
`ref_accuracy` and `tortured_phrases` look in `databases/` for a newer copy
than the one built into the package. By default it tries the EOSC address,
then GitHub. You can change this with an R option:

```r
options(metacheck.snapshot.url = "C:/my_copy")   # a folder with the same layout
options(metacheck.snapshot.url = FALSE)          # do not use the snapshots
```

### The search database

`registries/search_db.R` builds one SQLite database (a database kept in a
single file) of the 22 common columns of every public record, with a
full-text index (a list of every word and the records it occurs in, so
that a word search does not have to read every record) of the number,
title, conditions, interventions, outcomes and sponsor. It is about 1.9 GB
and is stored in the EOSC container's folder `search/` in pieces of 10 MB,
named `registrations.<code>.sqlite3.000.png`, `.001.png` and so on, where
`<code>` changes with each build. The pieces end in `.png` only so that web
servers do not compress them, because a compressed file cannot be read in
parts; they are not images. `search/registrations.json` describes the
current build: the address of its pieces, the size, the number of records
(1,443,483 now), the range of registration years, when it was built, and the
records and snapshot date of each registry. The Registrations tab of the
[Scienceverse Database](https://www.scienceverse.org/scienceverse-database/)
reads it in the browser and downloads only the parts of the file a search
needs. The script's opening comments list its tables.

## How to repair it

| Problem | What to do |
|---|---|
| An update failed | Read the line in `status/<source>_update.txt` or `~/snapshots_work/last_<source>.txt`, then the end of `~/snapshots_work/logs/<source>-<year>-<month>.log`, which names the step. Fix the cause and start the update again: `sudo systemctl start snapshots-update@<source>.service`, or run `~/snapshots_work/snapshots/registries/eosc/update.sh <source>` as `ubuntu`. Downloads go on where they stopped. |
| The upload failed after the table was built | While the EOSC storage refuses the keys ("403 SignatureDoesNotMatch", which happened on 2026-12-21 and 2026-12-23 for a few hours), `update.sh` tries each upload to the EOSC again every 30 minutes for up to 6 hours; the log says so. If it still failed, or another upload failed, run `SNAPSHOTS_PUBLISH_ONLY=1 ~/snapshots_work/snapshots/registries/eosc/update.sh <source>`: it skips the download and publishes the table that is there. |
| The website's code search or variables were not copied | Read `status/sitecode_update.txt`, then `~/snapshots_work/logs/sitecode-<year>-<month>.log`. A wrong checksum usually means the release was being replaced; the next run tries again. To copy the same index again, remove `~/snapshots_work/site_code/done_code.sha256` (or `done_vars.sha256`) and run `sudo systemctl start snapshots-sitecode.service`. |
| The weekly copy to pCloud failed | Read `status/backup_update.txt`, then `~/snapshots_work/logs/backup-<year>-<month>.log`. Check that pCloud answers: `rclone about pcloud:`. Start it again with `sudo systemctl start snapshots-backup.service`. |
| An AsPredicted update added nothing for a long time | Read `~/snapshots_work/data/aspredicted/update/last.txt` and `files.tsv` (what was done with each PDF of the backup). PDFs that could not be read correctly are in `update/review/` with the reasons in `review.tsv`; they are not added. |
| "waited 12 hours for another update" | Another update is still running, or has hung. Check with `systemctl list-units 'snapshots-update@*'` and look in its log. |
| "less than 2 GB of free disk" | Free space on `/mnt/fast`. The largest items are the stored downloads in `~/snapshots_work/data/`; `ctgov/previous/` holds the ClinicalTrials.gov downloads made before the current full download and is not used by the updates. |
| "no private index file" | `~/snapshots_work/private/registries_private/manifest.json` is missing: the copy of snapshots-private failed. Check that the deploy key still works (`ssh -T github-snapshots-private`). |
| A check failed ("CHECK FAILED: ...") | Nothing was uploaded. The message says what differs. Common causes: a download that stopped half-way (run the update again), or a change in metacheck that reads records otherwise (look at metacheck's recent commits). |
| The search database warning | The registries were published; only the search database is old. Run `Rscript ~/snapshots_work/snapshots/registries/search_db.R ~/snapshots_work/public/registries ~/snapshots_work/search` after the next update, or wait for the next registry update. |
| A file on GitHub and on the EOSC differ | The next update of that source copies and compares everything again. To force it at once, run the update with `SNAPSHOTS_PUBLISH_ONLY=1`. |
| Personal information found in a public file | Add the column name or pattern to `registries/private.R` and publish the affected source again (all its files are written again when their rows change). For a copy made elsewhere, `registries/split_existing.R <copy> <public out> <private out>` splits it. |
| A timer is missing on the EOSC computer | Copy the `.timer` and `.service` files from `registries/eosc/` to `/etc/systemd/system/`, then run `sudo systemctl daemon-reload` and `sudo systemctl enable --now snapshots-<source>.timer`. |
| The EOSC computer is lost | Both public copies and both private copies hold the full snapshots. A new computer needs R, the packages metacheck uses, rclone with an `eosc-s3` remote, the two deploy keys with SSH host names `github-snapshots` and `github-snapshots-private`, copies of this repository and of metacheck's `dev` branch at the paths above, and the timers. The stored downloads would be made again by the download scripts (`fetch`), which takes hours (ClinicalTrials.gov, WHO ICTRP) to days (OSF, PROSPERO). |

To build a snapshot on another computer, set `METACHECK_SNAPSHOT_DIR` (where
the downloads go), run the download scripts from a metacheck folder, and
then run `registries/publish.R` with `SNAPSHOTS_OUT_DIR` (the public
folder, which should start as a copy of the `data` branch),
`SNAPSHOTS_PRIVATE_DIR` (the private folder, a copy of snapshots-private),
`METACHECK_PATH` (the metacheck folder) and, if you want only some sources,
`SNAPSHOTS_SOURCES`. [registries/README.md](registries/README.md) lists
every setting.

## Contributing

Suggestions for sources that would be useful here are welcome as issues.
Please say who hosts the source, what its terms of use are, and whether it
offers a bulk download or an API.
