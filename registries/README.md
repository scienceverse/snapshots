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

## Layout (planned)

```
registries/
  ctgov/NCT0000.parquet ... NCT0699.parquet   about 1,000 studies each
  prospero/...
  ictrp/...
  index.parquet       every registration number, including secondary ids,
                      and the file and row of its record
  fields.tsv          the columns, and the item of each source they come from
```

The columns are the same for every source where the source has the item.
`fields.tsv` lists, for each source, which of its items fills which column.
That table is metacheck's `prereg_registry_fields.tsv`. Every record also
gives its source, the date it was collected and a link to the original.

## Making a snapshot

The scripts are in metacheck's `data-raw/` folder for now:

- `ctgov_snapshot.R`: `fetch` downloads all studies (about an hour); `build`
  makes the table.
- `prospero_snapshot.R`: `list` finds all record numbers; `fetch` downloads
  every record (about two days); `build` makes the table.
- `ictrp_snapshot.R`: `fetch` exports every month of registration since
  1999; `update` exports the last 90 days again; `build` makes the table.

All scripts resume where they stopped. They write to the folder set by the
environment variable `METACHECK_SNAPSHOT_DIR`.

## Status

The first complete snapshots of ClinicalTrials.gov, PROSPERO and ICTRP are
being collected. The files above will appear here once the layout is
finished and the terms of each source have been checked.
