# scienceverse/snapshots: data

This branch holds the data of [scienceverse/snapshots](https://github.com/scienceverse/snapshots),
laid out as described in [registries/README.md](https://github.com/scienceverse/snapshots/blob/main/registries/README.md).
The code and documentation are on the `main` branch.

This is a temporary home. The data will move to European hosting (the EOSC
EU Node), in the same layout, so only the base address changes.

Each update is added as a new commit. Do not build on commit ids; use
`registries/manifest.json` (the date of each snapshot and a checksum of every
file).

Now here:

- ClinicalTrials.gov (all studies, last version), from the ClinicalTrials.gov
  API of the U.S. National Library of Medicine;
- the OSF registrations, from the OSF API (Center for Open Science);
- the trials of 16 registries of the WHO network, from the WHO International
  Clinical Trials Registry Platform (ICTRP). Source: WHO ICTRP; the date WHO
  ICTRP processed each trial is in its `snapshot_date`. No commercial use.

Personal contact information (names, e-mail addresses, ORCIDs, affiliations
and account ids of people) is not included; see "What is not in the public
copy, and why" in registries/README.md.

Read one file directly, for example:

    https://raw.githubusercontent.com/scienceverse/snapshots/data/registries/ctgov/NCT0458.parquet

or download everything at once:
https://github.com/scienceverse/snapshots/archive/refs/heads/data.zip
