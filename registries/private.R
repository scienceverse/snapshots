# What stays out of the public copy: personal contact information. Names,
# e-mail addresses, phone numbers, ORCIDs, affiliations of named people and
# account ids of the people who registered a study or are named in it are
# kept in a private copy of the same layout (registries_private/), which is
# never published. Organisations (sponsors, funders) stay public.
#
# Sourced by publish.R and split_existing.R. split_private() takes a table of
# records and gives its public and private parts:
# - columns about people (by name, see is_private()) go to the private part;
# - answers to questions about people inside the JSON of all answers of an OSF
#   registration (responses_json, registered_meta_json) are set to null in the
#   public part, so the JSON keeps its keys, and kept in the private part;
# - e-mail addresses in all other text are replaced by "[e-mail address
#   removed]"; the private part keeps the text as it was.
# The private part has the id, the private columns and, for each public column
# that was changed, the original text in a column of the same name (NA where
# nothing was changed). Public and private together give the records as the
# source gave them.

email_pattern <- "[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}"
email_mask <- "[e-mail address removed]"

# Columns about people, by name; a new column whose name fits the pattern is
# private too, so the rule holds for templates and registries yet to come
private_named <- c("contact", "contacts", "contributors", "contributor_ids", "registered_by",
                   "copyright_holders", "custom_citation", "review_team", "uploader", "name",
                   "formal_collaborators", "author_authorization")
private_pattern <- paste0("(?i)(^|_)(contacts?|e_?mails?|phone|telephone|fax|orcids?|affiliations?|",
                          "investigators?|authors?|authorship|contributors?|collaborators|reviewers|",
                          "uploader|copyright_holders|principal_investigator)(_|$)")
# Columns whose names fit the pattern but that are about a study's methods,
# not about people (how a review will contact the authors of studies)
public_named <- c("procedures_to_contact_authors", "results_of_contacting_authors", "overlapping_authorships",
                  "sponsor", "funding", "funding_statement", "conflicts_of_interest",
                  "conflict_of_interest_statement")
# Questions about people in OSF templates, by their wording
private_question <- paste0("(?i)^\\s*(authors?|author\\(s\\)|names?|full names?|your name|contributors?|",
                           "investigators?|contact|e-?mail|corresponding author|other authors?|",
                           "affiliations?|orcid)\\b")

is_private <- function(columns) {
  (columns %in% private_named | grepl(private_pattern, columns, perl = TRUE)) &
    !columns %in% c(public_named, "id")
}

# The keys of the answers about people in each OSF template version (a data
# frame of template_id and key), from the table of questions
private_keys <- function(questions) {
  if (is.null(questions) || !nrow(questions)) return(data.frame(template_id = character(0), key = character(0)))
  q <- questions
  hit <- is_private(ifelse(is.na(q$column), "", q$column)) |
    grepl(private_question, ifelse(is.na(q$question), "", q$question), perl = TRUE)
  unique(q[hit, c("template_id", "key"), drop = FALSE])
}

# Sets the answers to `keys` in a JSON object of answers to null; keys such as
# 131-76 are matched by the part after the dash. Gives NA where nothing changed
null_answers <- function(json, keys) {
  x <- tryCatch(jsonlite::parse_json(json, simplifyVector = FALSE), error = \(e) NULL)
  if (!is.list(x) || is.null(names(x))) return(NA_character_)
  hit <- names(x)[names(x) %in% keys | sub("^[0-9]+-", "", names(x)) %in% keys]
  hit <- hit[!vapply(x[hit], \(v) is.null(v) || identical(v, "") || length(v) == 0, logical(1))]
  if (!length(hit)) return(NA_character_)
  for (k in hit) x[k] <- list(NULL)
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA))
}

# Masks the e-mail addresses in JSON text in its values, not in the text
# itself: an address right after an escape (\\n) would leave the escape broken
mask_json <- function(json) {
  x <- tryCatch(jsonlite::parse_json(json, simplifyVector = FALSE), error = \(e) NULL)
  if (is.null(x)) return(gsub(email_pattern, email_mask, json, perl = TRUE))
  mask <- \(v) if (is.list(v)) lapply(v, mask) else if (is.character(v)) gsub(email_pattern, email_mask, v, perl = TRUE) else v
  if (!is.null(names(x)) && length(x) == 0) return(json)
  as.character(jsonlite::toJSON(mask(x), auto_unbox = TRUE, null = "null", na = "null", digits = NA))
}

is_json_column <- function(columns) grepl("_json$", columns)

has_email <- function(v) {
  out <- rep(FALSE, length(v))
  at <- which(grepl("@", v, fixed = TRUE))
  out[at] <- grepl(email_pattern, v[at], perl = TRUE)
  out
}

split_private <- function(x, questions = NULL) {
  priv <- names(x)[is_private(names(x))]
  private <- x[, c("id", priv), drop = FALSE]
  public <- x[, setdiff(names(x), priv), drop = FALSE]
  original <- list()
  keep <- \(col, i) {
    if (is.null(original[[col]])) original[[col]] <<- rep(NA_character_, nrow(public))
    i <- i[is.na(original[[col]][i])] # the text as the source gave it, not as changed before
    original[[col]][i] <<- public[[col]][i]
  }
  # the answers about people in the JSON of all answers
  keys <- private_keys(questions)
  if (nrow(keys) && "template_id" %in% names(public)) {
    for (col in intersect(c("responses_json", "registered_meta_json"), names(public))) {
      for (t in intersect(unique(keys$template_id), public$template_id)) {
        i <- which(public$template_id %in% t & !is.na(public[[col]]))
        if (!length(i)) next
        new <- vapply(public[[col]][i], null_answers, character(1), keys = keys$key[keys$template_id == t],
                      USE.NAMES = FALSE)
        changed <- i[!is.na(new)]
        keep(col, changed)
        public[[col]][changed] <- new[!is.na(new)]
      }
    }
  }
  # e-mail addresses in the text that stays public
  for (col in names(public)[vapply(public, is.character, logical(1))]) {
    i <- which(has_email(public[[col]]))
    if (!length(i)) next
    keep(col, i)
    public[[col]][i] <- if (is_json_column(col)) vapply(public[[col]][i], mask_json, character(1), USE.NAMES = FALSE)
                         else gsub(email_pattern, email_mask, public[[col]][i], perl = TRUE)
  }
  left <- names(public)[vapply(public, \(v) is.character(v) && any(has_email(v)), logical(1))]
  if (length(left)) stop("e-mail addresses left in public columns: ", paste(left, collapse = ", "))
  # the JSON that was changed is still JSON
  for (col in intersect(names(original), names(public)[is_json_column(names(public))])) {
    i <- which(!is.na(original[[col]]))
    ok <- vapply(public[[col]][i], \(j) is.na(j) || jsonlite::validate(j), logical(1))
    if (!all(ok)) stop("JSON made invalid in ", col, " of ", paste(public$id[i[!ok]], collapse = ", "))
  }
  for (col in names(original)) private[[col]] <- original[[col]]
  # a private row for each record with something private
  some <- if (ncol(private) > 1) rowSums(!is.na(private[, -1, drop = FALSE])) > 0 else rep(FALSE, nrow(private))
  list(public = public, private = private[some, , drop = FALSE], masked = names(original))
}
