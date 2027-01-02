# Databases other than the registries, for the snapshots: each is fetched from
# its source when the source has a new version, checked, and written under
# databases/ in a copy of the snapshots' data branch, with databases/manifest.json
# (version, DOI, date, number of records, columns, and each file with its size
# and sha256). Run by registries/eosc/update.sh databases.
#
#   SNAPSHOTS_OUT_DIR=<copy of the data branch> Rscript databases/publish.R
#   SNAPSHOTS_OUT_DIR=<copy of the data branch> Rscript databases/publish.R online <address>
#
# The second form checks that the files at a public address (the EOSC
# container, or GitHub at a commit) are the ones here.
#
# FLoRA, the FORRT Library of Reproduction and Replication Attempts (CC BY 4.0):
# metacheck's summary (databases/flora/flora.csv, the 10 columns its
# replication check uses, about 2.9 MB, 0.9 MB when GitHub sends it compressed)
# of the flora.csv FORRT prepares every night in
# github.com/forrtproject/flora-validation. metacheck's FLoRA() reads it, and
# falls back to FORRT's own file and to Zenodo.
#
# Retraction Watch (Crossref): metacheck's summary
# (databases/retractionwatch/retractionwatch.csv, one row per DOI, about
# 3.2 MB, 0.6 MB when GitHub sends it compressed) of the retraction_watch.csv
# Crossref publishes every night in gitlab.com/crossref/retraction-watch-data.
# metacheck's retractionwatch() reads it, and falls back to that file.
#
# Journal names from Wikidata (CC0), queried through QLever's copy of Wikidata:
# the two lists metacheck's ref_accuracy uses (databases/journals/: journal
# names that look like conference names, and the former and later names of
# journals with the links between them), made with metacheck's
# .journal_names_query() and .journal_successions_query().
#
# The Problematic Paper Screener's seven fingerprint lists (databases/pps/,
# tortured phrases, SCIgen, Mathgen, SBIR, Dada, suspect phrases, citejacked
# journals), kept as the Screener sends them: a copy for metacheck's
# tortured_phrases module, which reads it before asking the Screener, and a
# backup. The Screener invites everyone to screen against its lists; it states
# no licence.
#
# A database whose source fails keeps its last copy, and the summary line says
# so. `checked_at` is the time the database was last found current, so a copy
# whose source did not change for weeks is not taken as an update that stopped.
args <- commandArgs(TRUE)
out <- Sys.getenv("SNAPSHOTS_OUT_DIR")
if (!nzchar(out)) stop("SNAPSHOTS_OUT_DIR is not set")
dir <- file.path(out, "databases")
manifest_path <- file.path(dir, "manifest.json")
summary_dir <- Sys.getenv("METACHECK_SNAPSHOT_DIR", tempdir())
ua <- "metacheck snapshots (https://github.com/scienceverse/snapshots)"
log_line <- function(...) cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), ..., "\n")

get <- function(url, path = NULL) {
  httr2::request(url) |>
    httr2::req_user_agent(ua) |>
    httr2::req_retry(max_tries = 4, backoff = \(i) 20 * i, retry_on_failure = TRUE) |>
    httr2::req_timeout(600) |>
    httr2::req_perform(path = path)
}

file_entry <- function(rel) {
  path <- file.path(out, rel)
  list(path = rel, bytes = file.size(path), sha256 = digest::digest(file = path, algo = "sha256"),
       md5 = unname(tools::md5sum(path)))
}

# 1. Check of the files at a public address
if (length(args) && args[1] == "online") {
  base <- sub("/+$", "", args[2])
  here <- jsonlite::read_json(manifest_path)
  tmp <- tempfile()
  get(paste0(base, "/databases/manifest.json"), tmp)
  there <- jsonlite::read_json(tmp)
  if (!identical(there, here)) stop("the manifest at ", base, " differs from the one here")
  n <- 0
  for (db in here$databases) for (f in db$files) {
    get(paste0(base, "/", f$path), tmp)
    if (!identical(digest::digest(file = tmp, algo = "sha256"), f$sha256)) stop(f$path, " at ", base, " differs from its checksum")
    n <- n + 1
  }
  cat(n, "files at", base, "equal to the manifest\n")
  quit(save = "no")
}

old <- if (file.exists(manifest_path)) jsonlite::read_json(manifest_path) else list()

# The metacheck package that summarises a database (METACHECK_PATH: a
# checkout, as on the EOSC computer; else the installed package), and its version
mc_loaded <- NULL
metacheck_ns <- function() {
  if (!is.null(mc_loaded)) return(mc_loaded)
  path <- Sys.getenv("METACHECK_PATH")
  mc_loaded <<- if (nzchar(path)) {
    suppressMessages(pkgload::load_all(path, quiet = TRUE, export_all = FALSE))
    list(ns = asNamespace("metacheck"), version = as.character(read.dcf(file.path(path, "DESCRIPTION"), "Version")))
  } else {
    list(ns = asNamespace("metacheck"), version = as.character(utils::packageVersion("metacheck")))
  }
  mc_loaded
}

# A checksum of the code that makes a summary: the metacheck function `name`
# and every metacheck function it uses, directly or through another. A summary
# is made again when this changes, not at every new metacheck version.
code_checksum <- function(name) {
  ns <- metacheck_ns()$ns
  todo <- name
  done <- character(0)
  while (length(todo)) {
    f <- get(todo[1], envir = ns, inherits = FALSE)
    done <- c(done, todo[1])
    if (is.function(f)) {
      used <- codetools::findGlobals(f)
      todo <- c(todo, used[vapply(used, exists, logical(1), envir = ns, inherits = FALSE)])
    }
    todo <- setdiff(todo, done)
  }
  code <- lapply(sort(done), \(n) {
    x <- get(n, envir = ns, inherits = FALSE)
    c(n, if (is.function(x)) deparse(utils::removeSource(x)) else deparse(x))
  })
  digest::digest(paste(unlist(code), collapse = "\n"), algo = "sha256", serialize = FALSE)
}

# FLoRA: the file FORRT prepares every night in its repository
# (forrtproject/flora-validation, output/flora.csv, with
# output/flora_release_manifest.json), newer than the versions on Zenodo, which
# come out about once a month. Stored is metacheck's summary of it
# (.FLoRA_summarise(): the 10 columns its replication check uses), as plain
# text, so Git keeps only the rows that change. It is made again when FORRT's
# file or the code that summarises it changed.
build_flora <- function(before) {
  repo <- "forrtproject/flora-validation"
  # the last commit that changed the file, so the file and its manifest come from the same commit
  commit <- get(sprintf("https://api.github.com/repos/%s/commits?path=output/flora.csv&per_page=1", repo)) |>
    httr2::resp_body_json()
  sha <- commit[[1]]$sha
  raw <- sprintf("https://raw.githubusercontent.com/%s/%s/", repo, sha)
  made <- jsonlite::fromJSON(httr2::resp_body_string(get(paste0(raw, "output/flora_release_manifest.json"))))
  version <- substr(made$generated_at, 1, 10)
  mc <- metacheck_ns()
  code <- code_checksum(".FLoRA_summarise")
  have <- vapply(before$files %||% list(), \(f) f$path, character(1))
  if (identical(before$sha256_source, made$sha256) && identical(before$sha256_code, code) &&
      length(have) && all(file.exists(file.path(out, have)))) {
    log_line("FLoRA of", version, "unchanged")
    return(before)
  }

  csv <- tempfile(fileext = ".csv")
  get(paste0(raw, "output/flora.csv"), csv)
  if (!identical(digest::digest(file = csv, algo = "sha256"), made$sha256)) stop("the download of flora.csv is incomplete")
  x <- readr::read_csv(csv, col_types = readr::cols(.default = "c"), na = c("", "NA"), progress = FALSE)
  if (!identical(nrow(x), as.integer(made$rows))) stop("flora.csv has ", nrow(x), " records, its manifest says ", made$rows)
  if (!nrow(x)) stop("flora.csv has no records")
  if (anyDuplicated(x$id)) stop("flora.csv has ids that occur twice")
  s <- mc$ns$.FLoRA_summarise(x)
  if (!nrow(s)) stop("the summary of flora.csv has no rows")

  dir.create(file.path(dir, "flora"), recursive = TRUE, showWarnings = FALSE)
  # what earlier versions of this script stored
  unlink(file.path(dir, "flora", c("flora.csv.gz", "CODEBOOK.md", "FLORA_DATA_TABLE.md")))
  readr::write_csv(as.data.frame(s), file.path(dir, "flora", "flora.csv"), na = "", eol = "\n")
  log_line("FLoRA of", version, "-", nrow(x), "records, summary of", nrow(s), "rows, was",
           before$version %||% "not here")
  list(title = "FORRT Library of Reproduction and Replication Attempts (FLoRA)",
       source = sprintf("https://github.com/%s/blob/%s/output/flora.csv", repo, sha),
       version = version,
       prepared_at = made$generated_at,
       commit = sha,
       releases = "https://doi.org/10.5281/zenodo.24461022",
       licence = "cc-by-4.0",
       records_source = nrow(x),
       sha256_source = made$sha256,
       summarised_by = mc$version,
       sha256_code = code,
       records = nrow(s),
       columns = names(s),
       files = list(file_entry("databases/flora/flora.csv")))
}

# Retraction Watch: the database Crossref publishes every night on GitLab
# (crossref/retraction-watch-data, retraction_watch.csv, about 70 MB). Stored is
# metacheck's summary of it (.rw_summarise(): one row per DOI with the natures
# of its notes and their dates), as plain text. GitLab gives the file's sha256
# and last commit in the headers of a request for its details, so the file is
# downloaded only when it changed, or when the code that summarises it did.
build_retractionwatch <- function(before) {
  api <- "https://gitlab.com/api/v4/projects/crossref%2Fretraction-watch-data/repository"
  head <- httr2::request(paste0(api, "/files/retraction_watch.csv?ref=main")) |>
    httr2::req_method("HEAD") |>
    httr2::req_user_agent(ua) |>
    httr2::req_retry(max_tries = 4, backoff = \(i) 20 * i, retry_on_failure = TRUE) |>
    httr2::req_perform()
  sha256 <- httr2::resp_header(head, "x-gitlab-content-sha256")
  commit <- httr2::resp_header(head, "x-gitlab-last-commit-id")
  if (is.null(sha256) || is.null(commit)) stop("GitLab gave no checksum or commit for retraction_watch.csv")
  committed <- httr2::resp_body_json(get(paste0(api, "/commits/", commit)))$committed_date
  version <- substr(committed, 1, 10)
  mc <- metacheck_ns()
  code <- code_checksum(".rw_summarise")
  have <- vapply(before$files %||% list(), \(f) f$path, character(1))
  if (identical(before$sha256_source, sha256) && identical(before$sha256_code, code) &&
      length(have) && all(file.exists(file.path(out, have)))) {
    log_line("Retraction Watch of", version, "unchanged")
    return(before)
  }

  csv <- tempfile(fileext = ".csv")
  get(sprintf("https://gitlab.com/crossref/retraction-watch-data/-/raw/%s/retraction_watch.csv", commit), csv)
  if (!identical(digest::digest(file = csv, algo = "sha256"), sha256)) stop("the download of retraction_watch.csv is incomplete")
  x <- utils::read.csv(csv)
  need <- c("OriginalPaperDOI", "RetractionNature", "RetractionDate")
  if (length(setdiff(need, names(x)))) stop("retraction_watch.csv lacks the columns ", paste(setdiff(need, names(x)), collapse = ", "))
  if (!nrow(x)) stop("retraction_watch.csv has no records")
  s <- mc$ns$.rw_summarise(x)
  if (!nrow(s)) stop("the summary of retraction_watch.csv has no rows")

  dir.create(file.path(dir, "retractionwatch"), recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(s, file.path(dir, "retractionwatch", "retractionwatch.csv"), na = "", eol = "\n")
  log_line("Retraction Watch of", version, "-", nrow(x), "records, summary of", nrow(s), "rows, was",
           before$version %||% "not here")
  list(title = "Retraction Watch database (Crossref)",
       source = sprintf("https://gitlab.com/crossref/retraction-watch-data/-/blob/%s/retraction_watch.csv", commit),
       version = version,
       prepared_at = committed,
       commit = commit,
       records_source = nrow(x),
       sha256_source = sha256,
       summarised_by = mc$version,
       sha256_code = code,
       records = nrow(s),
       columns = names(s),
       files = list(file_entry("databases/retractionwatch/retractionwatch.csv")))
}

# Journal names from Wikidata, for ref_accuracy: metacheck's own functions query
# QLever, so the lists here are the ones metacheck would make. Stored as plain
# text in a fixed order, with Wikidata's item numbers, so a new copy differs
# from the last only where Wikidata changed (metacheck drops the numbers when it
# reads them). A new copy is written only when a list changed.
build_journals <- function(before) {
  mc <- metacheck_ns()
  titles <- mc$ns$.journal_names_query(tries = 6)
  Sys.sleep(5)
  s <- mc$ns$.journal_successions_query(tries = 6)
  if (length(titles) < 10000 || nrow(s$names) < 40000) {
    stop("QLever gave too few names (", length(titles), " and ", nrow(s$names), "): an incomplete answer")
  }
  tmp <- tempfile()
  dir.create(tmp)
  readr::write_csv(data.frame(title = titles), file.path(tmp, "journal_names.csv"), na = "", eol = "\n")
  readr::write_csv(s$names, file.path(tmp, "journal_successions.csv"), na = "", eol = "\n")
  readr::write_csv(s$links, file.path(tmp, "journal_links.csv"), na = "", eol = "\n")
  files <- c("journal_names.csv", "journal_successions.csv", "journal_links.csv")
  sha <- digest::digest(paste(vapply(file.path(tmp, files), digest::digest, "", file = TRUE, algo = "sha256"),
                              collapse = " "), algo = "sha256", serialize = FALSE)
  have <- vapply(before$files %||% list(), \(f) f$path, character(1))
  if (identical(before$sha256_source, sha) && length(have) && all(file.exists(file.path(out, have)))) {
    log_line("Journal names of", before$version, "unchanged")
    return(before)
  }
  dir.create(file.path(dir, "journals"), recursive = TRUE, showWarnings = FALSE)
  file.copy(file.path(tmp, files), file.path(dir, "journals", files), overwrite = TRUE)
  log_line("Journal names:", length(titles), "conference-like journal names,", nrow(s$names), "former and later names,",
           nrow(s$links), "links; was", before$version %||% "not here")
  list(title = "Journal names from Wikidata (for metacheck's ref_accuracy)",
       source = "https://qlever.dev/wikidata (Wikidata, items with an ISSN)",
       version = format(Sys.Date()),
       prepared_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
       licence = "cc0-1.0",
       sha256_source = sha,
       summarised_by = mc$version,
       records = nrow(s$names),
       journal_names = length(titles),
       links = nrow(s$links),
       columns = c("title", "item", "name", "from", "to"),
       files = lapply(file.path("databases", "journals", files), file_entry))
}

# The Problematic Paper Screener's fingerprint lists, each with a column its
# first line must have. A list is replaced only by a download that is the list:
# a CSV file (a failed download is an HTML page) with that column and at least
# one row. A list that fails keeps its last copy; when every list fails, the
# database is not updated.
build_pps <- function(before) {
  lists <- c(tortured = "Fingerprint - Tortured Phrase", scigen = "Fingerprint", mathgen = "Fingerprint",
             sbir = "Fingerprint", dada = "Fingerprint", suspect = "Fingerprint", citejacked = "Fingerprint")
  dir.create(file.path(dir, "pps"), recursive = TRUE, showWarnings = FALSE)
  got <- 0
  for (n in names(lists)) {
    tmp <- tempfile(fileext = ".csv")
    why <- tryCatch({
      get(sprintf("https://dbrech.irit.fr/pls/apex/f?p=9999:5::IR%%5B%s%%5D_CSV::::", n), tmp)
      first <- readLines(tmp, n = 1, warn = FALSE, encoding = "UTF-8")
      x <- utils::read.csv(tmp, check.names = FALSE, colClasses = "character", encoding = "UTF-8")
      if (!length(first) || startsWith(trimws(first), "<")) "an HTML page, not a CSV file"
      else if (!lists[[n]] %in% names(x)) paste0("no column '", lists[[n]], "'")
      else if (!nrow(x)) "no rows"
      else NULL
    }, error = \(e) conditionMessage(e))
    if (is.null(why)) {
      file.copy(tmp, file.path(dir, "pps", paste0(n, ".csv")), overwrite = TRUE)
      got <- got + 1
    } else {
      log_line("PPS list", n, "kept its last copy:", why)
    }
    unlink(tmp)
  }
  if (got == 0) stop("no list of the Problematic Paper Screener could be downloaded")
  have <- file.path("databases", "pps", paste0(names(lists), ".csv"))
  have <- have[file.exists(file.path(out, have))]
  files <- lapply(have, file_entry)
  same_files <- \(a, b) identical(lapply(a, `[[`, "sha256"), lapply(b %||% list(), `[[`, "sha256"))
  if (same_files(files, before$files)) {
    log_line("PPS lists of", before$version, "unchanged")
    return(before)
  }
  tortured <- utils::read.csv(file.path(dir, "pps", "tortured.csv"), check.names = FALSE, colClasses = "character")
  log_line("PPS lists:", length(files), "lists,", nrow(tortured), "tortured phrases; was", before$version %||% "not here")
  list(title = "Problematic Paper Screener: fingerprint lists",
       source = "https://dbrech.irit.fr/pls/apex/f?p=9999:5::::::",
       version = format(Sys.Date()),
       prepared_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
       licence = "none stated; the Screener invites everyone to screen against its lists",
       records = nrow(tortured),
       columns = names(tortured),
       files = files)
}

builders <- list(flora = build_flora, retractionwatch = build_retractionwatch,
                 journals = build_journals, pps = build_pps)
dbs <- old$databases %||% list()
failed <- character(0)
for (name in names(builders)) {
  got <- tryCatch(builders[[name]](dbs[[name]]), error = \(e) {
    log_line(name, "not updated:", conditionMessage(e))
    failed[[name]] <<- conditionMessage(e)
    NULL
  })
  if (is.null(got)) next
  got$checked_at <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  dbs[[name]] <- got
}
unchecked <- \(d) { d$checked_at <- NULL; d }
same <- \(a, b) identical(lapply(a %||% list(), unchecked), lapply(b %||% list(), unchecked))
new <- list(updated = if (same(dbs, old$databases)) old$updated %||% format(Sys.Date()) else format(Sys.Date()),
            databases = dbs)
if (!identical(new, old)) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(new, manifest_path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
}
s <- paste(vapply(names(new$databases), \(n) {
  d <- new$databases[[n]]
  sprintf("%s %s (%s records)%s", n, d$version, format(d$records, big.mark = ","),
          if (n %in% names(failed)) paste0(", NOT UPDATED (", failed[[n]], ")")
          else if (identical(unchecked(d), unchecked(old$databases[[n]]))) ", unchanged" else ", new")
}, character(1)), collapse = "; ")
writeLines(s, file.path(summary_dir, "summary_databases.txt"))
cat(s, "\n")
# every database failed: the update stops here, and is reported as failed
if (length(failed) == length(builders)) quit(save = "no", status = 1)
