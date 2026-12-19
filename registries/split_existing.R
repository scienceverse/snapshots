# Splits a published copy of registries/ into its public and private parts
# (see private.R), file by file, keeping the layout: once, for the files that
# were published before the split; publish.R splits every new publish.
#
#   Rscript registries/split_existing.R <copy> <public out> <private out>
#
# <copy> holds registries/manifest.json and the files it names. Writes
# <public out>/registries/... (the files without the private columns and with
# e-mail addresses masked; the crosswalk and the tables as they were) and
# <private out>/registries_private/... (the private parts, with a manifest).

args <- commandArgs(TRUE)
if (length(args) != 3) stop("usage: Rscript registries/split_existing.R <copy> <public out> <private out>")
from <- args[1]
to <- args[2]
private_to <- args[3]
here <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
source(file.path(here, "private.R"))

log_line <- function(...) cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), ..., "\n")
`%||%` <- function(a, b) if (is.null(a)) b else a

m <- jsonlite::read_json(file.path(from, "registries", "manifest.json"), simplifyVector = FALSE)
q_path <- file.path(from, "registries", "osf_questions.parquet")
questions <- if (file.exists(q_path)) as.data.frame(arrow::read_parquet(q_path)) else NULL

write_rows <- function(rows, root, rel) {
  path <- file.path(root, rel)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  arrow::write_parquet(rows, path, compression = "zstd", compression_level = 9)
  list(path = rel, records = nrow(rows), bytes = file.size(path),
       sha256 = digest::digest(file = path, algo = "sha256"),
       data_hash = digest::digest(rows[, setdiff(names(rows), "snapshot_date"), drop = FALSE], algo = "xxhash64"))
}

private_entries <- list()
masked <- list()
for (r in names(m$registries)) {
  e <- m$registries[[r]]
  priv <- list()
  e$files <- lapply(e$files, \(f) {
    x <- as.data.frame(arrow::read_parquet(file.path(from, f$path), mmap = FALSE))
    s <- split_private(x, if (r == "osf") questions)
    masked[[r]] <<- union(masked[[r]], s$masked)
    if (nrow(s$private)) {
      rel <- sub("^registries/", "registries_private/", f$path)
      priv[[length(priv) + 1]] <<- write_rows(s$private, private_to, rel)
    }
    write_rows(s$public, to, f$path)
  })
  private_entries[[r]] <- list(registry = r, records = sum(vapply(priv, \(f) f$records, numeric(1))),
                               prefix_length = e$prefix_length, files = priv)
  m$registries[[r]] <- e
  log_line(r, "-", length(e$files), "files;", private_entries[[r]]$records, "records with private data;",
           "e-mail addresses masked in", paste(masked[[r]], collapse = ", "))
}

# the crosswalk and the tables have numbers and template wording only
for (f in c(m$crosswalk, unname(m$tables))) {
  dir.create(dirname(file.path(to, f$path)), recursive = TRUE, showWarnings = FALSE)
  file.copy(file.path(from, f$path), file.path(to, f$path), overwrite = TRUE)
}
fields <- utils::read.delim(file.path(from, "registries", "fields.tsv"), quote = "", na.strings = "",
                            colClasses = "character")
fields <- fields[!is_private(fields$field), , drop = FALSE]
utils::write.table(fields, file.path(to, "registries", "fields.tsv"), sep = "\t", quote = FALSE,
                   row.names = FALSE, na = "")
m$common_columns <- setdiff(unlist(m$common_columns), unlist(m$common_columns)[is_private(unlist(m$common_columns))])
m$generated <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
jsonlite::write_json(m, file.path(to, "registries", "manifest.json"), auto_unbox = TRUE, pretty = TRUE,
                     null = "null", na = "null")
jsonlite::write_json(list(topic = "registries_private", generated = m$generated,
                          note = "Personal contact information of the public registries/ files; not to be published",
                          registries = private_entries),
                     file.path(private_to, "registries_private", "manifest.json"),
                     auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
log_line("public copy in", to, "; private copy in", private_to)
