# Checks of an update of the registry snapshots (see update.sh); a failed
# check stops the update before anything is uploaded.
#
#   Rscript checks.R <source> fetch          # ClinicalTrials.gov: the downloads are complete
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
# the files of a registry's entry: the large files and, for a registry with
# changes (see publish.R), the files of each day of changes and the index
entry_files <- function(e) c(e$files, unlist(lapply(e$changes$days %||% list(), \(d) d$files), recursive = FALSE),
                             if (!is.null(e$changes$index)) list(e$changes$index))

if (what == "fetch" && source_key == "ctgov") {
  dir <- file.path(data_dir, "ctgov")
  # a download (the full one in raw/, or an update in updates/<day>/) is
  # complete: pages 1 to n, no next page, and as many pages as the first page's
  # number of studies needs
  check_download <- function(pages_dir, state, what) {
    pages <- list.files(pages_dir, "^page_\\d+\\.json\\.gz$")
    n <- as.integer(sub("^page_(\\d+)\\.json\\.gz$", "\\1", pages))
    if (!length(n) || !identical(sort(n), seq_along(n))) fail("the pages of", what, "are not 1 to", length(n))
    if (!file.exists(state) || nzchar(paste(readLines(state, warn = FALSE), collapse = ""))) fail(what, "is not finished")
    first <- jsonlite::fromJSON(paste(readLines(file.path(pages_dir, "page_0001.json.gz"), warn = FALSE, encoding = "UTF-8"), collapse = "\n"),
                                simplifyVector = FALSE)
    total <- first$totalCount
    if (is.null(total)) fail("the first page of", what, "does not give the number of studies")
    # studies registered during the download can add a page
    if (length(n) < ceiling(total / 1000) || length(n) > max(1, ceiling(total / 1000)) + 2)
      fail(length(n), "pages for", total, "studies in", what)
    cat(what, "-", length(n), "pages for", total, "studies\n")
  }
  check_download(file.path(dir, "raw"), file.path(dir, "next_page.txt"), "the full download")
  f <- file.path(dir, "download_date.txt")
  full <- if (file.exists(f)) trimws(paste(readLines(f, warn = FALSE), collapse = "")) else ""
  ups <- list.dirs(file.path(dir, "updates"), recursive = FALSE)
  ups <- sort(ups[grepl("^\\d{4}-\\d{2}-\\d{2}$", basename(ups)) & basename(ups) >= full])
  for (u in ups) check_download(u, file.path(u, "next_page.txt"), paste("the update of", basename(u)))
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
    n <- \(files) sum(vapply(files, \(f) f$records, numeric(1)))
    if (is.null(e$changes)) {
      if (n(e$files) != e$records) fail("the files of", r, "do not add up")
      next
    }
    if (n(e$files) != e$base_records) fail("the large files of", r, "do not add up")
    for (d in e$changes$days) if (n(d$files) != d$records) fail("the files of", r, "of", d$date, "do not add up")
    if (e$changes$records > 0) {
      ix <- as.data.frame(arrow::read_parquet(file.path(out, e$changes$index$path)))
      if (nrow(ix) != e$changes$records || anyDuplicated(ix$id)) fail("the index of the changes of", r, "is wrong")
      day_files <- unlist(lapply(e$changes$days, \(d) vapply(d$files, \(f) f$path, character(1))))
      if (!all(ix$path %in% day_files)) fail("the index of the changes of", r, "names files that are not there")
    }
  }
  check_files <- function(entries, root) for (f in entries) {
    p <- file.path(root, f$path)
    if (!file.exists(p)) fail(f$path, "is listed but not there")
    if (!identical(digest::digest(file = p, algo = "sha256"), f$sha256)) fail(f$path, "differs from its checksum")
  }
  check_files(c(unlist(lapply(m$registries, entry_files), recursive = FALSE), m$crosswalk, unname(m$tables)), out)
  check_files(unlist(lapply(pm$registries, entry_files), recursive = FALSE), private)
  if ("contact" %in% unlist(m$common_columns)) fail("contact is a common column of the public files")
  old <- unlist(lapply(of_source(was), \(r) vapply(entry_files(was$registries[[r]]), \(f) f$sha256, character(1))))
  new <- unlist(lapply(regs, \(r) vapply(entry_files(m$registries[[r]]), \(f) f$sha256, character(1))))
  dates <- unique(unlist(lapply(regs, \(r) m$registries[[r]]$snapshot_date)))
  s <- paste0(now, " records (", before, " before) of ", length(regs), " registr", if (length(regs) == 1) "y" else "ies",
              ", ", sum(!new %in% old), " of ", length(new), " files new or changed, snapshot date ", max(unlist(dates)))
  writeLines(s, file.path(data_dir, paste0("summary_", source_key, ".txt")))
  cat(s, "\n")
}

if (what == "online") {
  suppressMessages(devtools::load_all(Sys.getenv("METACHECK_PATH"), quiet = TRUE))
  m <- jsonlite::read_json(file.path(out, "registries", "manifest.json"))
  set.seed(as.integer(Sys.Date()))
  # a record of each of 200 files, a quarter of them files of changes when a
  # registry has them; a record given by the changes is compared with the row
  # there, the others with the row in the large file
  base <- unlist(lapply(of_source(m), \(r) vapply(m$registries[[r]]$files, \(f) f$path, character(1))))
  changed <- unlist(lapply(of_source(m), \(r) unlist(lapply(m$registries[[r]]$changes$days %||% list(),
                                                            \(d) vapply(d$files, \(f) f$path, character(1))))))
  k <- min(length(changed), 50)
  files <- c(sample(changed, k), sample(base, min(200 - k, length(base))))
  index <- list()
  for (r in of_source(m)) {
    rel <- m$registries[[r]]$changes$index$path
    if (!is.null(rel)) index[[r]] <- as.data.frame(arrow::read_parquet(file.path(out, rel)))
  }
  options(metacheck.snapshot.dir = NULL, metacheck.snapshot.url = args[3])
  for (f in files) {
    registry <- sub("^registries/([^/]+)/.*$", "\\1", f)
    d <- as.data.frame(arrow::read_parquet(file.path(out, f)))
    ix <- index[[registry]]
    # in a file of changes, a record that is still current there
    if (!is.null(ix) && f %in% changed) d <- d[d$id %in% ix$id[ix$path == f], , drop = FALSE]
    if (!nrow(d)) next
    truth <- d[sample(nrow(d), 1), , drop = FALSE]
    now <- if (is.null(ix)) NA else ix$path[match(truth$id, ix$id)]
    if (!is.na(now) && now != f) {
      d <- as.data.frame(arrow::read_parquet(file.path(out, now)))
      truth <- d[d$id == truth$id, , drop = FALSE]
    }
    got <- .prereg_snapshot_online(registry, truth$id, identity, names(truth))[[truth$id]]
    if (is.null(got)) fail(truth$id, "of", registry, "not found at", args[3])
    rownames(got) <- rownames(truth) <- NULL
    if (!isTRUE(all.equal(got, truth, check.attributes = FALSE))) fail(truth$id, "of", registry, "at", args[3], "differs from the file here")
  }
  cat(length(files), "records looked up at", args[3], "and equal\n")
}
