# Study registrations

Snapshots of study registries: when a study was registered, when it started,
its planned sample size, its primary outcomes, and more. These are the facts
needed to check whether a published study matches what was registered.
[metacheck](https://github.com/scienceverse/metacheck)'s `prereg_check` uses
them, and they are useful for research on registration itself.

## Sources

| Folder | Source | Records | How it was collected | Terms |
|---|---|---|---|---|
| `ctgov` | [ClinicalTrials.gov](https://clinicaltrials.gov/) (US National Library of Medicine) | about 617,000 studies | its public API, 1,000 studies per request | public domain |
| `prospero` | [PROSPERO](https://www.crd.york.ac.uk/PROSPERO/) (Centre for Reviews and Dissemination, University of York) | about 532,000 systematic reviews | the API its own pages use, with CRD's consent, one record at a time | shared with CRD's agreement (December 2026), as a backup that also reduces the load on PROSPERO; credit PROSPERO (CRD, University of York) |
| `ictrp` | [WHO International Clinical Trials Registry Platform](https://trialsearch.who.int/) (ICTRP) | the trials of the WHO network's registries | the search portal's XML export, by month of registration, with WHO's consent | [WHO ICTRP terms](https://www.who.int/tools/clinical-trials-registry-platform/network/who-data-set/downloading-records-from-the-ictrp-database): credit WHO ICTRP, keep the data current, show the date WHO processed them, no commercial use |
| `osf` | [OSF Registries](https://osf.io/registries) (Center for Open Science) | about 330,000 registrations | the OSF API (v2), 100 registrations per request, without a personal token; registrations the OSF no longer lists come from an earlier download (up to May 2024) | [OSF terms of use](https://github.com/CenterForOpenScience/cos.io/blob/master/TERMS_OF_USE.md); registrations remain their authors' own, and each registration's page gives its licence, if it has one |

ICTRP covers registries that are hard to reach otherwise: ANZCTR (Australia
and New Zealand), ChiCTR (China), CRiS (Korea), CTRI (India), jRCT and UMIN
(Japan), IRCT (Iran), PACTR (Africa), the Dutch register (NL, NTR and
NL-OMON numbers), ReBEC (Brazil), TCTR (Thailand) and others. It gives
the items of the WHO Trial Registration Data Set, in the current version of
each registration.

The OSF registrations are preregistrations of all kinds (psychology and the
social sciences above all), made with one of the OSF's templates. Their
answers are given in the shared columns where a template asks for the item
(hypotheses, sample size, analysis plan and others, as metacheck's
`osf_prereg_extract()` reads them), and every answer as given in
`responses_json`, under the template's own question keys.
`osf_questions.parquet` gives the wording of those questions, by template
and key. The sample size is in two columns: `sample_size_text` (the answer)
and `sample_size` (only when the answer is just a number).

Other registries (ISRCTN, the EU registers EudraCT and CTIS, DRKS, the AEA
RCT Registry, PreclinicalTrials.eu, the Animal Study Registry and INPLASY)
are read one registration at a time by metacheck's readers, from their
public interfaces. They may be added here later.

## Layout

```
registries/
  manifest.json            every file, with its records, size and checksum; the
                           prefix length of each registry; sources and terms
  fields.tsv               the columns, and the item of each source they come from
  ctgov/NCT0458.parquet    the studies whose number starts with NCT0458 (about 770)
  ctgov/changes/           studies that changed after the ctgov files were written:
    2026-12-27/NCT07.parquet   those first downloaded as they are now on that day
    index.parquet              each such study's number (id) and file (path)
  anzctr/...  chictr/...   one folder per registry
  osf/2c.parquet           the OSF registrations whose id starts with 2c
  osf_questions.parquet    the questions of each OSF template version
  crosswalk/euctr.parquet  EudraCT numbers given as secondary ids of records in
                           other registries (key, key_registry, registry, id)
```

**Finding a record.** For a number N of registry R (in the form metacheck's
`registration_ids()` gives, such as `NCT04582994` or `ACTRN12618000123456`),
take the first `prefix_length` characters of N (from `manifest.json`), with
characters other than letters, digits and `-` written as `_`. The record is
in `registries/R/<that>.parquet`, in the row whose `id` is N. A number known
only as another registry's secondary id (an EudraCT number of a trial
registered on ClinicalTrials.gov, an old NTR number) is in
`registries/crosswalk/R.parquet`, which gives the registry and number of the
record.

The prefix length is chosen per registry so that 95% of the files hold at
most 2,000 records, and is kept while files stay between 500 and 4,000
records, so the layout is stable from one update to the next. An update
rewrites only the files whose records changed.

**Changes (ClinicalTrials.gov and the OSF).** The studies on ClinicalTrials.gov that
change in a week are spread over most of its 800 files, so a weekly update
would write nearly all of them again. Its files are therefore written only
after a full download (every half year); each weekly update adds a folder
`registries/ctgov/changes/<day>/` with the studies first downloaded as they
are now on that day, and rewrites `registries/ctgov/changes/index.parquet`,
which gives for every study changed since the files were written the file
that holds it now. To find study N, look it up in the index first; when it is
not there, use the file named by its prefix as above. `manifest.json` gives,
in the registry's `changes`, the index and the files of each day;
`base_through` is the last download the large files hold.

The OSF registrations are published the same way (`registries/osf/changes/`):
new registrations have random ids, so the 2,400 or so of a week fall in
about 90% of its 1,023 files. As the OSF is not downloaded in full again,
its files are written again once a year.

**Columns.** Every registry's files start with the same columns: `id`,
`registry`, `source`, `url`, `title`, `date_registered`, `date_start`,
`registered_prospectively`, `days_registered_after_start`, `sample_size`,
`sample_size_text`, `primary_outcomes`, `secondary_outcomes`, `conditions`, `interventions`,
`study_type`, `status`, `sponsor`, `countries`, `secondary_ids`,
`date_last_update` and `snapshot_date` (empty where a source lacks the item).
The sample size is a number in `sample_size` (where the registry gives one, or
the answer is just a number) and the answer as written in `sample_size_text`.
A source's other items follow. `fields.tsv` (metacheck's
`prereg_registry_fields.tsv`) lists which item of each source fills which
column.

**Sizes** (December 2026): ClinicalTrials.gov is 800 files, 919 MB in
total, a median of 1.2 MB per file. The OSF registrations are 1,023 files,
2.7 GB in total, a median of 2.8 MB per file (larger, because the answers are
kept as given). The EudraCT crosswalk is 21,015 numbers in 234 KB.

## What is not in the public copy, and why

The registries give the names and contact details of the people who
registered or ran a study, and the OSF lists each registration's authors.
None of this is needed to study what was registered, and a public table of
hundreds of thousands of names and e-mail addresses invites misuse, so it
is not published here. `registries/private.R` decides what is left out:

- **Columns about people**: the contact (name, affiliation and e-mail),
  the OSF's contributors and their profile ids, who registered a study,
  copyright holders, custom citations, and every column whose name is
  about authors, contacts, e-mail, phone, ORCIDs, affiliations,
  investigators or reviewers (for example the OSF's `authors`,
  `corresponding_author_orcid` and `suggested_reviewers`). The rule is by
  column name, so columns of new OSF templates or new registries are left
  out too. Columns about methods, such as how a systematic review will
  contact the authors of studies, stay.
- **Answers about people in the OSF's JSON** (`responses_json`,
  `registered_meta_json`): the answers to questions about authors, names,
  contacts and affiliations are set to `null`, so the JSON keeps all its
  keys.
- **E-mail addresses in all other text** (descriptions, outcomes, answers)
  are replaced by `[e-mail address removed]`.

Names in free text (a description that says who will run the study) are not
removed: they cannot be found reliably, and they are what the registrants
chose to write in a public registration.

The left-out data are kept in a private copy of the same layout
(`registries_private/`, made by `publish.R` in a separate folder), stored
on private storage only, so that the snapshot can be rebuilt as the
registries gave it. Each update checks that no e-mail address is left in
the public files before they are written.

## Making a snapshot

The download scripts are in metacheck's `data-raw/` folder for now:

- `ctgov_snapshot.R`: `fetch` downloads all studies (three to four hours);
  `update` downloads the studies changed since the last download; `auto`
  (used weekly on the EOSC) updates, or downloads all studies again when the
  full download is older than half a year; `build` makes the table, reading
  only the downloads it has not read before.
- `prospero_snapshot.R`: `list` finds all record numbers; `fetch` downloads
  every record (about two days); `build` makes the table.
- `ictrp_snapshot.R`: `fetch` exports every month of registration since
  1999; `update` exports the last 90 days again; `gaps` exports the days
  no stored export covers (after network failures); `build` makes the table
  (`ictrp.rds`, and `ictrp.parquet`, which `publish.R` reads in part: all
  1.2 million trials do not fit in a laptop's memory at once).
- `osf_snapshot.R`: `fetch` downloads every registration (one to two days);
  `import` adds an earlier download; `templates` and `contributors` fetch
  the questions of each template and long contributor lists; `build` makes
  the tables.

All scripts resume where they stopped. They write to the folder set by the
environment variable `METACHECK_SNAPSHOT_DIR`.

`registries/publish.R` (in this repository) turns their tables into the
layout above, in a local folder that mirrors the object store
(`SNAPSHOTS_OUT_DIR`), and the private part in another
(`SNAPSHOTS_PRIVATE_DIR`), which is never synced to a public place.
Publishing is then one sync of the public folder, for
example `rclone sync bucket/registries <remote>:<bucket>/registries`.
`SNAPSHOTS_SOURCES` (such as `ictrp`) publishes only some sources; the other
registries' files, index entries and crosswalk rows are kept as they are.

## Search database

`registries/search_db.R` makes one SQLite database of the common columns of
every public record of every registry, with a word index of the number,
title, conditions, interventions, outcomes and sponsor. The Registrations
tab of the [Scienceverse Database](https://www.scienceverse.org/scienceverse-database/)
searches it in the browser, which reads only the parts of the file a search
needs. It is in the EOSC container's folder `search/`:
`registrations.json` describes it, and the database itself is cut into
chunks of 10 MB, `registrations.<tag>.sqlite3.000.png` and onwards, whose
names change with each build. The EOSC computer makes it again after each
registry update (`registries/eosc/update.sh`). The script's comments list
its tables.

## Status

**Available now**, temporarily from GitHub: ClinicalTrials.gov (616,522
studies, December 2026), the OSF registrations (330,207, December 2026) and
the WHO ICTRP (496,546 trials of 16 registries, among them ANZCTR, ChiCTR,
CTRI, jRCT and UMIN, IRCT, the Dutch register and PACTR; processed by WHO
ICTRP up to 17 December 2026).
The [`data` branch](https://github.com/scienceverse/snapshots/tree/data) of
this repository holds the files in the layout above, for example
`https://raw.githubusercontent.com/scienceverse/snapshots/data/registries/ctgov/NCT0458.parquet`.
Each update is added to that branch as a new commit (the branch was started
anew on 19 December 2026, when the personal contact information was taken
out); use
`registries/manifest.json` (the date of each snapshot and a checksum of every
file), not commit ids. metacheck (0.6.0.33 and later) looks numbers up in
these files before it asks a registry.

**Coming:** PROSPERO (downloaded in December 2026; CRD has agreed that it
may be shared here, as a backup that also reduces the load on PROSPERO).

**Hosting.** GitHub is a temporary home. The data will move to European
hosting (being set up on the EOSC EU Node, with SURF as an alternative), in
the same layout, so only the base address changes, with a yearly archived
version with a DOI. The `main` branch holds the documentation and scripts.
