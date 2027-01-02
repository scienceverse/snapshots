# Study registrations

Snapshots of study registries: when a study was registered, when it
started, its planned sample size, its primary outcomes, and more. These are
the facts needed to check whether a published study matches what was
registered. [metacheck](https://github.com/scienceverse/metacheck)'s
`prereg_check` uses them, the Registrations tab of the
[Scienceverse Database](https://www.scienceverse.org/scienceverse-database/)
searches them, and they are useful for research on registration itself.

This file describes the `registries/` folder of the snapshots in full. How
the folder fits in with the rest of the project (the map of all parts), how
the EOSC computer updates it, where the copies are and how to repair an
update are described in the [main README](../README.md). The files
themselves are on the `data` branch of this repository and in the EOSC
storage container `metacheck`:

```
https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/registries/...
https://raw.githubusercontent.com/scienceverse/snapshots/data/registries/...
```

## Sources

| Folder(s) | Source | Records | How it is collected | Updated | Terms |
|---|---|---|---|---|---|
| `ctgov` | [ClinicalTrials.gov](https://clinicaltrials.gov/) (US National Library of Medicine) | 616,730 studies | its public API (version 2), 1,000 studies per request | weekly, Saturday 03:00 UTC: the studies changed since the last download; every 182 days all studies | public domain (US government work) |
| 16 folders, see below | [WHO International Clinical Trials Registry Platform](https://trialsearch.who.int/) (ICTRP) | 496,546 trials | the search portal's XML export, by month of registration, one request at a time, with WHO's consent | weekly, Monday 03:00 UTC: the months of the last 90 days again, and any days no stored export covers. The portal can be searched by date of registration only, so a trial that changes later is found by a check every three months (2 January, April, July, October), which exports every trial again by the start of its number and compares it with the table | [WHO ICTRP terms](https://www.who.int/tools/clinical-trials-registry-platform/network/who-data-set/downloading-records-from-the-ictrp-database): credit WHO ICTRP, keep the data current, show the date WHO processed them, no marketing, promotional or commercial use |
| `osf` | [OSF Registries](https://osf.io/registries) (Center for Open Science) | 330,207 registrations | the OSF API (version 2), 100 registrations per request, without a personal token; registrations the OSF no longer lists come from an earlier download (up to May 2024) | weekly, Thursday 03:00 UTC: the registrations made since the last download | [OSF terms of use](https://github.com/CenterForOpenScience/cos.io/blob/master/TERMS_OF_USE.md); registrations remain their authors' own, and each registration's page gives its licence, if it has one |
| `aspredicted` | [AsPredicted](https://aspredicted.org/) (Wharton Credibility Lab) | 60,583 public preregistrations (123 more were left out because their PDF could not be read with certainty) | AsPredicted has no list or bulk download: the public preregistrations' PDF files, from a download of July 2024, the Internet Archive and aspredicted.org, read by metacheck's `data-raw/aspredicted_snapshot.R` on another computer; since then, every day, the preregistrations AsPredicted adds to its backup at the Internet Archive (item `aspredicted`), read from their PDF files on the EOSC computer; the PDF files are not kept | daily (`update.sh aspredicted`); nothing is published when nothing was added | [AsPredicted terms of use](https://aspredicted.org/terms@): authors are told that every preregistration they make a shareable PDF of will eventually be findable by a web search (item 5), and public preregistrations are archived permanently in the Internet Archive (item 8); preregistrations remain their authors' own |
| `prospero` | [PROSPERO](https://www.crd.york.ac.uk/PROSPERO/) (Centre for Reviews and Dissemination, University of York) | 531,727 systematic reviews | the API its own pages use, with CRD's consent, one record at a time, about three per second | daily, 19:00 UTC: the reviews registered since the last update; a review that changes later is not read again | CRD agrees that it may be shared here, as a backup that also reduces the load on PROSPERO; credit PROSPERO (CRD, University of York) |

PROSPERO's files are named after the first 11 characters of the review's
number (`prospero/CRD42018088.parquet`).

### The registries from the WHO ICTRP

The ICTRP gathers the registries of the WHO network, several of which are
hard to reach otherwise. Each trial is filed under the registry of its own
number:

| Folder | Registry | Records | Files |
|---|---|---|---|
| `anzctr` | Australian New Zealand Clinical Trials Registry (ANZCTR) | 28,989 | 22 |
| `chictr` | Chinese Clinical Trial Registry (ChiCTR) | 132,525 | 220 |
| `cris` | Clinical Research Information Service, Korea (CRiS) | 12,381 | 14 |
| `ctri` | Clinical Trials Registry - India (CTRI) | 121,006 | 194 |
| `irct` | Iranian Registry of Clinical Trials (IRCT) | 47,706 | 242 |
| `itmctr` | International Traditional Medicine Clinical Trial Registry (ITMCTR) | 10,911 | 20 |
| `jrct` | Japan Registry of Clinical Trials (jRCT) | 14,696 | 46 |
| `lbctr` | Lebanese Clinical Trials Registry (LBCTR) | 98 | 1 |
| `omon` | Overview of Medical Research in the Netherlands (OMON; the Dutch register, with NL and NTR numbers in the crosswalk) | 31,503 | 41 |
| `pactr` | Pan African Clinical Trials Registry (PACTR) | 7,005 | 19 |
| `rebec` | Brazilian Clinical Trials Registry (ReBEC) | 9,906 | 9 |
| `repec` | Peruvian Clinical Trial Registry (REPEC) | 1,801 | 1 |
| `rpcec` | Cuban Public Registry of Clinical Trials (RPCEC) | 484 | 1 |
| `slctr` | Sri Lanka Clinical Trials Registry (SLCTR) | 566 | 1 |
| `tctr` | Thai Clinical Trials Registry (TCTR) | 14,466 | 31 |
| `umin` | UMIN Clinical Trials Registry (UMIN-CTR) | 62,503 | 64 |

The ICTRP gives the items of the WHO Trial Registration Data Set, in the
current version of each registration. Where it has several exports of one
number, the newest (by the date WHO processed it) is kept. Trials of five
registries are deliberately left out of these folders: ClinicalTrials.gov
(which has its own, fuller snapshot), and ISRCTN, the EU registers EudraCT
and CTIS, and DRKS, which metacheck reads one registration at a time with
readers of its own; metacheck looks a number up in these files before it
asks a registry, and the ICTRP's fewer items would then take the place of
the reader's. The numbers of those registries do appear in the crosswalk.

Other registries (the AEA RCT Registry, PreclinicalTrials.eu, the Animal
Study Registry, INPLASY and others) are read one registration at a time by
metacheck's readers, from their public websites, and are not in the
snapshots.

### The OSF registrations

The OSF registrations are preregistrations of all kinds (psychology and the
social sciences above all), made with one of the OSF's templates. The
answers are given in named columns where a template asks for an item that
metacheck reads (hypotheses, sample size, analysis plan and others, as
metacheck's `osf_prereg_extract()` reads them), and every answer is also
given as it was entered, in `responses_json`, under the template's own
question keys. `osf_questions.parquet` gives the wording of those
questions, by template and key, and `osf_templates.parquet` each template
as the OSF gives it.

### The AsPredicted preregistrations

AsPredicted's preregistrations answer the same eight or nine questions
(hypothesis, dependent variable, conditions, analyses, outliers and
exclusions, sample size, anything else, and whether data were already
collected). Their answers are in the columns of metacheck's preregistration
schema that the OSF's registrations use for the same questions (as
metacheck's `ap_schema()` reads them), so the two can be searched and
compared together. The authors' names and e-mail addresses are in the
private part only.

## Layout

```
registries/
  manifest.json              every file, with its records, size and checksum; the
                             prefix length of each registry; sources and terms
  fields.tsv                 the columns, and the item of each source they come from
  ctgov/NCT0458.parquet      the studies whose number starts with NCT0458 (769)
  ctgov/changes/             (once in use) studies that changed after the ctgov files were written:
    <day>/NCT07.parquet        those first downloaded as they are now on that day
    index.parquet              each such study's number (id) and file (path)
  anzctr/ACTRN12618.parquet  one folder per registry, files named the same way
  osf/2c.parquet             the OSF registrations whose id starts with 2c
  osf/changes/               (once in use) as for ctgov
  osf_questions.parquet      the questions of each OSF template version
  osf_templates.parquet      each OSF template version as the OSF gives it
  crosswalk/euctr.parquet    numbers of one registry (here EudraCT) given as secondary
                             ids of records in other registries
```

Sizes now: ClinicalTrials.gov is 801 files, 920 MB in total, a median of
1.2 MB and 767 records per file. The OSF registrations are 1,023 files,
2.6 GB in total, a median of 2.8 MB and 356 records per file (larger per
record, because every answer is kept as given). The 16 ICTRP registries are
926 files, 324 MB. The crosswalk is 30 files with 88,970 numbers.

## Finding a record

For a number N of registry R, in the form metacheck's `registration_ids()`
gives (such as `NCT04582994`, `ACTRN12618000123456` or, for the OSF, the
five-character id such as `2c34e`):

1. Take R's `prefix_length` from `manifest.json` (`registries.<R>.prefix_length`).
2. Take the first `prefix_length` characters of N, and write every
   character other than a letter, a digit or `-` as `_`.
3. The record is in `registries/R/<that>.parquet`, in the row whose `id` is
   N. If R's manifest entry lists no file of that name, the snapshot does
   not hold N.

**Changes first.** If R's manifest entry has `changes` with `records`
above 0, first read `registries/R/changes/index.parquet`. When N is in its
`id` column, the current record is in the file named in `path`, not in the
file of step 3. (See "Changes" below.)

**Numbers from other registries.** A number known to a registry only as
another registry's secondary id (an EudraCT number of a trial registered on
ClinicalTrials.gov, an old NTR number of a Dutch trial, a Japanese JAPIC
number) is in `registries/crosswalk/<registry of N>.parquet`, column `key`.
That row gives the `registry` and `id` of the record that names it; look
that record up as above.

`manifest.json` repeats these rules in its `lookup` field.

### How the prefix length is chosen

For each registry, `publish.R` takes the shortest start of the numbers for
which 95% of the files hold at most 2,000 records (a few dense ranges, such
as ClinicalTrials.gov's early numbers, hold more; the largest ctgov file has
5,754 records). Once chosen, a registry keeps its prefix length as long as
that 95% point stays between 500 and 4,000 records, so the files keep their
names from one update to the next. The current lengths range from 2 (OSF)
to 13 (ITMCTR).

## Changes (ClinicalTrials.gov and the OSF)

The studies on ClinicalTrials.gov that change in a week are spread over
most of its 801 files, and the OSF's new registrations have random ids, so
the 2,400 or so of a week fall in about 90% of its 1,023 files. Writing
every changed file each week would add about 0.8 GB (ClinicalTrials.gov)
and 2.5 GB (OSF) to the GitHub history every week, because GitHub keeps
every version. These two registries are therefore published as large files
plus changes:

- The large files (the layout above) are written again only when
  - a new full download of the source is published (ClinicalTrials.gov
    downloads all studies again every 182 days; the OSF is not downloaded
    in full again),
  - they were written more than 365 days ago,
  - a sample of them (three large files and the files of the newest day of
    changes) no longer holds the rows the source table gives for their
    records (for example after metacheck changes how it reads a record),
  - the manifest entry does not yet say when the large files were written,
    or
  - `SNAPSHOTS_REBASE=1` is set.
- In between, each update adds a folder `registries/<R>/changes/<day>/` with
  the records whose `snapshot_date` is that day (first downloaded as they
  are now on that day), in files of at most about 2,000 records, named by
  the start of their numbers with a prefix length chosen for that day. It
  rewrites `registries/<R>/changes/index.parquet`, which gives, for every
  record changed since the large files were written, the file that now
  holds it. A day whose records have all changed again later is removed.

For the OSF, the weekly update fetches new registrations only, so its
changes hold new registrations; edits, withdrawals and ended embargoes of
older registrations reach the snapshot when its large files are written
again, at the latest once a year.

The manifest entry of such a registry then has these extra fields:
`base_through` (the last download the large files hold), `base_written`
(the day they were written), `base_records` (the records in them) and
`changes`: `records` (records in the index), `index` (the index file's
entry) and `days` (for each day: `date`, `prefix_length`, `records` and
`files`).

At present the manifest entries of `ctgov` and `osf` have none of these
fields and there is no `changes/` folder: their files were all written in
full. The next update of each writes all its files once more and records
`base_through`; the weekly updates after that add `changes/` folders.

## Columns

### The common columns

Every file of every registry has these 22 columns (empty where a source
lacks the item). In all registries but the OSF they come first, in this
order; in the OSF's files `sample_size_text` comes later, among the OSF's
own columns. A source's other columns follow.

| Column | Type | Meaning | Filled by |
|---|---|---|---|
| `id` | text | the registration number, in the form metacheck's `registration_ids()` gives | all |
| `registry` | text | the registry's short name, the same as the folder (`ctgov`, `anzctr`, `osf` ...) | all |
| `source` | text | where the record was taken from: `ctgov`, `ictrp`, `osf` or `aspredicted` | all |
| `url` | text | the registration's page: on ClinicalTrials.gov, on the registry's own site as the ICTRP gives it (or the ICTRP's own page when it gives none), or on the OSF | all |
| `title` | text | the public (brief) title | all |
| `date_registered` | text, `YYYY-MM-DD` | the day the registration was submitted (ClinicalTrials.gov: first submitted; ICTRP: date of registration; OSF: date registered) | all |
| `date_start` | text, `YYYY-MM-DD` or `YYYY-MM` | the start of the study (ClinicalTrials.gov: start date; ICTRP: date of first enrolment) | ctgov, ICTRP |
| `registered_prospectively` | true/false | whether `date_registered` is on or before `date_start`; empty when the start date is a month only and registration fell in that month, or a date is missing. For ICTRP trials without the dates, the registry's own answer (WHO's item "prospective registration") is used | ctgov, ICTRP |
| `days_registered_after_start` | whole number | `date_registered` minus `date_start`, in days; negative when registered before the start | ctgov, ICTRP |
| `sample_size` | whole number | the planned (or, when the study is finished, actual) number of participants: ClinicalTrials.gov's enrolment count; the first number of the ICTRP's target size; for the OSF only when the whole answer is a number | all (OSF rarely) |
| `sample_size_text` | text | the answer about the sample size as written | ICTRP, OSF, AsPredicted |
| `primary_outcomes` | text | the primary outcome measures (ClinicalTrials.gov: one per line) | ctgov, ICTRP |
| `secondary_outcomes` | text | the secondary outcome measures | ctgov, ICTRP |
| `conditions` | text | the conditions or health problems studied (ClinicalTrials.gov: one per line; ICTRP: separated by `;`) | ctgov, ICTRP |
| `interventions` | text | the interventions (ClinicalTrials.gov: names, one per line) | ctgov, ICTRP |
| `study_type` | text | the kind of study in the registry's own words (`INTERVENTIONAL`, `Interventional`, or the OSF template's answer) | all |
| `status` | text | recruitment status (ClinicalTrials.gov: overall status; ICTRP: recruitment status); for the OSF `public` or `withdrawn` (from the API's items withdrawn and embargoed) | all |
| `sponsor` | text | the lead or primary sponsor (an organisation, or a person where the registry names one as sponsor) | ctgov, ICTRP |
| `countries` | text | countries of recruitment, separated by `;` | ICTRP |
| `secondary_ids` | text | other numbers of the study, as the registry gives them | ctgov, ICTRP |
| `date_last_update` | text | the last update of the registration, as the source gives it (ClinicalTrials.gov and the OSF `YYYY-MM-DD`; the ICTRP's "last refreshed on", often written out, such as `7 September 2026`) | all |
| `snapshot_date` | text, `YYYY-MM-DD` | ClinicalTrials.gov: the day of the first download that gave the record as it is now; ICTRP: the day WHO ICTRP processed the trial; OSF: the day the download that gave it was made (for registrations the OSF no longer lists, the day of the earlier download) | all |

A file whose rows did not change is not written again, even if a later
download confirmed them; its rows keep the `snapshot_date` of the update
that last changed one of them. The date of the last update of a registry is
its `snapshot_date` in `manifest.json`.

### Columns of ClinicalTrials.gov

After the common columns: `official_title`, `acronym`, `date_first_posted`
(first posted on the website), `date_start_type` (actual or estimated),
`date_primary_completion`, `date_completion`, `description` (brief
summary), `description_detailed`, `keywords`, `phases`, `primary_purpose`,
`randomization` (allocation), `design_model` (intervention model),
`design_model_observational`, `blinding` (masking), `blinding_who` (who is
masked), `sample_size_type` (actual or estimated), `arms` (arm group
labels), `intervention_types`, `primary_outcomes_time_frame`,
`primary_outcomes_description`, `secondary_outcomes_time_frame`,
`other_outcomes`, `eligibility_criteria`, `eligibility_sex`,
`eligibility_minimum_age`, `eligibility_maximum_age`,
`eligibility_healthy_volunteers`, `documents` (labels of uploaded
documents, such as a protocol), `data_sharing` (plan to share individual
participant data), `data_sharing_description` and `has_results` (true when
results are posted). `fields.tsv` gives the item of the API that fills each.

### Columns of the ICTRP registries

After the common columns: `source_register` (the registry as the ICTRP
names it), `registry_url` (the registration's page as the ICTRP gives it),
`scientific_title`, `acronym`, `prospective_who` (the registry's own answer
to "prospective registration", Yes or No), `funding` (source of support),
`design`, `phase`, `eligibility_criteria` (inclusion criteria),
`exclusion_criteria`, `ethics_approval` (ethics review status),
`ethics_approval_date`, `date_processed` (the date and time WHO ICTRP
processed the trial), `ictrp_id` (the trial's id in the ICTRP, usually the
same as `id`) and `ids` (every registration number of the trial, its own
and its secondary ids, in the form `registration_ids()` gives, separated by
`; `). Text given as HTML (the Dutch register) is turned into plain text.

### Columns of the OSF

Each of the OSF's files has 566 columns: the common columns, the columns
the OSF's API gives for every registration, and one column for each
question that metacheck reads from the templates. `fields.tsv` lists every
one with the item it comes from (rows with `registry` `osf`). The columns
from the API are: `template_name`, `template_id`, `date_created`,
`date_modified`, `embargo_end_date`, `ia_url` (the copy at the Internet
Archive), `date_withdrawn`, `withdrawal_justification`, `osf_description`,
`osf_category`, `tags`, `subjects`, `article_doi` (the DOI of the paper the
authors linked), `doi` (the registration's own DOI; empty where the OSF
gives none, and `10.17605/OSF.IO/<id>` does not exist then), `license`,
`license_year`, `storage_region`, `original_response_id`,
`latest_response_id`, `registered_from` (the project registered),
`root_id`, `parent_id`, `provider` (the registry on the OSF, such as `osf`
or a community registry), `has_data`, `has_materials`, `has_analytic_code`,
`has_papers`, `has_supplements` (the authors' own answers about what they
share), `responses_json` (every answer as given, under the template's own
question keys; for a key such as `131-76`, the wording is under the part
after the dash in `osf_questions.parquet`), `registered_meta_json` (the
answers in the OSF's older form, for text that `responses_json` lacks), and
`listed_by_osf` (false for registrations found only in the download of May
2024, which the OSF no longer lists). The question columns include
`research_questions`, `study_design_overview`, `randomization`, `blinding`,
`existing_data`, `data_collection_procedures`, `sample_size_rationale`,
`stopping_rule`, `manipulated_variables`, `measured_variables`, `indices`,
`statistical_tests`, `inference_criteria`, `data_exclusion_criteria`,
`missing_data_handling` and many more, one for each kind of question in
each template.

### Columns of AsPredicted

AsPredicted's files have the common columns, the columns of metacheck's
preregistration schema its questions fill, and what the PDF gives besides.
`fields.tsv` gives the question of each (rows with `registry`
`aspredicted`). The schema columns are `research_questions` (the
hypothesis), `design_dependent_variables`, `study_design_overview` (the
conditions), `statistical_tests` (the analyses), `outliers_and_exclusions`,
`exploratory_analyses` (the secondary analyses of form version 1.05),
`sample_size_text`, `additional_comments` (anything else),
`existing_data_explanation` (the answer about data collection) and
`date_created`; `template_name` is `AsPredicted` and `template_version` the
form's version. `registered_prospectively` is true when the answer about
data collection is that none were collected, and empty for "It's
complicated". The other columns describe the PDF: `AP_number` (the
preregistration's number), `AP_anonymous`, `AP_bundle`, `AP_status`,
`AP_public` and `public_date` (when it was made public), `created_raw` and
`public_raw` (the dates as written), `n_questions`, `form`,
`other_questions` (questions of forms that are not one of the usual
versions), `pages`, `title_lines`, `footer_text`, `footer_url`,
`footer_archive_url`, `pdf_producer`, `pdf_created`, `pdf_generated`,
`file_size`, `problems` (what the reading found odd) and `backup_name`.

### `fields.tsv`

A table separated by tabs, one row per column of each source (made from
metacheck's `prereg_registry_fields.tsv`, without the private columns):

| Column | Meaning |
|---|---|
| `registry` | the source: `ctgov`, `ictrp`, `osf` or `prospero` |
| `format` | the source's format, such as `ClinicalTrials.gov API v2 (2024-)` or `OSF API v2` |
| `path` | the item in the source (a path in the API's JSON, an element of the ICTRP's XML) |
| `label` | the item's name in the source's own documentation, where it has one |
| `field` | the column in the snapshot |
| `type` | the type of value |
| `notes` | anything needed to read the column |

It also has PROSPERO's rows, which describe the columns PROSPERO's files
will have when it is published.

### `crosswalk/<registry>.parquet`

One file per registry whose numbers occur as secondary ids, 30 files (from
`aea` to `utn`; among the largest `nl` with 30,809 numbers, `euctr` with
22,524, `ntr` with 6,359 and `japic` with 5,207):

| Column | Meaning |
|---|---|
| `key` | the number, in the form `registration_ids()` gives |
| `key_registry` | the registry of that number (the same for the whole file) |
| `registry` | the registry of the record that gives the number |
| `id` | the number of that record |

A number given by several records has several rows. A record's own number
is not listed.

### `osf_questions.parquet`

The wording of every question of every OSF template version (2,355
questions of 83 versions):

| Column | Meaning |
|---|---|
| `template_id` | the template version (as in the OSF files' `template_id`) |
| `template_name` | its name, such as `OSF Preregistration` |
| `template_version` | its version number |
| `position` | the question's place in the template |
| `key` | the key of the answer in `responses_json` |
| `section` | the section of the template the question is in |
| `question` | the question as the template asks it |
| `help` | the help text the template gives |
| `example` | the example the template gives |
| `type` | the kind of answer, as the template names it (such as `long-text-input`, `single-select-input`, `file-input`) |
| `options` | the choices, for a question with a list of answers |
| `column` | the column of the OSF files that holds the answer, where metacheck reads it into one |

### `osf_templates.parquet`

Each OSF template version as the OSF gives it, so that the answers in
`responses_json` can be read without asking the OSF (metacheck's
`osf_schema_labels()` takes the questions' labels from it): `template_id`,
`template_name`, `template_version` and `schema_json` (the template's
schema, as JSON text).

### `changes/index.parquet`

Two columns: `id` (the number of a record changed since the large files
were written) and `path` (the file, under `registries/<R>/changes/<day>/`,
that holds its current version).

## `manifest.json`

| Field | Meaning |
|---|---|
| `topic` | `registries` |
| `layout_version` | the version of this layout (1); it changes only if the way to find a file changes |
| `generated` | when the manifest was written (UTC) |
| `lookup` | the rules for finding a record, in words |
| `common_columns` | the 22 common columns, in order |
| `registries` | one entry per registry: `registry`, `name`, `sources` (each with `key`, `name`, `url` and `terms`), `snapshot_date` (the newest `snapshot_date` of its records), `records`, `prefix_length`, `files`, and, for a registry with changes, the fields described under "Changes" |
| `crosswalk` | the entries of the crosswalk files |
| `tables` | the entries of `osf_questions` and `osf_templates` |

Each file entry has `path` (from the top of the container or branch),
`records`, `bytes`, `sha256` (the checksum of the file, to check a
download) and `data_hash` (a checksum of the rows, without
`snapshot_date`, which `publish.R` uses to tell whether a file has to be
written again).

## What is not in the public copy, and why

The registries give the names and contact details of the people who
registered or ran a study, and the OSF lists each registration's authors.
None of this is needed to study what was registered, and a public table of
hundreds of thousands of names and e-mail addresses invites misuse, so it
is not published here. `registries/private.R` decides what is left out:

- **Columns about people**: the contact (name, affiliation and e-mail), the
  OSF's contributors and their profile ids, who registered a study,
  copyright holders, custom citations, and every column whose name is about
  authors, contacts, e-mail, phone, fax, ORCIDs, affiliations,
  investigators, collaborators, reviewers or uploaders (for example the
  OSF's `authors`, `corresponding_author_orcid` and `suggested_reviewers`).
  The rule goes by column name, so columns of new OSF templates or new
  registries are left out too. Columns about methods, such as how a
  systematic review will contact the authors of studies, and about
  organisations (`sponsor`, `funding`, conflicts of interest) stay.
- **Answers about people in the OSF's JSON** (`responses_json`,
  `registered_meta_json`): the answers to questions about authors, names,
  contacts, e-mail, affiliations and ORCIDs are set to `null`, so the JSON
  keeps all its keys.
- **E-mail addresses in all other text** (descriptions, outcomes, answers)
  are replaced by `[e-mail address removed]`.

Names in free text (a description that says who will run the study) are
not removed: they cannot be found reliably, and they are what the
registrants chose to write in a public registration.

The left-out data are kept in scienceverse/snapshots-private, in the same
layout (`registries_private/<registry>/<file>.parquet`, by `id`), so that
the snapshot can be rebuilt as the registries gave it. Every publish stops
if an e-mail address is left in a public column, or if a JSON text was made
invalid, and each update checks that `contact` is not a public column.

## Making a snapshot

The download scripts are in metacheck's `data-raw/` folder. All of them
resume where they stopped, and write to the folder set by the environment
variable `METACHECK_SNAPSHOT_DIR` (default `~/metacheck_snapshots`), under
a folder per source:

- `ctgov_snapshot.R`: `fetch` downloads all studies (three to four hours);
  `update` downloads the studies changed since the last download; `auto`
  (used weekly on the EOSC computer) updates, or downloads all studies when
  the full download is missing, unfinished or older than 182 days (the one
  before then goes to `ctgov/previous/`); `build` makes the table
  (`ctgov.parquet`), reading only the downloads it has not read before;
  `build full` reads them all again.
- `ictrp_snapshot.R`: `fetch` exports every month of registration since
  1999 (about 1,300 requests); `update` exports the months of the last 90
  days again; `gaps` exports the days no stored export covers (after
  network failures); `check` exports every trial of the registries taken
  from the ICTRP again, by the start of its number, and compares the exports
  with the table (`check/<day>/report.txt`, `changes.parquet`); `build`
  takes the exports of a finished check and makes the table (`ictrp.parquet`, and with
  `ICTRP_PARQUET_ONLY` unset also `ictrp.rds` and `ictrp.tsv.gz`).
  `publish.R` reads `ictrp.parquet` in parts: all 1.2 million trials do not
  fit in 8 GB of memory at once.
- `osf_snapshot.R`: `fetch` downloads every registration (one to two days);
  `update` adds those made since the last download; `import` adds an
  earlier download; `templates` and `contributors` fetch the questions of
  each template and long contributor lists; `build` makes the tables
  (`osf/table/*.parquet` and `questions.rds`).
- `prospero_snapshot.R`: `list` finds all record numbers; `fetch` downloads
  every record not yet stored (about two days for all); `build` makes the
  table (`prospero.parquet`), reading only the folders of downloads that
  changed.

`registries/publish.R` (in this repository) turns these tables into the
layout above. Its settings, all environment variables:

| Setting | Meaning | Default |
|---|---|---|
| `METACHECK_SNAPSHOT_DIR` | where the source tables are | `~/metacheck_snapshots` |
| `SNAPSHOTS_OUT_DIR` | the public folder, which mirrors the storage container (`<out>/registries/...`); start from a copy of what is online, as other registries keep their entries from its manifest | `<snapshot dir>/bucket` |
| `SNAPSHOTS_PRIVATE_DIR` | the private folder (`<private>/registries_private/...`), never copied to a public place; start from a copy of snapshots-private | `<snapshot dir>/private` |
| `SNAPSHOTS_SOURCES` | publish only these sources, separated by commas (such as `ictrp`); the other registries' files, manifest entries and crosswalk rows are kept | all four |
| `METACHECK_PATH` | a metacheck source folder, loaded for its registry table and its functions that read records | the installed metacheck |
| `SNAPSHOTS_GROUP_ROWS` | the most records read into memory at once | 40,000 |
| `SNAPSHOTS_REBASE` | set to anything: write all files of ClinicalTrials.gov and the OSF, instead of adding changes | not set |

`publish.R` reads a source a group of whole files at a time, splits each
group into its public and private parts with `private.R`, and writes a file
only when its rows differ from the file that is there (compared without
`snapshot_date`). Files of numbers that are gone are removed. Then it
writes the crosswalk, `osf_questions.parquet`, `osf_templates.parquet`,
`fields.tsv`, and the public and private manifests.

On the EOSC computer, `registries/eosc/update.sh` runs the download
scripts, `publish.R`, the checks and the uploads; see the
[main README](../README.md).

## Search database

`registries/search_db.R` makes one SQLite database of the common columns
of every public record of every registry (1,443,483 records, about 1.9 GB).
For ClinicalTrials.gov and the OSF it takes each record from the file of
changes that the index names, and from the large files otherwise. Its
settings: the registries folder and the output folder as arguments
(default `SNAPSHOTS_OUT_DIR/registries` and `SNAPSHOTS_SEARCH_DIR`, else
`search/`), and `SNAPSHOTS_SEARCH_URL`, the address the pieces will have
(default the folder `search/` of the EOSC container `metacheck`). Its
tables:

| Table | Contents |
|---|---|
| `registries` | one row per registry: `reg` (its number in the other tables), `registry`, `name`, `records`, `snapshot_date`, `grp` (1 for the registries of preregistrations, the OSF and AsPredicted; 2 for the others) |
| `kinds` | the kinds of study: 1 interventional, 2 observational, 3 other |
| `f` | one row per record, for the filters: `reg`, `year` (registered), `kind`, `prosp` (registered before the start: 1, 0 or empty), `n` (sample size), `grp` (1 preregistration, 2 other registration) |
| `r` | the common columns except the three long texts |
| `x` | the long texts: `interventions`, `primary_outcomes`, `secondary_outcomes`, read when a record is opened |
| `s` | the preregistrations only (OSF and AsPredicted): `template_name`, and in `z` the answers in the fields of metacheck's preregistration schema with `template_version`, as one JSON object of the fields that have an answer, compressed with zlib (a browser unpacks it with `DecompressionStream("deflate")`), read when a record is opened |
| `t` | the full-text index (FTS5) of the number, title, conditions, interventions, outcomes and sponsor, and of the preregistrations' answers in one column per group of questions: `questions` (research questions, hypotheses), `design` (design, independent and manipulated variables, blinding, randomisation), `variables` (dependent and measured variables, indices), `sample` (sample size, its rationale, stopping rule, data collection, existing data), `analyses` (statistical tests, transformations, inference criteria, exploratory analyses), `exclusions` (exclusion criteria, outliers, missing data) and `other` (description, other comments); without the texts themselves. Its column `tags` holds the filter values as words (`reg4`, `y2021`, `k1`, `p1`, `g1`), so a filter is searched together with the words |

A record's `rowid` is its place in the order of registration (records
without a date first), so a search lists the newest first without sorting.
The kind of study is read from `study_type`: observational when it says so,
interventional when it speaks of an intervention, an experiment,
randomisation or a treatment, other for any other answer. Before the
database is accepted, the script checks that it holds every record, that the
index finds 20 sampled numbers, that the filter words count the same records
as table `f`, and that SQLite's own check passes. It is cut into pieces of
10 MB (`registrations.<first 8 characters of its MD5>.sqlite3.000.png` and
onwards), described by `registrations.json`; the main README explains how
it is published and read.
