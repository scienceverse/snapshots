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
| `prospero` | [PROSPERO](https://www.crd.york.ac.uk/PROSPERO/) (Centre for Reviews and Dissemination, University of York) | about 532,000 systematic reviews | the API its own pages use, with CRD's consent, one record at a time | to be confirmed with CRD before the data are published here |
| `ictrp` | [WHO International Clinical Trials Registry Platform](https://trialsearch.who.int/) (ICTRP) | the trials of the WHO network's registries | the search portal's XML export, by month of registration, with WHO's consent | [WHO ICTRP terms](https://www.who.int/tools/clinical-trials-registry-platform/network/who-data-set/downloading-records-from-the-ictrp-database): credit WHO ICTRP, keep the data current, show the date WHO processed them, no commercial use |

ICTRP covers registries that are hard to reach otherwise: ANZCTR (Australia
and New Zealand), ChiCTR (China), CRiS (Korea), CTRI (India), jRCT and UMIN
(Japan), IRCT (Iran), PACTR (Africa), the Dutch register (NL, NTR and
NL-OMON numbers), ReBEC (Brazil), TCTR (Thailand) and others. It gives
the items of the WHO Trial Registration Data Set, in the current version of
each registration.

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
  anzctr/...  chictr/...   one folder per registry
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

**Columns.** Every registry's files start with the same columns: `id`,
`registry`, `source`, `url`, `title`, `date_registered`, `date_start`,
`registered_prospectively`, `days_registered_after_start`, `sample_size`,
`primary_outcomes`, `secondary_outcomes`, `conditions`, `interventions`,
`study_type`, `status`, `sponsor`, `contact`, `countries`, `secondary_ids`,
`date_last_update` and `snapshot_date` (empty where a source lacks the item).
A source's other items follow. `fields.tsv` (metacheck's
`prereg_registry_fields.tsv`) lists which item of each source fills which
column.

**Sizes** (first build, December 2026): ClinicalTrials.gov is 800 files,
922 MB in total, a median of 1.2 MB per file. The EudraCT crosswalk is
21,015 numbers in 234 KB.

## Making a snapshot

The download scripts are in metacheck's `data-raw/` folder for now:

- `ctgov_snapshot.R`: `fetch` downloads all studies (about an hour); `build`
  makes the table.
- `prospero_snapshot.R`: `list` finds all record numbers; `fetch` downloads
  every record (about two days); `build` makes the table.
- `ictrp_snapshot.R`: `fetch` exports every month of registration since
  1999; `update` exports the last 90 days again; `build` makes the table.

All scripts resume where they stopped. They write to the folder set by the
environment variable `METACHECK_SNAPSHOT_DIR`.

`registries/publish.R` (in this repository) turns their tables into the
layout above, in a local folder that mirrors the object store
(`SNAPSHOTS_OUT_DIR`). Publishing is then one sync of that folder, for
example `rclone sync bucket/registries surf:<bucket>/registries`.

## Status

**ClinicalTrials.gov is available now**, temporarily from GitHub: the
[`data` branch](https://github.com/scienceverse/snapshots/tree/data) of this
repository holds the files in the layout above, for example
`https://raw.githubusercontent.com/scienceverse/snapshots/data/registries/ctgov/NCT0458.parquet`.
That branch is replaced with a single commit at each update, so its history
does not grow.

The snapshots of PROSPERO and ICTRP are still being collected. The data will
move to a European object store (SURF Object Store, Amsterdam), in the same
layout, with a yearly archived version with a DOI, once hosting is arranged
and the terms of each source have been checked. The `main` branch holds the
documentation and scripts.
