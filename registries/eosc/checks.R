# Checks of an update of the registry snapshots (see update.sh); a failed
# check stops the update before anything is uploaded.
#
#   Rscript checks.R <source> fetch          # ClinicalTrials.gov: the download is complete
#   Rscript checks.R <source> files          # the published files of the source
#   Rscript checks.R <source> online <url>   # 200 records looked up at a public address
args <- commandArgs(TRUE)
source_key <- args[1]
what <- args[2]
data_dir <- Sys.getenv("METACHECK_SNAPSHOT_DIR")
out <- Sys.getenv("SNAPSHOTS_OUT_DIR")
private <- Sys.getenv("SNAPSHOTS_PRIVATE_DIR")
fail <- function(...) { cat("CHECK FAILED:", ..., "\n"); quit(save = "no", status = 1) }
`%||%` <- function(a, b) if (is.null(a)) b else a

# the registries whose records come from the source
of_source <- function(m) {
  names(Filter(\(r) source_key %in% vapply(r$sources %||% list(), \(s) s$key %||% "", character(1)), m$registries))
}
records <- function(m, regs) sum(vapply(regs, \(r) m$registries[[r]]$records %||% 0, numeric(1)))

if (what == "fetch" && source_key == "ctgov") {
  dir <- file.path(data_dir, "ctgov")
  pages <- list.files(file.path(dir, "raw"), "^page_\\d+\\.json\\.gz$")
  n <- as.integer(sub("^page_(\\d+)\\.json\\.gz$", "\\1", pages))
  if (!length(n) || !identical(sort(n), seq_along(n))) fail("the pages are not 1 to", length(n))
  if (nzchar(paste(readLines(file.path(dir, "next_page.txt"), warn = FALSE), collapse = ""))) fail("the download is not finished")
  first <- jsonlite::fromJSON(paste(readLines(file.path(dir, "raw", "page_0001.json.gz"), warn = FALSE, encoding = "UTF-8"), collapse = "\n"),
                              simplifyVector = FALSE)
  total <- first$totalCount
  if (is.null(total)) fail("the first page does not give the number of studies")
  # studies registered during the download can add a page
  if (length(n) < ceiling(total / 1000) || length(n) > ceiling(total / 1000) + 2)
    fail(length(n), "pages for", total, "studies")
  cat(length(n), "pages for", total, "studies\n")
}

if (what == "files") {
  was <- jsonlite::read_json(file.path(data_dir, "manifest_before.json"))
  m <- jsonlite::read_json(file.path(out, "registries", "manifest.json"))
  pm <- jsonlite::read_json(file.path(private, "registries_private", "manifest.json"))
  gone <- setdiff(names(was$registries), names(m$registries))
  if (length(gone)) fail("registries no longer in the index file:", paste(gone, collapse = ", "))
  gone <- setdiff(names(m$registries), names(pm$registries))
  if (length(gone)) fail("registries without a private part:", paste(gone, collapse = ", "))
  regs <- of_source(m)
  if (!length(regs)) fail("no registry of", source_key, "in the index file")
  before <- records(was, of_source(was))
  now <- records(m, regs)
  if (now < 0.99 * before) fail(now, "records of", source_key, "in the files,", before, "before")
  for (r in regs) {
    e <- m$registries[[r]]
    if (sum(vapply(e$files, \(f) f$records, numeric(1))) != e$records) fail("the files of", r, "do not add up")
  }
  check_files <- function(entries, root) for (f in entries) {
    p <- file.path(root, f$path)
    if (!file.exists(p)) fail(f$path, "is listed but not there")
    if (!identical(digest::digest(file = p, algo = "sha256"), f$sha256)) fail(f$path, "differs from its checksum")
  }
  check_files(c(unlist(lapply(m$registries, \(r) r$files), recursive = FALSE), m$crosswalk, unname(m$tables)), out)
  check_files(unlist(lapply(pm$registries, \(r) r$files), recursive = FALSE), private)
  if ("contact" %in% unlist(m$common_columns)) fail("contact is a common column of the public files")
  old <- unlist(lapply(of_source(was), \(r) vapply(was$registries[[r]]$files, \(f) f$sha256, character(1))))
  new <- unlist(lapply(regs, \(r) vapply(m$registries[[r]]$files, \(f) f$sha256, character(1))))
  dates <- unique(unlist(lapply(regs, \(r) m$registries[[r]]$snapshot_date)))
  s <- paste0(now, " records (", before, " before) of ", length(regs), " registr", if (length(regs) == 1) "y" else "ies",
              ", ", sum(!new %in% old), " of ", length(new), " files new or changed, snapshot date ", max(unlist(dates)))
  writeLines(s, file.path(data_dir, paste0("summary_", source_key, ".txt")))
  cat(s, "\n")
}

if (what == "online") {
  suppressMessages(devtools::load_all(Sys.getenv("METACHECK_PATH"), quiet = TRUE))
  m <- jsonlite::read_json(file.path(out, "registries", "manifest.json"))
  files <- unlist(lapply(of_source(m), \(r) vapply(m$registries[[r]]$files, \(f) f$path, character(1))))
  set.seed(as.integer(Sys.Date()))
  files <- sample(files, min(200, length(files)))
  options(metacheck.snapshot.dir = NULL, metacheck.snapshot.url = args[3])
  for (f in files) {
    d <- as.data.frame(arrow::read_parquet(file.path(out, f)))
    truth <- d[sample(nrow(d), 1), , drop = FALSE]
    registry <- basename(dirname(f))
    got <- .prereg_snapshot_online(registry, truth$id, identity, names(truth))[[truth$id]]
    if (is.null(got)) fail(truth$id, "of", registry, "not found at", args[3])
    rownames(got) <- rownames(truth) <- NULL
    if (!isTRUE(all.equal(got, truth, check.attributes = FALSE))) fail(truth$id, "of", registry, "at", args[3], "differs from the file here")
  }
  cat(length(files), "records looked up at", args[3], "and equal\n")
}
