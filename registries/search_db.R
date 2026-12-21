# The search database of the registry snapshots: one SQLite database of the
# common columns of every record of every registry, with a word index, which
# the Scienceverse Database website searches in the browser (its
# Registrations tab). The browser reads it with sql.js-httpvfs, which fetches
# only the parts of the file a search needs, so the database stays on the
# EOSC container and is never downloaded whole.
#
#   Rscript search_db.R [registries folder] [output folder]
#
# The registries folder is a copy of the public files, with manifest.json
# (default: SNAPSHOTS_OUT_DIR/registries). The output folder (default:
# SNAPSHOTS_SEARCH_DIR, else search/ in the working folder) gets
#   registrations.<h>.sqlite3.000.png, ...  the database, cut into chunks of 10 MB
#   registrations.json                      how the website opens it
# <h> is the start of the database's MD5, so every build has chunks with new
# names: a page opened before an update then finds its chunks gone and says
# so, instead of reading parts of two databases. The chunks end in .png, as
# those of the website's code search do (scienceverse-database,
# scripts/build_code_db.py): GitHub Pages compresses files it serves as
# application/octet-stream, and a part of a compressed file cannot be read;
# here it keeps the two the same. The addresses in registrations.json start
# with SNAPSHOTS_SEARCH_URL (default: the folder search/ of the EOSC container
# metacheck).
#
# Tables:
#   registries(reg, registry, name, records, snapshot_date, grp)
#         one row per registry; `reg` is its number in the other tables;
#         `grp` is 1 for the registries of preregistrations (the OSF and
#         AsPredicted, whose records answer the questions of metacheck's
#         preregistration schema) and 2 for the other registries
#   kinds(kind, label)
#         the kinds of study in f$kind: 1 interventional, 2 observational,
#         3 other (see study_kind())
#   f(rowid, reg, year, kind, prosp, n, grp)
#         one row per record: the registry, the year registered, the kind of
#         study, registered before the study began (1, 0 or empty), the
#         sample size, and the group of its registry (1 preregistrations, 2
#         other registrations)
#   r(rowid, id, registry, url, title, ...)
#         the common columns (registries/README.md) but the long texts, which
#         are in x, so that a list of results reads little
#   x(rowid, interventions, primary_outcomes, secondary_outcomes)
#         the long texts, read when a record is opened
#   s(rowid, template_name, z)
#         for the preregistrations only: the template's name, and in z the
#         answers in the fields of metacheck's preregistration schema that
#         `schema_groups` names, with template_version, as one JSON object of
#         the fields that have an answer, compressed with zlib (deflate), which
#         a browser unpacks with DecompressionStream("deflate"); read when a
#         record is opened. Compressed, these texts take a third of the room
#   t     a word index (FTS5) without the texts themselves (content = ''), of
#         the number, title, conditions, interventions, outcomes and sponsor,
#         of the preregistrations' answers in one column per group of
#         questions (questions, design, variables, sample, analyses,
#         exclusions, other: see `schema_groups`), so that a search can be
#         limited to one group, and in its column `tags` the values of f as
#         words, which a filter searches for with the words (the index
#         combines them while reading only their lists of records):
#         reg<reg>, y<year>, k<kind>, p<prosp>, g<grp>, such as
#         "reg4 y2021 k1 p1 g2"
#
# The rowid of a record is its place in the order of registration (records
# without a date first), so the newest records are those with the highest
# rowid, and a search lists them first without sorting its results.
#
# The records of a registry with changes (ClinicalTrials.gov and the OSF,
# publish.R) are those of its large files, except the records that
# changes/index.parquet places in a day of changes, which are taken from that
# day's file.
suppressPackageStartupMessages({
  library(arrow)
  library(DBI)
  library(RSQLite)
})
`%||%` <- function(a, b) if (is.null(a)) b else a
args <- commandArgs(TRUE)
reg_dir <- if (length(args) >= 1) args[1] else file.path(Sys.getenv("SNAPSHOTS_OUT_DIR", "."), "registries")
out_dir <- if (length(args) >= 2) args[2] else Sys.getenv("SNAPSHOTS_SEARCH_DIR", "search")
base_url <- Sys.getenv("SNAPSHOTS_SEARCH_URL", "https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/search/")
CHUNK <- 10 * 1024 * 1024
PAGE <- 4096
fail <- function(...) { cat("SEARCH DATABASE FAILED:", ..., "\n"); quit(save = "no", status = 1) }
say <- function(...) cat(format(Sys.time(), "%H:%M:%S"), ..., "\n")

m <- jsonlite::read_json(file.path(reg_dir, "manifest.json"))
cols <- unlist(m$common_columns)
# the columns of r, and the long texts, in x
long <- c("interventions", "primary_outcomes", "secondary_outcomes")
r_cols <- setdiff(cols, long)
if (!all(c("id", "registry", "title", "date_registered", "study_type", "sample_size",
           "registered_prospectively", long) %in% cols))
  fail("the index file lacks common columns the database needs")

# The parts of a registry: each file with the records to take from it (all,
# or, for a registry with changes, those the index does not place elsewhere)
registry_parts <- function(e) {
  root <- dirname(reg_dir)
  base <- vapply(e$files, \(f) f$path, character(1))
  index <- if (!is.null(e$changes$index)) as.data.frame(read_parquet(file.path(root, e$changes$index$path)))
  if (is.null(index) || !nrow(index)) return(lapply(base, \(p) list(path = file.path(root, p), skip = character(0))))
  days <- unique(index$path)
  c(lapply(base, \(p) list(path = file.path(root, p), skip = index$id)),
    lapply(days, \(p) list(path = file.path(root, p), only = index$id[index$path == p])))
}
read_part <- function(part, want) {
  have <- names(read_parquet(part$path, as_data_frame = FALSE)$schema)
  d <- as.data.frame(read_parquet(part$path, col_select = intersect(want, have)))
  for (c in setdiff(want, have)) d[[c]] <- rep(NA, nrow(d))
  if (length(part$skip)) d <- d[!d$id %in% part$skip, , drop = FALSE]
  if (!is.null(part$only)) d <- d[d$id %in% part$only, , drop = FALSE]
  d[want]
}

# The kind of study, from the registry's own words in study_type: observational
# when it says so (checked first: the OSF's description of an observational
# study speaks of treatments not randomly assigned), interventional when it
# speaks of an intervention, an experiment, randomisation or a treatment,
# other for any other answer, and empty without one
study_kind <- function(x) {
  x <- tolower(as.character(x))
  k <- ifelse(is.na(x) | !nzchar(trimws(x)), NA_integer_, 3L)
  k[!is.na(k) & grepl("interven|experiment|randomi|treatment", x)] <- 1L
  k[!is.na(k) & grepl("observ", x)] <- 2L
  k
}

# The registries of preregistrations, and the fields of metacheck's
# preregistration schema (prereg_schema; the OSF's records have them as
# osf_snapshot.R reads them, AsPredicted's as publish.R reads them) that the
# website shows and searches, by group of questions. The group's name is the
# name of its column in the word index.
prereg_registries <- c("osf", "aspredicted")
schema_groups <- list(
  questions = c("research_questions", "hypotheses_main", "hypotheses_interactions", "theoretical_rationale"),
  design = c("study_design_overview", "design_independent_variables", "manipulated_variables",
             "design_covariates_moderators", "blinding", "randomization"),
  variables = c("design_dependent_variables", "measured_variables", "indices", "manipulation_checks"),
  sample = c("sample_size_text", "sample_size_rationale", "stopping_rule", "data_collection_procedures",
             "existing_data", "existing_data_explanation"),
  analyses = c("statistical_tests", "additional_analyses", "transformations", "inference_criteria",
               "multiple_testing_correction", "assumptions_and_contingencies", "exploratory_analyses"),
  exclusions = c("data_exclusion_criteria", "outliers_and_exclusions", "missing_data_handling"),
  other = c("description", "additional_comments"))
# the fields in z of s (sample_size_text is in r already)
s_cols <- c("template_version", setdiff(unlist(schema_groups, use.names = FALSE), cols))
# A JSON object of the fields that have an answer, compressed with zlib, for
# each row of d. Control characters other than line breaks and tabs (which
# JSON would need written as \u codes) become spaces.
json_text <- function(x) {
  x <- gsub("[\\x01-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]", " ", x, perl = TRUE)
  x <- gsub("\\", "\\\\", x, fixed = TRUE)
  x <- gsub("\"", "\\\"", x, fixed = TRUE)
  x <- gsub("\r", "\\r", x, fixed = TRUE)
  x <- gsub("\n", "\\n", x, fixed = TRUE)
  gsub("\t", "\\t", x, fixed = TRUE)
}
packed <- function(d, fields) {
  members <- vapply(fields, \(f) {
    v <- as.character(d[[f]])
    ifelse(is.na(v) | !nzchar(trimws(v)), NA_character_, paste0('"', f, '":"', json_text(v), '"'))
  }, character(nrow(d)))
  if (is.null(dim(members))) members <- matrix(members, nrow = 1)
  json <- apply(members, 1, \(m) paste0("{", paste(m[!is.na(m)], collapse = ","), "}"))
  blob::as_blob(lapply(json, \(j) memCompress(charToRaw(enc2utf8(j)), "gzip")))
}

regs <- names(m$registries)
grp_of <- ifelse(regs %in% prereg_registries, 1L, 2L)
parts <- unlist(lapply(regs, \(r) lapply(registry_parts(m$registries[[r]]), \(p) c(p, registry = r))), recursive = FALSE)
say(length(regs), "registries,", length(parts), "files")

# 1. the order of registration: the number and date of every record
keys <- lapply(seq_along(parts), function(i) {
  d <- read_part(parts[[i]], c("id", "date_registered"))
  date <- as.character(d$date_registered)
  date[!is.na(date) & !nzchar(trimws(date))] <- NA
  data.frame(part = rep(i, nrow(d)), id = as.character(d$id), date = date)
})
keys <- do.call(rbind, keys)
keys$registry <- vapply(parts, \(p) p$registry, character(1))[keys$part]
dup <- duplicated(keys[c("registry", "id")])
if (any(dup)) fail(sum(dup), "records found twice, such as", keys$registry[dup][1], keys$id[dup][1])
if (anyNA(keys$id) || any(!nzchar(keys$id))) fail("records without a number")
counted <- table(factor(keys$registry, regs))
off <- vapply(regs, \(r) counted[[r]] != (m$registries[[r]]$records %||% -1), logical(1))
if (any(off)) fail("records read differ from the index file for", paste(regs[off], collapse = ", "))
o <- order(!is.na(keys$date), keys$date, keys$registry, keys$id)
keys$rowid <- 0L
keys$rowid[o] <- seq_along(o)
rowids <- split(keys$rowid, keys$part)
say(nrow(keys), "records")

# 2. the database
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
for (f in list.files(out_dir, "^registrations(\\.[0-9a-f]{8})?\\.sqlite3", full.names = TRUE)) unlink(f)
build <- file.path(out_dir, "registrations.build.sqlite3")
# (an unfinished database of a build that stopped)
unlink(build)
con <- dbConnect(SQLite(), build)
# a statement of the database `con` (not printed)
sql <- function(...) invisible(dbExecute(con, ...))
sql(sprintf("PRAGMA page_size = %d", PAGE))
sql("PRAGMA journal_mode = OFF")
sql("PRAGMA synchronous = OFF")
sql("CREATE TABLE registries (reg INTEGER PRIMARY KEY, registry TEXT, name TEXT, records INTEGER, snapshot_date TEXT, grp INTEGER)")
sql("CREATE TABLE kinds (kind INTEGER PRIMARY KEY, label TEXT)")
sql("CREATE TABLE f (rowid INTEGER PRIMARY KEY, reg INTEGER, year INTEGER, kind INTEGER, prosp INTEGER, n INTEGER, grp INTEGER)")
int_cols <- c("registered_prospectively", "days_registered_after_start", "sample_size")
sql(sprintf("CREATE TABLE r (rowid INTEGER PRIMARY KEY, %s)",
                       paste(r_cols, ifelse(r_cols %in% int_cols, "INTEGER", "TEXT"), collapse = ", ")))
sql(sprintf("CREATE TABLE x (rowid INTEGER PRIMARY KEY, %s)", paste(long, "TEXT", collapse = ", ")))
sql("CREATE TABLE s (rowid INTEGER PRIMARY KEY, template_name TEXT, z BLOB)")
t_cols <- c("id", "title", "conditions", "interventions", "outcomes", "sponsor", names(schema_groups), "tags")
sql(sprintf("CREATE VIRTUAL TABLE t USING fts5(%s, content = '', tokenize = 'unicode61 remove_diacritics 2')",
            paste(t_cols, collapse = ", ")))
dbWriteTable(con, "registries", data.frame(
  reg = seq_along(regs), registry = regs,
  name = vapply(regs, \(r) m$registries[[r]]$name %||% r, character(1)),
  records = as.integer(counted[regs]),
  snapshot_date = vapply(regs, \(r) as.character(m$registries[[r]]$snapshot_date %||% NA), character(1)),
  grp = grp_of),
  append = TRUE)
dbWriteTable(con, "kinds", data.frame(kind = 1:3, label = c("interventional", "observational", "other")), append = TRUE)

txt <- function(x) { x <- as.character(x); x[is.na(x)] <- ""; x }
for (i in seq_along(parts)) {
  p <- parts[[i]]
  pre <- p$registry %in% prereg_registries
  d <- read_part(p, if (pre) union(cols, c("template_name", s_cols)) else cols)
  if (!nrow(d)) next
  rid <- rowids[[as.character(i)]]
  for (c in names(d)) if (is.logical(d[[c]]) || c %in% int_cols) d[[c]] <- as.integer(d[[c]]) else d[[c]] <- as.character(d[[c]])
  year <- suppressWarnings(as.integer(substr(d$date_registered, 1, 4)))
  fv <- data.frame(rowid = rid, reg = match(p$registry, regs), year = year, kind = study_kind(d$study_type),
                   prosp = d$registered_prospectively, n = d$sample_size, grp = grp_of[match(p$registry, regs)])
  word <- function(prefix, v) ifelse(is.na(v), "", paste0(prefix, v))
  tags <- trimws(gsub(" +", " ", paste(word("reg", fv$reg), word("y", fv$year), word("k", fv$kind), word("p", fv$prosp),
                                       word("g", fv$grp))))
  # the preregistrations' answers, one text per group of questions
  group_text <- lapply(schema_groups, \(g) if (pre) trimws(do.call(paste, lapply(g, \(f) txt(d[[f]])))) else rep("", nrow(d)))
  dbWithTransaction(con, {
    dbWriteTable(con, "r", cbind(rowid = rid, d[r_cols]), append = TRUE)
    dbWriteTable(con, "x", cbind(rowid = rid, d[long]), append = TRUE)
    dbWriteTable(con, "f", fv, append = TRUE)
    if (pre) dbWriteTable(con, "s", data.frame(rowid = rid, template_name = d$template_name, z = packed(d, s_cols)), append = TRUE)
    dbExecute(con, sprintf("INSERT INTO t (rowid, %s) VALUES (%s)", paste(t_cols, collapse = ", "),
                           paste(rep("?", length(t_cols) + 1), collapse = ", ")),
              params = c(list(rid, d$id, txt(d$title), txt(d$conditions), txt(d$interventions),
                              paste(txt(d$primary_outcomes), txt(d$secondary_outcomes)), txt(d$sponsor)),
                         unname(group_text), list(tags)))
  })
  if (i %% 200 == 0) say(i, "of", length(parts), "files")
}
say("index")
sql("CREATE INDEX f_reg ON f (reg)")
sql("INSERT INTO t (t) VALUES ('optimize')")
sql("ANALYZE")
n_db <- dbGetQuery(con, "SELECT count(*) AS n FROM r")$n
if (n_db != nrow(keys)) fail("the database holds", n_db, "records of", nrow(keys))
# a check that the word index finds what it holds: the titles of 20 records
set.seed(1)
probe <- dbGetQuery(con, sprintf("SELECT rowid, id FROM r WHERE rowid IN (%s)", paste(sample(n_db, min(20, n_db)), collapse = ",")))
for (k in seq_len(nrow(probe))) {
  hit <- dbGetQuery(con, "SELECT rowid FROM t WHERE t MATCH ?", params = list(paste0('id:"', gsub('"', '""', probe$id[k]), '"')))$rowid
  if (!probe$rowid[k] %in% hit) fail("the word index does not find", probe$id[k])
}
# and that the filters' words find what f holds: the records of the smallest
# registry, of one year, and of each value of registered before the start
tag_check <- function(tag, where) {
  a <- dbGetQuery(con, "SELECT count(*) AS n FROM t WHERE t MATCH ?", params = list(paste0("tags : ", tag)))$n
  b <- dbGetQuery(con, paste("SELECT count(*) AS n FROM f WHERE", where))$n
  if (a != b) fail("the word", tag, "finds", a, "records, and f holds", b)
}
small <- which.min(as.integer(counted[regs]))
tag_check(paste0("reg", small), paste("reg =", small))
tag_check("y2020", "year = 2020")
tag_check("p1", "prosp = 1")
tag_check("p0", "prosp = 0")
tag_check("k2", "kind = 2")
tag_check("g1", "grp = 1")
tag_check("g2", "grp = 2")
years <- dbGetQuery(con, "SELECT min(year) AS lo, max(year) AS hi FROM f")
# the database in its final form: rows in the order of their rowid, without
# the room left by the building
final <- file.path(out_dir, "registrations.sqlite3")
unlink(final)
sql(sprintf("VACUUM INTO '%s'", final))
dbDisconnect(con)
unlink(build)
con <- dbConnect(SQLite(), final)
sql("PRAGMA journal_mode = DELETE")
ok <- dbGetQuery(con, "PRAGMA quick_check")[[1]]
dbDisconnect(con)
if (!identical(ok, "ok")) fail("the database fails SQLite's check:", ok[1])

# 3. the chunks and the description
size <- file.size(final)
tag <- substr(unname(tools::md5sum(final)), 1, 8)
name <- sprintf("registrations.%s.sqlite3.", tag)
con_in <- file(final, "rb")
n_chunks <- 0
repeat {
  b <- readBin(con_in, "raw", CHUNK)
  if (!length(b)) break
  writeBin(b, file.path(out_dir, sprintf("%s%03d.png", name, n_chunks)))
  n_chunks <- n_chunks + 1
}
close(con_in)
unlink(final)
jsonlite::write_json(list(
  serverMode = "chunked", requestChunkSize = PAGE * 4, databaseLengthBytes = size,
  serverChunkSize = CHUNK, urlPrefix = paste0(base_url, name), suffixLength = 3, urlSuffix = ".png",
  records = nrow(keys), year_min = years$lo, year_max = years$hi, built = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  manifest_generated = m$generated %||% NA,
  registries = lapply(stats::setNames(regs, regs), \(r) list(records = as.integer(counted[[r]]),
    snapshot_date = m$registries[[r]]$snapshot_date %||% NA))),
  file.path(out_dir, "registrations.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
say("search database:", nrow(keys), "records,", round(size / 1e6), "MB in", n_chunks, "chunks")
