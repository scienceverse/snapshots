# Scienceverse snapshots

Snapshots of information that scientists need to look up often (study
registrations, for a start), organised so that a single record can be
retrieved quickly and without putting load on the websites that host the
original.

Many important public resources have no bulk download, or one that is hard
to use. Their websites are built for a person reading one page at a time.
Tools that check scientific papers, such as
[metacheck](https://github.com/scienceverse/metacheck), need the same
information for thousands of records, again and again. Each tool asking the
original site for every record is slow and puts load on public
infrastructure that was not built for it. Some sites block it. This
repository keeps one structured, regularly updated copy that anyone can use
instead.

## Principles

- **Small files, one lookup each.** A collection is split into
  [Parquet](https://parquet.apache.org/) files of about 1,000 records, named
  by the first part of the record's number (for example
  `registries/ctgov/NCT0123.parquet`). Looking up one record means
  downloading one small file, not the whole collection.
- **Small updates.** An update rewrites only the files with records that
  changed, so updates are quick and the history stays manageable.
- **One structure per topic.** Records from different sources on the same
  topic share the same columns (for example, every registry gives
  `date_registered`, `date_start`, `sample_size` and `primary_outcomes`), so
  they can be combined and compared.
- **An index of numbers.** Each topic has an index of all the numbers a
  record is known by, including its numbers in other sources. Any of them
  finds the record.
- **Polite and transparent collection.** Data are collected with the
  owner's consent where it is needed, with an honest user agent and few
  requests. The scripts that make each snapshot are public, so every
  snapshot can be rebuilt and checked.
- **No personal contact information.** Names, e-mail addresses, phone
  numbers, ORCIDs and account ids of the people who registered or ran a
  study are not published: they are not needed to study the research, and
  a public copy could be misused (for spam, for example). They are kept
  apart, in a private copy that is not shared. Organisations, such as
  sponsors and funders, are published.
- **Credit and terms.** Every collection names its source, the date its data
  were collected, and the source's terms of use. Follow those terms when you
  reuse the data.

## Topics

| Folder | Contents | Status |
|---|---|---|
| [registries](registries/) | Study registrations: clinical trial registries, systematic review registries and others | ClinicalTrials.gov and OSF Registries online; WHO ICTRP and PROSPERO coming |

More topics will follow, each in its own folder.

## Using the data

Each topic's README describes its sources, its columns and how to read it.
Parquet files can be read in R with
[arrow](https://arrow.apache.org/docs/r/) or
[duckdb](https://duckdb.org/docs/api/r), and in Python with pandas, pyarrow
or duckdb. metacheck will read these snapshots directly.

## Contributing

Suggestions for sources that would be useful to have here are welcome as
issues. Please say who hosts the source, what its terms of use are, and
whether it offers a bulk download or an API.
