# Publish snapshots of study registries in the layout of this repository's
# registries/ topic: one folder per registry, the records in Parquet files of
# at most about 2,000 records named by the start of their number, a crosswalk
# of the numbers records have in other registries, and a manifest of all
# files. Files whose records did not change are not written again, so a sync
# to the object store uploads only what changed.
#
#   Rscript registries/publish.R
#
# Reads the tables made by metacheck's data-raw/ctgov_snapshot.R,
# prospero_snapshot.R, ictrp_snapshot.R, osf_snapshot.R and
# aspredicted_snapshot.R (build step) from
# METACHECK_SNAPSHOT_DIR (default ~/metacheck_snapshots), only those named in
# SNAPSHOTS_SOURCES if set (such as "ctgov"). Tables in Parquet are read a
# group of records at a time (SNAPSHOTS_GROUP_ROWS, default 40,000), so a
# source larger than the computer's memory can be published. Registries of
# other sources keep their entries in the manifest and the crosswalk that are
# in the output folder, so start from a copy of what is online. Writes to
# SNAPSHOTS_OUT_DIR (default <snapshot dir>/bucket), whose contents mirror the
# object store: <out>/registries/... is s3://<bucket>/registries/...
# Uses metacheck's registry table to put numbers in their usual form: set
# METACHECK_PATH to a metacheck source folder, or install metacheck.
#
# Personal contact information (names, e-mail addresses, ORCIDs, account ids
# of people) is not published: private.R splits each registry's records, and
# the private parts go to SNAPSHOTS_PRIVATE_DIR (default <snapshot dir>/private)
# as registries_private/<registry>/<file>.parquet, in the same layout, with a
# manifest of their own. That folder is never synced to the public store.

snapshot_dir <- path.expand(trimws(Sys.getenv("METACHECK_SNAPSHOT_DIR", "~/metacheck_snapshots")))
out_dir <- path.expand(trimws(Sys.getenv("SNAPSHOTS_OUT_DIR", file.path(snapshot_dir, "bucket"))))
topic_dir <- file.path(out_dir, "registries")
dir.create(topic_dir, recursive = TRUE, showWarnings = FALSE)
private_dir <- path.expand(trimws(Sys.getenv("SNAPSHOTS_PRIVATE_DIR", file.path(snapshot_dir, "private"))))
private_topic_dir <- file.path(private_dir, "registries_private")
dir.create(private_topic_dir, recursive = TRUE, showWarnings = FALSE)
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
source(file.path(if (is.na(here)) "registries" else here, "private.R"))
mc_path <- Sys.getenv("METACHECK_PATH", "")
if (nzchar(mc_path)) suppressMessages(devtools::load_all(mc_path, quiet = TRUE)) else suppressMessages(library(metacheck))
mc <- asNamespace("metacheck")

log_line <- function(...) cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), ..., "\n")

target <- 2000 # the most records a file should hold
layout_version <- 1

# The sources: where each table comes from, and its terms
sources <- list(
  ctgov = list(
    name = "ClinicalTrials.gov API v2 (US National Library of Medicine)",
    url = "https://clinicaltrials.gov/data-api/about-api",
    terms = "Public domain (US government work); see https://clinicaltrials.gov/about-site/terms-conditions"),
  prospero = list(
    name = "PROSPERO (Centre for Reviews and Dissemination, University of York)",
    url = "https://www.crd.york.ac.uk/PROSPERO/",
    terms = paste("Collected and shared with CRD's agreement (December 2026), as a backup that also reduces",
                  "the load on PROSPERO; credit PROSPERO (Centre for Reviews and Dissemination, University of York)")),
  ictrp = list(
    name = "WHO International Clinical Trials Registry Platform (ICTRP), XML export",
    url = "https://trialsearch.who.int/",
    terms = paste("WHO ICTRP terms: credit WHO ICTRP as the source, keep the data current, show the date",
                  "the data were processed by WHO ICTRP, no marketing, promotional or commercial use;",
                  "https://www.who.int/tools/clinical-trials-registry-platform/network/who-data-set/downloading-records-from-the-ictrp-database")),
  osf = list(
    name = "Open Science Framework (Center for Open Science), API v2 registrations",
    url = "https://osf.io/registries",
    terms = paste("OSF terms of use: https://github.com/CenterForOpenScience/cos.io/blob/master/TERMS_OF_USE.md;",
                  "registrations remain their authors' own, and each registration's page gives its licence, if it has one")),
  aspredicted = list(
    name = "AsPredicted (Wharton Credibility Lab), public preregistrations read from their PDF files",
    url = "https://aspredicted.org/",
    terms = paste("AsPredicted Terms of Use (https://aspredicted.org/terms@): authors are told that every",
                  "preregistration they make a shareable PDF of will eventually be findable by a web search (item 5),",
                  "and public preregistrations are archived permanently in the Internet Archive (item 8);",
                  "preregistrations remain their authors' own"))
)

# Names of registries that are not in metacheck's registry table
more_names <- c(osf = "OSF Registries", aspredicted = "AsPredicted")

# The columns every registry's files have (NA where a source lacks the item),
# first and in this order; a source's other columns follow. The contact is in
# the private part only
common <- c("id", "registry", "source", "url", "title", "date_registered", "date_start",
            "registered_prospectively", "days_registered_after_start", "sample_size", "sample_size_text",
            "primary_outcomes", "secondary_outcomes", "conditions", "interventions",
            "study_type", "status", "sponsor", "countries", "secondary_ids",
            "date_last_update", "snapshot_date")

# Registration numbers in the form metacheck's registration_ids() gives
# (rows of the registry table for numbers; the context words some forms need
# in an article are not needed here)
registries <- mc$.prereg_registries()
registries <- registries[registries$kind %in% "number", , drop = FALSE]
registries$context <- NA
numbers_in <- function(text) {
  text <- ifelse(is.na(text), "", as.character(text))
  if (!length(text)) return(mc$.prereg_numbers_in(text, registries))
  # in chunks: hundreds of thousands of texts at once take gigabytes for each pattern
  do.call(rbind, lapply(split(seq_along(text), (seq_along(text) - 1) %/% 100000), \(i) {
    f <- mc$.prereg_numbers_in(text[i], registries)
    f$i <- i[f$i]
    f
  }))
}

first_number <- function(x) {
  x <- gsub("(?<=[0-9])[,.](?=[0-9]{3}\\b)", "", as.character(x), perl = TRUE)
  m <- regexpr("[0-9]+", x)
  out <- rep(NA_integer_, length(x))
  out[!is.na(m) & m > 0] <- suppressWarnings(as.integer(regmatches(x, m)))
  out
}

# --- the sources as tables of records ---------------------------------------
#
# A source is published one group of records at a time, so that no table of a
# whole source has to fit in memory (the OSF's and ICTRP's do not fit in the
# 8 GB of the computer that runs the updates). Each read_<source>() gives
# NULL, or a list of
# - index: a data frame of every record's registry, id, source and
#   snapshot_date, and the secondary_ids and ids the crosswalk is made of;
# - rows(registry, ids): the full records of those numbers of a registry.

# dates as text, as the files have them
as_text_dates <- function(x) {
  x[] <- lapply(x, \(v) if (inherits(v, c("POSIXct", "Date"))) format(v) else v)
  x
}

index_columns <- c("registry", "id", "source", "snapshot_date", "secondary_ids", "ids")

# A table that is in memory already
frame_source <- function(x) {
  x <- as_text_dates(x)
  list(index = x[, intersect(index_columns, names(x)), drop = FALSE],
       rows = function(registry, ids) x[x$registry %in% registry & x$id %in% ids, , drop = FALSE])
}

# A table in Parquet (one file, or a folder of files) of a source that has
# one registry: the index is read once, and each group of records with a
# filter on the numbers. The range filter lets arrow skip the files and row
# groups that hold no number of the group; arrow compares text by its bytes,
# hence the sort by bytes (radix)
parquet_source <- function(path, registry, source, finish = identity) {
  ds <- arrow::open_dataset(path)
  index <- as.data.frame(dplyr::collect(dplyr::select(ds, dplyr::any_of(index_columns))))
  index$registry <- registry
  index$source <- source
  list(index = as_text_dates(index), rows = function(r, ids) {
    ids <- sort(unique(ids), method = "radix")
    lo <- ids[1]
    hi <- ids[length(ids)]
    x <- as.data.frame(dplyr::collect(dplyr::filter(ds, id >= lo, id <= hi, id %in% ids)))
    x$registry <- registry
    x$source <- source
    finish(as_text_dates(x))
  })
}

# ClinicalTrials.gov: ctgov.parquet, written by ctgov_snapshot.R build, or
# else ctgov.rds
read_ctgov <- function() {
  path <- file.path(snapshot_dir, "ctgov", "ctgov.parquet")
  if (file.exists(path)) return(parquet_source(path, "ctgov", "ctgov"))
  path <- file.path(snapshot_dir, "ctgov", "ctgov.rds")
  if (!file.exists(path)) return(NULL)
  x <- readRDS(path)
  x$registry <- "ctgov"
  x$source <- "ctgov"
  frame_source(x)
}

# PROSPERO: prospero.parquet, written by prospero_snapshot.R build, or else
# prospero.rds
read_prospero <- function() {
  add_url <- \(x) {
    if (is.null(x$url)) x$url <- paste0("https://www.crd.york.ac.uk/PROSPERO/view/", x$id)
    x
  }
  path <- file.path(snapshot_dir, "prospero", "prospero.parquet")
  if (file.exists(path)) return(parquet_source(path, "prospero", "prospero", add_url))
  path <- file.path(snapshot_dir, "prospero", "prospero.rds")
  if (!file.exists(path)) return(NULL)
  x <- readRDS(path)
  x$registry <- "prospero"
  x$source <- "prospero"
  frame_source(add_url(x))
}

# ICTRP's items under metacheck's field names (prereg_registry_fields.tsv),
# each trial under the registry of its own number. Trials of registries with a
# snapshot of their own (ClinicalTrials.gov) are left out, and so are those of
# registries metacheck reads with a reader of its own (ISRCTN, EudraCT, DRKS,
# CTIS): metacheck looks a number up in these files before it asks the
# registry, and ICTRP's items would take the place of the reader's (ISRCTN's
# history of each item, for example).
read_ictrp <- function(skip = c("ctgov", "isrctn", "euctr", "drks", "ctis")) {
  # ictrp.parquet (with each trial's prefix, trial_prefix) is read in part:
  # only the columns used, and without the trials of the registries left out
  # (half of ICTRP is ClinicalTrials.gov); first the numbers and dates, to
  # choose each number's record, then the records a group at a time
  path <- file.path(snapshot_dir, "ictrp", "ictrp.parquet")
  if (!file.exists(path)) return(NULL)
  ds <- arrow::open_dataset(path)
  fields <- mc$.prereg_registry_fields("ictrp")
  fields <- fields[!is.na(fields$path) & fields$path %in% names(ds), , drop = FALSE]
  cols <- intersect(names(ds), c(fields$path, "TrialID", "ids", grep("^Contact_", names(ds), value = TRUE)))
  prefixes <- c(ctgov = "NCT", isrctn = "ISRCTN", euctr = "EUCTR", drks = "DRKS", ctis = "CTIS")
  drop <- unname(prefixes[intersect(skip, names(prefixes))])
  trials <- dplyr::filter(ds, !trial_prefix %in% drop)
  path_of <- \(field) fields$path[match(field, fields$field)]
  # the index: each trial's registry and number, the newest export of each
  # number (EUCTR gives one per country), and the numbers for the crosswalk
  ix <- as_text_dates(as.data.frame(dplyr::collect(dplyr::select(trials, dplyr::any_of(
    c("TrialID", "ids", path_of("secondary_ids"), path_of("date_processed")))))))
  own <- numbers_in(ix$TrialID)
  own <- own[!duplicated(own$i) & !own$registry %in% skip, , drop = FALSE]
  first_ids <- ix$ids[own$i]
  ix <- ix[own$i, , drop = FALSE]
  index <- data.frame(registry = own$registry, id = own$id, source = "ictrp", TrialID = ix$TrialID,
                      date_processed = ix[[path_of("date_processed")]],
                      secondary_ids = ix[[path_of("secondary_ids")]])
  index$ids <- first_ids[match(index$TrialID, ix$TrialID)]
  log_line("ICTRP:", nrow(index), "trials of registries published from ICTRP")
  index <- index[order(index$date_processed, decreasing = TRUE), , drop = FALSE]
  index <- index[!duplicated(paste(index$registry, index$id)), , drop = FALSE]
  index$snapshot_date <- substr(as.character(index$date_processed), 1, 10)
  log_line("ICTRP:", nrow(index), "records")
  rm(ix, own, first_ids)
  list(index = index, rows = function(r, ids) {
    tids <- index$TrialID[index$registry %in% r & index$id %in% ids]
    x <- as_text_dates(as.data.frame(dplyr::collect(dplyr::select(dplyr::filter(trials, TrialID %in% tids), dplyr::all_of(cols)))))
    ictrp_records(x, fields, skip)
  })
}

# ICTRP's trials (the columns of the export) as records
ictrp_records <- function(x, fields, skip) {
  # the registry and number of each trial's own id
  own <- numbers_in(x$TrialID)
  own <- own[!duplicated(own$i) & !own$registry %in% skip, , drop = FALSE]
  x <- x[own$i, , drop = FALSE]
  out <- as.data.frame(lapply(stats::setNames(fields$path, fields$field), \(p) x[[p]]))
  out$ictrp_id <- out$id
  out$registry <- own$registry
  out$id <- own$id
  out$source <- "ictrp"
  out$url <- ifelse(is.na(out$registry_url), paste0("https://trialsearch.who.int/Trial2.aspx?TrialID=", out$ictrp_id),
                    out$registry_url)
  # dates in one form; ChiCTR and ITMCTR give 1990-01-01 for no date
  out$date_registered <- mc$.ictrp_date(out$date_registered)
  out$date_registered[out$date_registered %in% "1990-01-01"] <- NA
  out$date_start <- mc$.ictrp_date(out$date_start)
  out$ethics_approval_date <- mc$.ictrp_date(out$ethics_approval_date)
  out$sample_size <- first_number(out$sample_size)
  out$registered_prospectively <- mc$.ctgov_prospective(out$date_registered, out$date_start)
  out$days_registered_after_start <- as.integer(mc$.ctgov_date(out$date_registered) - mc$.ctgov_date(out$date_start))
  who <- is.na(out$registered_prospectively) & !is.na(out$prospective_who)
  out$registered_prospectively[who] <- tolower(out$prospective_who[who]) %in% "yes"
  # text given as HTML (the Dutch register)
  for (f in intersect(c("primary_outcomes", "secondary_outcomes", "interventions", "conditions",
                        "eligibility_criteria", "exclusion_criteria", "design"), names(out))) {
    html <- which(grepl("<[a-zA-Z/][^>]*>", out[[f]]))
    out[[f]][html] <- vapply(out[[f]][html], mc$.prospero_text, character(1), USE.NAMES = FALSE)
  }
  # the contact: name, affiliation and e-mail
  part <- \(v) {
    v <- ifelse(is.na(v), "", v)
    vapply(strsplit(v, ";", fixed = TRUE), \(p) {
      p <- unique(trimws(p))
      p <- p[nzchar(p) & !p %in% "Selecteer"]
      if (length(p)) paste(p, collapse = "; ") else NA_character_
    }, character(1))
  }
  name <- trimws(paste(ifelse(is.na(part(x$Contact_Firstname)), "", part(x$Contact_Firstname)),
                       ifelse(is.na(part(x$Contact_Lastname %||% NA)), "", part(x$Contact_Lastname %||% NA))))
  contact <- cbind(ifelse(nzchar(name), name, NA), part(x$Contact_Affiliation), part(x$Contact_Email))
  out$contact <- apply(contact, 1, \(r) if (all(is.na(r))) NA_character_ else paste(r[!is.na(r)], collapse = ", "))
  out$snapshot_date <- substr(as.character(out$date_processed), 1, 10)
  # one record per number: the newest export
  out <- out[order(out$date_processed, decreasing = TRUE), , drop = FALSE]
  out <- out[!duplicated(paste(out$registry, out$id)), , drop = FALSE]
  out$ids <- x$ids[match(out$ictrp_id, x$TrialID)]
  out
}

# The registrations on the OSF, with the answers to each template's questions:
# the folder osf/table/ of Parquet files written by osf_snapshot.R build, or
# else osf.rds
read_osf <- function() {
  path <- file.path(snapshot_dir, "osf", "table")
  if (dir.exists(path) && length(list.files(path, "\\.parquet$"))) return(parquet_source(path, "osf", "osf"))
  path <- file.path(snapshot_dir, "osf", "osf.rds")
  if (!file.exists(path)) return(NULL)
  frame_source(as.data.frame(readRDS(path)))
}

# The fields of the OSF's columns: the API's item, or the template's question
osf_fields <- function(columns) {
  items <- c(
    id = "id", url = "links.html", title = "attributes.title",
    template_name = "attributes.registration_supplement",
    template_id = "relationships.registration_schema.data.id",
    date_created = "attributes.date_created", date_modified = "attributes.date_modified",
    date_registered = "attributes.date_registered", date_last_update = "attributes.date_modified",
    embargo_end_date = "attributes.embargo_end_date", ia_url = "attributes.ia_url",
    status = "attributes.withdrawn, attributes.embargoed", date_withdrawn = "attributes.date_withdrawn",
    withdrawal_justification = "attributes.withdrawal_justification",
    osf_description = "attributes.description", osf_category = "attributes.category",
    tags = "attributes.tags", subjects = "attributes.subjects", article_doi = "attributes.article_doi",
    registered_by = "relationships.registered_by.data.id",
    registered_from = "relationships.registered_from.data.id",
    root_id = "relationships.root.data.id", parent_id = "relationships.parent.data.id",
    provider = "relationships.provider.data.id", has_data = "attributes.has_data",
    has_materials = "attributes.has_materials", has_analytic_code = "attributes.has_analytic_code",
    has_papers = "attributes.has_papers", has_supplements = "attributes.has_supplements",
    responses_json = "attributes.registration_responses",
    registered_meta_json = "attributes.registered_meta",
    contact = "relationships.registered_by, embeds.contributors",
    contributors = "embeds.contributors.data.embeds.users.data.attributes.full_name",
    contributor_ids = "embeds.contributors.data.embeds.users.data.id",
    doi = "embeds.identifiers.data.attributes.value", license = "relationships.license.data.id",
    license_year = "attributes.node_license.year",
    copyright_holders = "attributes.node_license.copyright_holders",
    custom_citation = "attributes.custom_citation", storage_region = "relationships.region.data.id",
    original_response_id = "relationships.original_response.data.id",
    latest_response_id = "relationships.latest_response.data.id")
  notes <- c(
    sample_size = "only when the whole answer is a number",
    sample_size_text = "the full answer about the sample size",
    responses_json = paste("every answer as given, under the template's own question keys; their wording is in",
                           "osf_questions.parquet, by template_id and key (for a key such as 131-76, the part after the dash)"),
    registered_meta_json = "the answers of which the OSF's older form has text that responses_json does not have",
    contact = "who registered it: name and OSF profile",
    contributors = "the names the OSF lists as authors, in order",
    contributor_ids = "their OSF profiles, in the same order; empty for people without one",
    doi = "empty where the OSF gives none (10.17605/OSF.IO/<id> does not exist then)",
    listed_by_osf = "FALSE: only in a download of May 2024, no longer listed by the OSF")
  columns <- setdiff(columns, c("registry", "source", "snapshot_date"))
  path <- unname(items[columns])
  path[is.na(path) & columns != "listed_by_osf"] <- "attributes.registration_responses"
  note <- unname(notes[columns])
  note[is.na(note) & path %in% "attributes.registration_responses"] <- "the answers to the questions metacheck reads into this field"
  data.frame(registry = "osf", format = "OSF API v2", path = path, label = NA, field = columns,
             type = NA, notes = note)
}

# AsPredicted's questions and the fields of metacheck's preregistration schema
# (prereg_schema) they are read into: the same as metacheck's ap_schema(), so
# AsPredicted's records have the columns the OSF's records have for the same
# questions. Version 1.05 of the form asks about secondary analyses where
# version 2.00 asks about outliers.
ap_fields <- c(
  AP_created = "date_created",
  AP_data = "existing_data_explanation",
  AP_hypotheses = "research_questions",
  AP_key_dv = "design_dependent_variables",
  AP_conditions = "study_design_overview",
  AP_analyses = "statistical_tests",
  AP_outliers = "outliers_and_exclusions",
  AP_secondary = "exploratory_analyses",
  AP_sample_size = "sample_size_text",
  AP_anything_else = "additional_comments",
  AP_version = "template_version")
ap_questions <- c(
  AP_created = "Created", AP_data = "Data collection. Have any data been collected for this study already?",
  AP_hypotheses = "Hypothesis. What's the main question being asked or hypothesis being tested in this study?",
  AP_key_dv = "Dependent variable. Describe the key dependent variable(s) specifying how they will be measured.",
  AP_conditions = "Conditions. How many and which conditions will participants be assigned to?",
  AP_analyses = "Analyses. Specify exactly which analyses you will conduct to examine the main question/hypothesis.",
  AP_outliers = "Outliers and Exclusions. Describe exactly how outliers will be defined and handled, and your precise rule(s) for excluding observations.",
  AP_secondary = "Secondary analyses (form version 1.05)",
  AP_sample_size = "Sample Size. How many observations will be collected or what will determine sample size?",
  AP_anything_else = "Other. Anything else you would like to pre-register?",
  AP_version = "The form's version, in the foot of each page")

# The sample size as a number when the whole answer is one count, as
# osf_snapshot.R does for the OSF: digits only, or digits in groups of three
# with a comma, full stop or space between them, with or without a full stop
# at the end; up to 7 digits
whole_count <- function(text) {
  t <- trimws(sub("\\.$", "", trimws(as.character(text))))
  grouped <- !is.na(t) & grepl("^[1-9][0-9]{0,2}([,. ][0-9]{3})+$", t)
  t[grouped] <- gsub("[,. ]", "", t[grouped])
  out <- rep(NA_integer_, length(t))
  whole <- !is.na(t) & grepl("^[0-9]{1,7}$", t)
  out[whole] <- as.integer(t[whole])
  out
}

# The public preregistrations on AsPredicted: aspredicted/aspredicted.parquet,
# written by aspredicted_snapshot.R build, with its private table
# (private/aspredicted_private.parquet: the authors, and the text of columns
# before e-mail addresses were masked) put back, so that private.R splits the
# records as it splits those of the other registries
read_aspredicted <- function() {
  path <- file.path(snapshot_dir, "aspredicted", "aspredicted.parquet")
  if (!file.exists(path)) return(NULL)
  private_path <- file.path(snapshot_dir, "aspredicted", "private", "aspredicted_private.parquet")
  priv <- if (file.exists(private_path)) as.data.frame(arrow::read_parquet(private_path))
  parquet_source(path, "aspredicted", "aspredicted", function(x) {
    if (!is.null(priv)) {
      p <- priv[match(x$id, priv$id), , drop = FALSE]
      for (col in setdiff(names(priv), "id")) {
        if (col %in% names(x)) x[[col]] <- ifelse(is.na(p[[col]]), x[[col]], p[[col]]) else x[[col]] <- p[[col]]
      }
    }
    # (`AP_title` in a table of before the column was called `title`)
    if ("AP_title" %in% names(x)) {
      x$title <- dplyr::coalesce(x$title, x$AP_title)
      x$AP_title <- NULL
    }
    data_answer <- x$AP_data
    names(x)[names(x) %in% names(ap_fields)] <- ap_fields[names(x)[names(x) %in% names(ap_fields)]]
    x$template_name <- "AsPredicted"
    # the day it was made, as the OSF gives its dates (the time, in Pacific
    # time, is in created_raw)
    x$date_created <- mc$.ap_iso_date(x$date_created)
    x$date_registered <- x$AP_registered
    x$AP_registered <- NULL
    x$sample_size <- whole_count(x$sample_size_text)
    # registered before the data were collected: the form asks whether any
    # were; "It's complicated" (some data, explained) is neither
    x$registered_prospectively <- ifelse(grepl("^\\s*No\\b", data_answer), TRUE, NA)
    x
  })
}

# The fields of AsPredicted's columns: the form's question, or the item of
# the PDF
ap_fields_table <- function(columns) {
  columns <- setdiff(columns, c("registry", "source", "snapshot_date"))
  q <- stats::setNames(names(ap_fields), ap_fields)
  label <- unname(ap_questions[q[columns]])
  notes <- c(
    id = "the code in the PDF's address", url = "the PDF's address", title = "the title at the top of the PDF",
    date_created = "the day in Created (the time is in created_raw)",
    sample_size = "only when the whole answer is a number",
    sample_size_text = "the full answer about the sample size",
    registered_prospectively = "TRUE when the answer about data collection begins with No; NA for It's complicated",
    date_registered = "the day the preregistration was made",
    template_name = "always AsPredicted")
  data.frame(registry = "aspredicted", format = "AsPredicted PDF (2015-)",
             path = ifelse(is.na(label), NA, "PDF"), label = label, field = columns,
             type = NA, notes = unname(notes[columns]))
}

# --- writing ----------------------------------------------------------------

manifest_path <- file.path(topic_dir, "manifest.json")
old <- if (file.exists(manifest_path)) jsonlite::read_json(manifest_path, simplifyVector = FALSE) else list()
private_manifest_path <- file.path(private_topic_dir, "manifest.json")
old_private <- if (file.exists(private_manifest_path)) jsonlite::read_json(private_manifest_path, simplifyVector = FALSE) else list()
# the wording of the OSF's questions, to find the answers about people
questions_path <- file.path(snapshot_dir, "osf", "questions.rds")
questions <- if (file.exists(questions_path)) as.data.frame(readRDS(questions_path))

# The start of a number that names its file: the shortest start that keeps
# 95% of the files at `target` records or fewer (a few dense ranges, such as
# ClinicalTrials.gov's first numbers, may hold more). A registry keeps the
# length it had while its files stay between a quarter and twice the target
# (keep = FALSE: chosen anew, as for a day of changes).
prefix_length <- function(id, registry, keep = TRUE) {
  size <- \(len) stats::quantile(as.vector(table(substr(id, 1, len))), 0.95, names = FALSE)
  before <- if (keep) old$registries[[registry]]$prefix_length
  if (!is.null(before) && size(before) <= 2 * target && size(before) >= target / 4) return(before)
  letters <- nchar(sub("[0-9].*$", "", id))
  len <- max(1, min(letters))
  while (len < max(nchar(id)) && size(len) > target) len <- len + 1
  len
}

file_name <- function(prefix) paste0(gsub("[^A-Za-z0-9-]", "_", prefix), ".parquet")

# Writes the rows as a Parquet file when they differ from what was written
# before; gives the file's entry for the manifest. The snapshot date is left
# out of the comparison: it is new at every update, so with it every file
# would be written again. The rows of a file that is not written again keep
# the date of the update that last changed one of them; the date of the last
# update is in the manifest
write_part <- function(rows, path, rel, before) {
  if ("id" %in% names(rows) && !"key" %in% names(rows)) rows <- rows[order(rows$id), , drop = FALSE]
  rownames(rows) <- NULL
  hash <- digest::digest(rows[, setdiff(names(rows), "snapshot_date"), drop = FALSE], algo = "xxhash64")
  if (!is.null(before) && identical(before$data_hash, hash) && file.exists(path)) return(before)
  # The checksum of the same rows can differ between runs (text that R read
  # from a Parquet file is stored otherwise than text it read from elsewhere),
  # so before a file is written again its rows are compared with the new ones
  same <- FALSE
  if (file.exists(path)) {
    there <- tryCatch(as.data.frame(arrow::read_parquet(path, mmap = FALSE)), error = \(e) NULL)
    keep <- setdiff(names(rows), "snapshot_date")
    same <- !is.null(there) && identical(dim(there), dim(rows)) && identical(names(there), names(rows)) &&
      isTRUE(all.equal(there[, keep, drop = FALSE], as.data.frame(rows)[, keep, drop = FALSE], check.attributes = FALSE))
  }
  if (!same) {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    arrow::write_parquet(rows, path, compression = "zstd", compression_level = 9)
  }
  list(path = rel, records = nrow(rows), bytes = file.size(path),
       sha256 = digest::digest(file = path, algo = "sha256"), data_hash = hash)
}

private_entries <- old_private$registries %||% list()

# The most records read into memory at a time (a group of whole files)
group_rows <- as.integer(Sys.getenv("SNAPSHOTS_GROUP_ROWS", "40000"))

# Registries published as large files plus changes. Their files (as above)
# are written again only after a new full download of the source, when rows
# they hold are no longer the rows the source gives (such as after metacheck
# reads records otherwise), when they were written more than `rewrite_every`
# days ago, or with SNAPSHOTS_REBASE=1. In
# between, each update adds a folder changes/<day>/ with the records whose
# snapshot_date is that day (first downloaded as they are now on that day),
# in files of at most about 2,000 records, and changes/index.parquet gives,
# for every record whose snapshot_date is after the large files were written,
# the file that holds it. The records of ClinicalTrials.gov that change in a
# week are spread over most of its 800 files, so an update would otherwise
# write nearly all of them again (0.8 GB), and GitHub keeps every version.
# The OSF's new registrations (about 2,400 a week) have random ids, so they
# fall in about 90% of its 1,023 files (2.5 GB). The OSF is never downloaded
# in full again, so its files are written again once a year (any change to
# old records that their snapshot_date does not show is then published).
with_changes <- c("ctgov", "osf")
rewrite_every <- 365

# The rows of the numbers `want` of a registry as they are written: the
# public part with the common columns first, and the private part (private.R)
prepared_rows <- function(src, registry, want) {
  x <- src$rows(registry, want)
  x <- x[x$registry %in% registry & !is.na(x$id) & x$id %in% want & !duplicated(x$id), , drop = FALSE]
  out <- list(seen = names(x)[!vapply(x, \(v) all(is.na(v)), logical(1))], in_order = names(x),
              src_keys = unique(x$source), date = suppressWarnings(max(x$snapshot_date, na.rm = TRUE)))
  parts <- split_private(x, questions)
  rm(x)
  pub <- parts$public
  for (col in setdiff(common, names(pub))) pub[[col]] <- NA
  pub <- pub[, c(common, setdiff(names(pub), common)), drop = FALSE]
  c(out, list(public = pub, private = parts$private, masked = parts$masked))
}

# Writes the records of the numbers `ids` of a registry into files named by
# the first `len` characters of their numbers, in `folder` (such as
# registries/ctgov) and in the same folder under registries_private/ for the
# private part, a group of files at a time. `before` and `p_before`: the
# entries of the files written before, by path. Gives the files' entries and
# what was seen in the records.
write_groups <- function(src, registry, ids, len, folder, before = list(), p_before = list()) {
  prefix <- substr(ids, 1, len)
  # groups of whole files, in the order of their names
  counts <- table(prefix)
  counts <- counts[sort(names(counts), method = "radix")]
  group <- integer(length(counts))
  g <- 1
  size <- 0
  for (k in seq_along(counts)) {
    if (size > 0 && size + counts[[k]] > group_rows) { g <- g + 1; size <- 0 }
    group[k] <- g
    size <- size + counts[[k]]
  }
  names(group) <- names(counts)
  p_folder <- sub("^registries", "registries_private", folder)
  acc <- list(files = list(), p_files = list(), records = 0, private_records = 0, seen = character(0),
              in_order = character(0), src_keys = character(0), dates = character(0), masked = character(0),
              groups = max(c(0, group)))
  for (g in unique(group)) {
    r <- prepared_rows(src, registry, ids[group[prefix] == g])
    acc$seen <- union(acc$seen, r$seen)
    acc$in_order <- union(acc$in_order, r$in_order)
    acc$src_keys <- union(acc$src_keys, r$src_keys)
    acc$dates <- c(acc$dates, r$date)
    x <- r$public
    x_prefix <- substr(x$id, 1, len)
    acc$files <- c(acc$files, lapply(split(seq_len(nrow(x)), x_prefix), \(i) {
      rel <- file.path(folder, file_name(x_prefix[i[1]]))
      write_part(x[i, , drop = FALSE], file.path(out_dir, rel), rel, before[[rel]])
    }))
    acc$records <- acc$records + nrow(x)
    # the private part, in files of the same names; a file has the id, the
    # columns about people, and the original text of the columns changed in
    # its records
    p <- r$private
    p_prefix <- substr(p$id, 1, len)
    always <- setdiff(names(p), r$masked)
    acc$p_files <- c(acc$p_files, lapply(split(seq_len(nrow(p)), p_prefix), \(i) {
      rows <- p[i, , drop = FALSE]
      rows <- rows[, names(rows) %in% always | vapply(rows, \(v) !all(is.na(v)), logical(1)), drop = FALSE]
      rel <- file.path(p_folder, file_name(p_prefix[i[1]]))
      write_part(rows, file.path(private_dir, rel), rel, p_before[[rel]])
    }))
    acc$private_records <- acc$private_records + nrow(p)
    acc$masked <- union(acc$masked, r$masked)
    rm(x, p, r)
    invisible(gc(verbose = FALSE))
  }
  acc$files <- unname(acc$files)
  acc$p_files <- unname(acc$p_files)
  acc
}

# For a registry with changes: NULL when the files sampled (three of the
# large files, and the files of the newest day of changes) still hold the
# rows the source gives now for their records, else what differs
stale_files <- function(src, registry, e, date_of) {
  through <- e$base_through
  base <- e$files[unique(round(seq(1, length(e$files), length.out = 3)))]
  days <- e$changes$days %||% list()
  newest <- if (length(days)) days[[length(days)]] else NULL
  for (f in c(base, newest$files)) {
    path <- file.path(out_dir, f$path)
    if (!file.exists(path)) return(paste(f$path, "is not there"))
    stored <- as.data.frame(arrow::read_parquet(path, mmap = FALSE))
    d <- unname(date_of[stored$id])
    of_newest <- !is.null(newest) && f$path %in% vapply(newest$files, \(x) x$path, character(1))
    # the records the file still gives (the others changed after it was written)
    keep <- stored$id[!is.na(d) & (if (of_newest) d == newest$date else d <= through)]
    if (!length(keep)) next
    now <- prepared_rows(src, registry, keep)$public
    then <- stored[match(now$id, stored$id), , drop = FALSE]
    cols <- setdiff(names(now), "snapshot_date")
    if (!setequal(names(then), names(now)) ||
        !isTRUE(all.equal(as.list(then[, cols, drop = FALSE]), as.list(now[, cols, drop = FALSE]), check.attributes = FALSE)))
      return(paste("the rows in", f$path, "differ from the rows the source gives now"))
  }
  NULL
}

# For a registry with changes, between full downloads: the days of changes
# not yet written, the index, and the manifest entries
publish_changes <- function(src, registry, ids, date_of, e) {
  through <- e$base_through
  pe <- private_entries[[registry]]
  by_date <- \(l) stats::setNames(l, vapply(l, \(d) d$date, character(1)))
  days <- by_date(e$changes$days %||% list())
  p_days <- by_date(pe$changes$days %||% list())
  changed <- !is.na(date_of) & date_of > through
  for (d in sort(setdiff(unique(date_of[changed]), names(days)))) {
    want <- ids[changed & date_of == d]
    len <- prefix_length(want, registry, keep = FALSE)
    w <- write_groups(src, registry, want, len, file.path("registries", registry, "changes", d))
    days[[d]] <- list(date = d, prefix_length = len, records = w$records, files = w$files)
    p_days[[d]] <- list(date = d, prefix_length = len, records = w$private_records, files = w$p_files)
    log_line(registry, "-", w$records, "records first downloaded as they are on", d, "in", length(w$files), "files")
  }
  cur <- ids[changed]
  d_cur <- unname(date_of[changed])
  lens <- vapply(days, \(x) as.integer(x$prefix_length), integer(1))
  index <- data.frame(id = cur, path = file.path("registries", registry, "changes", d_cur,
                                                 file_name(substr(cur, 1, lens[d_cur]))))
  # days whose records all changed again later are no longer needed
  for (d in setdiff(names(days), d_cur)) {
    unlink(file.path(out_dir, "registries", registry, "changes", d), recursive = TRUE)
    unlink(file.path(private_dir, "registries_private", registry, "changes", d), recursive = TRUE)
  }
  days <- days[names(days) %in% d_cur]
  days <- days[order(names(days))]
  p_days <- p_days[names(days)]
  rel <- file.path("registries", registry, "changes", "index.parquet")
  e$changes <- list(records = nrow(index), index = write_part(index, file.path(out_dir, rel), rel, e$changes$index),
                    days = unname(days))
  e$records <- length(ids)
  e$snapshot_date <- max(date_of, na.rm = TRUE)
  pe$changes <- list(records = sum(vapply(p_days, \(d) d$records, numeric(1))), days = unname(p_days))
  private_entries[[registry]] <<- pe
  log_line(registry, "-", length(ids), "records:", e$base_records, "in", length(e$files), "files written",
           "with the download of", through, "and", nrow(index), "first downloaded as they are later, on",
           length(days), "days")
  list(entry = e, columns = character(0))
}

# Publishes one registry of a source, a group of files at a time; gives the
# registry's manifest entry and the columns that have a value in some record
publish_registry <- function(src, registry) {
  ix <- src$index[src$index$registry %in% registry & !is.na(src$index$id), , drop = FALSE]
  ids <- unique(ix$id)
  if (registry %in% with_changes) {
    # each record's newest snapshot date
    o <- order(ix$id, as.character(ix$snapshot_date), method = "radix")
    last <- o[!duplicated(ix$id[o], fromLast = TRUE)]
    date_of <- stats::setNames(as.character(ix$snapshot_date[last]), ix$id[last])[ids]
    e <- old$registries[[registry]]
    why <- if (is.null(e$base_through)) "no files were written for changes before"
           else if (nzchar(Sys.getenv("SNAPSHOTS_REBASE"))) "SNAPSHOTS_REBASE is set"
           else if (min(date_of, na.rm = TRUE) > e$base_through) "a new full download"
           else if (as.numeric(Sys.Date() - as.Date(e$base_written %||% e$base_through)) > rewrite_every)
             paste("written more than", rewrite_every, "days ago")
           else stale_files(src, registry, e, date_of)
    if (is.null(why)) return(publish_changes(src, registry, ids, date_of, e))
    log_line(registry, "- every file is written:", why)
  }
  len <- prefix_length(ids, registry)
  before <- old$registries[[registry]]$files %||% list()
  names(before) <- vapply(before, \(f) f$path, character(1))
  p_before <- private_entries[[registry]]$files %||% list()
  names(p_before) <- vapply(p_before, \(f) f$path, character(1))
  w <- write_groups(src, registry, ids, len, file.path("registries", registry), before, p_before)
  # files of numbers that are gone
  unlink(file.path(out_dir, setdiff(names(before), vapply(w$files, \(f) f$path, character(1)))))
  unlink(file.path(private_dir, setdiff(names(p_before), vapply(w$p_files, \(f) f$path, character(1)))))
  p_entry <- list(registry = registry, records = w$private_records, prefix_length = len, files = w$p_files)
  log_line(registry, "-", w$private_records, "records with personal data kept apart; e-mail addresses masked in",
           if (length(w$masked)) paste(w$masked, collapse = ", ") else "no column")
  log_line(registry, "-", w$records, "records in", length(w$files), "files, prefix length", len,
           sprintf("(%.1f MB, %d groups)", sum(vapply(w$files, \(f) f$bytes, numeric(1))) / 1e6, w$groups))
  name <- registries$name[match(registry, registries$registry)]
  if (is.na(name)) name <- unname(more_names[registry])
  entry <- list(registry = registry, name = name,
                sources = unname(lapply(w$src_keys, \(s) c(key = s, sources[[s]]))),
                snapshot_date = max(w$dates, na.rm = TRUE),
                records = w$records, prefix_length = len, files = w$files)
  if (registry %in% with_changes) {
    # the large files hold every record now: no changes
    unlink(file.path(out_dir, "registries", registry, "changes"), recursive = TRUE)
    unlink(file.path(private_dir, "registries_private", registry, "changes"), recursive = TRUE)
    entry$base_through <- max(date_of, na.rm = TRUE)
    entry$base_written <- format(Sys.Date())
    entry$base_records <- w$records
    entry$changes <- list(records = 0, days = list())
    p_entry$changes <- list(records = 0, days = list())
  }
  private_entries[[registry]] <<- p_entry
  list(entry = entry, columns = w$in_order[w$in_order %in% w$seen])
}

readers <- list(ctgov = read_ctgov, prospero = read_prospero, ictrp = read_ictrp, osf = read_osf,
                aspredicted = read_aspredicted)
# SNAPSHOTS_SOURCES limits the publish to some sources (comma separated), such
# as "ctgov" while the others are still being downloaded
only <- trimws(strsplit(Sys.getenv("SNAPSHOTS_SOURCES", ""), ",")[[1]])
if (length(only)) readers <- readers[names(readers) %in% only]

# One source at a time, so each registry's files have the common columns and
# the columns of its own source only. Registries that are not published now
# keep their entry.
entries <- old$registries %||% list()
published <- character(0)
columns <- list()
cw <- NULL
for (s in names(readers)) {
  src <- readers[[s]]()
  if (is.null(src)) next
  here <- sort(unique(src$index$registry))
  if (any(here %in% published)) stop("registry in two sources: ", paste(intersect(here, published), collapse = ", "))
  for (r in here) {
    done <- publish_registry(src, r)
    entries[[r]] <- done$entry
    # (a registry with changes gives no columns between rewrites: those of the
    # last rewrite are kept, see fields.tsv below)
    if (length(done$columns)) columns[[s]] <- union(columns[[s]], done$columns)
  }
  published <- c(published, here)
  # each number a record has in another registry (its secondary ids)
  ix <- src$index
  text <- \(v) if (is.null(v)) rep("", nrow(ix)) else ifelse(is.na(v), "", v)
  found <- numbers_in(paste(text(ix[["secondary_ids"]]), text(ix[["ids"]])))
  cw <- rbind(cw, data.frame(key = found$id, key_registry = found$registry,
                             registry = ix$registry[found$i], id = ix$id[found$i]))
  rm(src, ix)
  invisible(gc(verbose = FALSE))
}
if (!length(published)) stop("no tables to publish in ", snapshot_dir)
log_line("published:", paste(published, collapse = ", "))
entries <- entries[sort(names(entries))]

# The crosswalk: the numbers in other registries, in a file per registry of
# that number: crosswalk/<registry>.parquet. Numbers given by registries that
# are not published now are kept.
before <- old$crosswalk %||% list()
names(before) <- vapply(before, \(f) f$path, character(1))
for (rel in names(before)) {
  if (!file.exists(file.path(out_dir, rel))) stop(rel, " is in the manifest but not in ", out_dir)
  rows <- as.data.frame(arrow::read_parquet(file.path(out_dir, rel), mmap = FALSE))
  cw <- rbind(cw, rows[!rows$registry %in% published, names(cw), drop = FALSE])
}
cw <- cw[!(cw$key == cw$id & cw$key_registry == cw$registry), , drop = FALSE]
cw <- cw[!duplicated(cw), , drop = FALSE]
crosswalk <- unname(lapply(split(cw, cw$key_registry), \(rows) {
  rel <- file.path("registries", "crosswalk", paste0(rows$key_registry[1], ".parquet"))
  rows <- rows[order(rows$key), , drop = FALSE]
  write_part(rows, file.path(out_dir, rel), rel, before[[rel]])
}))
log_line(nrow(cw), "numbers in other registries in", length(crosswalk), "crosswalk files")

# The wording of the questions of each OSF template version
tables <- old$tables %||% list()
if ("osf" %in% published && !is.null(questions)) {
  q <- questions
  rel <- "registries/osf_questions.parquet"
  tables$osf_questions <- write_part(q[order(q$template_id, q$position), , drop = FALSE],
                                     file.path(out_dir, rel), rel, tables$osf_questions)
  log_line(nrow(q), "questions of", length(unique(q$template_id)), "OSF template versions")
}

# The OSF's templates as the OSF gives them (the schema of each version, as
# JSON text), so that the answers in responses_json can be read without asking
# the OSF: metacheck's osf_schema_labels() takes the questions' labels from it
templates_dir <- file.path(snapshot_dir, "osf", "templates")
if ("osf" %in% published && dir.exists(templates_dir)) {
  t <- do.call(rbind, lapply(sort(list.files(templates_dir, "\\.json$", full.names = TRUE)), \(f) {
    d <- jsonlite::read_json(f)$data
    data.frame(template_id = d$id, template_name = d$attributes$name %||% NA_character_,
               template_version = as.character(d$attributes$schema_version %||% NA),
               schema_json = as.character(jsonlite::toJSON(d$attributes$schema, auto_unbox = TRUE, null = "null", digits = NA)))
  }))
  rel <- "registries/osf_templates.parquet"
  tables$osf_templates <- write_part(t, file.path(out_dir, rel), rel, tables$osf_templates)
  log_line(nrow(t), "OSF template versions")
}

# The fields: which item of each source fills which column
fields <- mc$.prereg_registry_fields()
fields <- fields[fields$registry %in% c(names(sources), names(entries)), , drop = FALSE]
# the OSF's columns: of the table published now, or as they were
fields_path <- file.path(topic_dir, "fields.tsv")
if ("osf" %in% names(columns)) {
  fields <- rbind(fields, osf_fields(columns$osf)[, names(fields)])
} else if ("osf" %in% names(entries) && file.exists(fields_path)) {
  was <- utils::read.delim(fields_path, quote = "", na.strings = "", colClasses = "character")
  fields <- rbind(fields, was[was$registry %in% "osf", names(fields), drop = FALSE])
}
# AsPredicted's columns, the same way
if ("aspredicted" %in% names(columns)) {
  fields <- rbind(fields, ap_fields_table(columns$aspredicted)[, names(fields)])
} else if ("aspredicted" %in% names(entries) && file.exists(fields_path)) {
  was <- utils::read.delim(fields_path, quote = "", na.strings = "", colClasses = "character")
  fields <- rbind(fields, was[was$registry %in% "aspredicted", names(fields), drop = FALSE])
}
fields <- fields[!is_private(fields$field), , drop = FALSE]
utils::write.table(fields, fields_path, sep = "\t", quote = FALSE, row.names = FALSE, na = "")

manifest <- list(
  topic = "registries",
  layout_version = layout_version,
  generated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  lookup = paste("A record of registry R with number N (in the form of metacheck's registration_ids())",
                 "is in registries/R/<the first prefix_length characters of N, with characters other than",
                 "letters, digits and '-' as '_'>.parquet, in the row whose id is N. A number N of registry K",
                 "given as another registry's secondary id is in registries/crosswalk/K.parquet (key = N).",
                 "A registry whose entry has `changes` (such as ctgov) is updated between full downloads by",
                 "adding files: look N up first in the file of changes$index (registries/R/changes/index.parquet,",
                 "columns id and path); when N is there, its current record is in the file at path."),
  common_columns = common,
  registries = entries,
  crosswalk = crosswalk,
  tables = tables
)
jsonlite::write_json(manifest, manifest_path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
jsonlite::write_json(list(topic = "registries_private", generated = manifest$generated,
                          note = "Personal contact information of the public registries/ files; not to be published",
                          registries = private_entries[sort(names(private_entries))]),
                     private_manifest_path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
log_line("manifest:", sum(vapply(entries, \(e) e$records, numeric(1))), "records of", length(entries),
         "registries written to", topic_dir)
