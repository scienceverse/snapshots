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
# prospero_snapshot.R and ictrp_snapshot.R (build step) from
# METACHECK_SNAPSHOT_DIR (default ~/metacheck_snapshots), only those named in
# SNAPSHOTS_SOURCES if set (such as "ctgov"), and writes to
# SNAPSHOTS_OUT_DIR (default <snapshot dir>/bucket), whose contents mirror the
# object store: <out>/registries/... is s3://<bucket>/registries/...
# Uses metacheck's registry table to put numbers in their usual form: set
# METACHECK_PATH to a metacheck source folder, or install metacheck.

snapshot_dir <- path.expand(trimws(Sys.getenv("METACHECK_SNAPSHOT_DIR", "~/metacheck_snapshots")))
out_dir <- path.expand(trimws(Sys.getenv("SNAPSHOTS_OUT_DIR", file.path(snapshot_dir, "bucket"))))
topic_dir <- file.path(out_dir, "registries")
dir.create(topic_dir, recursive = TRUE, showWarnings = FALSE)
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
    terms = "Collected with CRD's consent; redistribution to be confirmed with CRD"),
  ictrp = list(
    name = "WHO International Clinical Trials Registry Platform (ICTRP), XML export",
    url = "https://trialsearch.who.int/",
    terms = paste("WHO ICTRP terms: credit WHO ICTRP as the source, keep the data current, show the date",
                  "the data were processed by WHO ICTRP, no marketing, promotional or commercial use;",
                  "https://www.who.int/tools/clinical-trials-registry-platform/network/who-data-set/downloading-records-from-the-ictrp-database"))
)

# The columns every registry's files have (NA where a source lacks the item),
# first and in this order; a source's other columns follow
common <- c("id", "registry", "source", "url", "title", "date_registered", "date_start",
            "registered_prospectively", "days_registered_after_start", "sample_size",
            "primary_outcomes", "secondary_outcomes", "conditions", "interventions",
            "study_type", "status", "sponsor", "contact", "countries", "secondary_ids",
            "date_last_update", "snapshot_date")

# Registration numbers in the form metacheck's registration_ids() gives
# (rows of the registry table for numbers; the context words some forms need
# in an article are not needed here)
registries <- mc$.prereg_registries()
registries <- registries[registries$kind %in% "number", , drop = FALSE]
registries$context <- NA
numbers_in <- function(text) {
  text <- ifelse(is.na(text), "", as.character(text))
  mc$.prereg_numbers_in(text, registries)
}

first_number <- function(x) {
  x <- gsub("(?<=[0-9])[,.](?=[0-9]{3}\\b)", "", as.character(x), perl = TRUE)
  m <- regexpr("[0-9]+", x)
  out <- rep(NA_integer_, length(x))
  out[!is.na(m) & m > 0] <- suppressWarnings(as.integer(regmatches(x, m)))
  out
}

# --- the sources as tables of records ---------------------------------------

read_ctgov <- function() {
  path <- file.path(snapshot_dir, "ctgov", "ctgov.rds")
  if (!file.exists(path)) return(NULL)
  x <- readRDS(path)
  x$registry <- "ctgov"
  x$source <- "ctgov"
  x
}

read_prospero <- function() {
  path <- file.path(snapshot_dir, "prospero", "prospero.rds")
  if (!file.exists(path)) return(NULL)
  x <- readRDS(path)
  x$registry <- "prospero"
  x$source <- "prospero"
  if (is.null(x$url)) x$url <- paste0("https://www.crd.york.ac.uk/PROSPERO/view/", x$id)
  x
}

# ICTRP's items under metacheck's field names (prereg_registry_fields.tsv),
# each trial under the registry of its own number. Trials of registries with a
# snapshot of their own (ClinicalTrials.gov) are left out.
read_ictrp <- function(skip = "ctgov") {
  path <- file.path(snapshot_dir, "ictrp", "ictrp.rds")
  if (!file.exists(path)) return(NULL)
  x <- readRDS(path)
  fields <- mc$.prereg_registry_fields("ictrp")
  fields <- fields[!is.na(fields$path) & fields$path %in% names(x), , drop = FALSE]
  out <- as.data.frame(lapply(stats::setNames(fields$path, fields$field), \(p) x[[p]]))
  out$ictrp_id <- out$id
  # the registry and number of each trial's own id
  own <- numbers_in(x$TrialID)
  own <- own[!duplicated(own$i), , drop = FALSE]
  out$registry <- NA_character_
  out$registry[own$i] <- own$registry
  out$id[own$i] <- own$id
  out <- out[!is.na(out$registry) & !out$registry %in% skip, , drop = FALSE]
  x <- x[match(out$ictrp_id, x$TrialID), , drop = FALSE]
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
  # one record per number: the newest export (EUCTR gives one per country)
  out <- out[order(out$date_processed, decreasing = TRUE), , drop = FALSE]
  out <- out[!duplicated(paste(out$registry, out$id)), , drop = FALSE]
  out$ids <- x$ids[match(out$ictrp_id, x$TrialID)]
  out
}

# --- writing ----------------------------------------------------------------

manifest_path <- file.path(topic_dir, "manifest.json")
old <- if (file.exists(manifest_path)) jsonlite::read_json(manifest_path, simplifyVector = FALSE) else list()

# The start of a number that names its file: the shortest start that keeps
# 95% of the files at `target` records or fewer (a few dense ranges, such as
# ClinicalTrials.gov's first numbers, may hold more). A registry keeps the
# length it had while its files stay between a quarter and twice the target.
prefix_length <- function(id, registry) {
  size <- \(len) stats::quantile(as.vector(table(substr(id, 1, len))), 0.95, names = FALSE)
  before <- old$registries[[registry]]$prefix_length
  if (!is.null(before) && size(before) <= 2 * target && size(before) >= target / 4) return(before)
  letters <- nchar(sub("[0-9].*$", "", id))
  len <- max(1, min(letters))
  while (len < max(nchar(id)) && size(len) > target) len <- len + 1
  len
}

file_name <- function(prefix) paste0(gsub("[^A-Za-z0-9-]", "_", prefix), ".parquet")

# Writes the rows as a Parquet file when they differ from what was written
# before; gives the file's entry for the manifest
write_part <- function(rows, path, rel, before) {
  if ("id" %in% names(rows) && !"key" %in% names(rows)) rows <- rows[order(rows$id), , drop = FALSE]
  rownames(rows) <- NULL
  hash <- digest::digest(rows, algo = "xxhash64")
  if (!is.null(before) && identical(before$data_hash, hash) && file.exists(path)) return(before)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  arrow::write_parquet(rows, path, compression = "zstd", compression_level = 9)
  list(path = rel, records = nrow(rows), bytes = file.size(path),
       sha256 = digest::digest(file = path, algo = "sha256"), data_hash = hash)
}

publish_registry <- function(x, registry) {
  x <- x[!is.na(x$id) & !duplicated(x$id), , drop = FALSE]
  for (col in setdiff(common, names(x))) x[[col]] <- NA
  x <- x[, c(common, setdiff(names(x), common)), drop = FALSE]
  len <- prefix_length(x$id, registry)
  prefix <- substr(x$id, 1, len)
  before <- old$registries[[registry]]$files %||% list()
  names(before) <- vapply(before, \(f) f$path, character(1))
  files <- lapply(split(seq_len(nrow(x)), prefix), \(i) {
    rel <- file.path("registries", registry, file_name(prefix[i[1]]))
    write_part(x[i, , drop = FALSE], file.path(out_dir, rel), rel, before[[rel]])
  })
  files <- unname(files)
  # files of numbers that are gone
  now <- vapply(files, \(f) f$path, character(1))
  unlink(file.path(out_dir, setdiff(names(before), now)))
  src <- unique(x$source)
  log_line(registry, "-", nrow(x), "records in", length(files), "files, prefix length", len,
           sprintf("(%.1f MB)", sum(vapply(files, \(f) f$bytes, numeric(1))) / 1e6))
  list(registry = registry, name = registries$name[match(registry, registries$registry)],
       sources = unname(lapply(src, \(s) c(key = s, sources[[s]]))),
       snapshot_date = max(x$snapshot_date, na.rm = TRUE),
       records = nrow(x), prefix_length = len, files = files)
}

tables <- list(ctgov = read_ctgov(), prospero = read_prospero(), ictrp = read_ictrp())
tables <- tables[!vapply(tables, is.null, logical(1))]
# SNAPSHOTS_SOURCES limits the publish to some sources (comma separated), such
# as "ctgov" while the others are still being downloaded
only <- trimws(strsplit(Sys.getenv("SNAPSHOTS_SOURCES", ""), ",")[[1]])
if (length(only)) tables <- tables[names(tables) %in% only]
log_line("sources:", paste(names(tables), collapse = ", "))
all <- dplyr::bind_rows(lapply(tables, \(t) {
  t[] <- lapply(t, \(v) if (inherits(v, c("POSIXct", "Date"))) format(v) else v)
  t
}))
rm(tables)

entries <- list()
for (r in sort(unique(all$registry))) entries[[r]] <- publish_registry(all[all$registry == r, , drop = FALSE], r)

# The crosswalk: each number a record has in another registry (its secondary
# ids), in a file per registry of that number: crosswalk/<registry>.parquet
ids <- all$ids %||% rep(NA_character_, nrow(all))
other <- data.frame(text = paste(ifelse(is.na(all$secondary_ids), "", all$secondary_ids),
                                 ifelse(is.na(ids), "", ids)),
                    registry = all$registry, id = all$id)
found <- numbers_in(other$text)
cw <- data.frame(key = found$id, key_registry = found$registry,
                 registry = other$registry[found$i], id = other$id[found$i])
cw <- cw[!(cw$key == cw$id & cw$key_registry == cw$registry), , drop = FALSE]
cw <- cw[!duplicated(cw), , drop = FALSE]
before <- old$crosswalk %||% list()
names(before) <- vapply(before, \(f) f$path, character(1))
crosswalk <- unname(lapply(split(cw, cw$key_registry), \(rows) {
  rel <- file.path("registries", "crosswalk", paste0(rows$key_registry[1], ".parquet"))
  rows <- rows[order(rows$key), , drop = FALSE]
  write_part(rows, file.path(out_dir, rel), rel, before[[rel]])
}))
log_line(nrow(cw), "numbers in other registries in", length(crosswalk), "crosswalk files")

# The fields: which item of each source fills which column
fields <- mc$.prereg_registry_fields()
fields <- fields[fields$registry %in% c(names(sources), unique(all$registry)), , drop = FALSE]
utils::write.table(fields, file.path(topic_dir, "fields.tsv"), sep = "\t", quote = FALSE, row.names = FALSE, na = "")

manifest <- list(
  topic = "registries",
  layout_version = layout_version,
  generated = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  lookup = paste("A record of registry R with number N (in the form of metacheck's registration_ids())",
                 "is in registries/R/<the first prefix_length characters of N, with characters other than",
                 "letters, digits and '-' as '_'>.parquet, in the row whose id is N. A number N of registry K",
                 "given as another registry's secondary id is in registries/crosswalk/K.parquet (key = N)."),
  common_columns = common,
  registries = entries,
  crosswalk = crosswalk
)
jsonlite::write_json(manifest, manifest_path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
log_line("manifest:", sum(vapply(entries, \(e) e$records, numeric(1))), "records of", length(entries),
         "registries written to", topic_dir)
