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
metacheck_ns <- function() {
  path <- Sys.getenv("METACHECK_PATH")
  if (nzchar(path)) {
    suppressMessages(pkgload::load_all(path, quiet = TRUE, export_all = FALSE))
    return(list(ns = asNamespace("metacheck"), version = as.character(read.dcf(file.path(path, "DESCRIPTION"), "Version"))))
  }
  list(ns = asNamespace("metacheck"), version = as.character(utils::packageVersion("metacheck")))
}

# FLoRA: the file FORRT prepares every night in its repository
# (forrtproject/flora-validation, output/flora.csv, with
# output/flora_release_manifest.json), newer than the versions on Zenodo, which
# come out about once a month. Stored is metacheck's summary of it
# (.FLoRA_summarise(): the 10 columns its replication check uses), as plain
# text, so Git keeps only the rows that change. It is made again when FORRT's
# file or the summarising metacheck version changed.
flora <- function(before) {
  repo <- "forrtproject/flora-validation"
  # the last commit that changed the file, so the file and its manifest come from the same commit
  commit <- get(sprintf("https://api.github.com/repos/%s/commits?path=output/flora.csv&per_page=1", repo)) |>
    httr2::resp_body_json()
  sha <- commit[[1]]$sha
  raw <- sprintf("https://raw.githubusercontent.com/%s/%s/", repo, sha)
  made <- jsonlite::fromJSON(httr2::resp_body_string(get(paste0(raw, "output/flora_release_manifest.json"))))
  version <- substr(made$generated_at, 1, 10)
  mc <- metacheck_ns()
  have <- vapply(before$files %||% list(), \(f) f$path, character(1))
  if (identical(before$sha256_source, made$sha256) && identical(before$summarised_by, mc$version) &&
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
       records = nrow(s),
       columns = names(s),
       files = list(file_entry("databases/flora/flora.csv")))
}

builders <- list(flora = flora)
dbs <- old$databases %||% list()
for (name in names(builders)) dbs[[name]] <- builders[[name]](dbs[[name]])
new <- list(databases = dbs)
if (!identical(new$databases, old$databases)) {
  new$updated <- format(Sys.Date())
  new <- new[c("updated", "databases")]
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(new, manifest_path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
} else {
  new <- old
}
s <- paste(vapply(names(new$databases), \(n) {
  d <- new$databases[[n]]
  sprintf("%s %s (%s records)%s", n, d$version, format(d$records, big.mark = ","),
          if (identical(d, old$databases[[n]])) ", unchanged" else ", new")
}, character(1)), collapse = "; ")
writeLines(s, file.path(summary_dir, "summary_databases.txt"))
cat(s, "\n")
