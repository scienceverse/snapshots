#!/bin/bash
# Update of one source of the registry snapshots, run on the EOSC computer
# eosc-small by systemd timers (see the .timer files next to this script):
#
#   update.sh ctgov | ictrp | ictrp-check | osf | prospero | databases | aspredicted
#
# ictrp-check (every three months) is the ictrp update with one step before
# it: every trial of the registries taken from ICTRP is exported again and
# compared with the table (metacheck's ictrp_snapshot.R check), because a
# trial that changes after its registration is not found by the weekly
# update. That download takes many hours and runs before this script waits
# for its turn, so the other updates go on meanwhile.
#
# aspredicted: its tables were built once on another computer (metacheck's
# data-raw/aspredicted_snapshot.R build, which read some 60,000 PDF files) and
# copied to $DATA/aspredicted/. Every day (snapshots-aspredicted.timer) the
# script's update step adds the preregistrations AsPredicted added to its
# backup at the Internet Archive since then, read from their PDF files. It does
# not use ResearchBox's API (ASPREDICTED_API is not set: ResearchBox blocks its
# key easily, and refused it from this computer). When the tables did not
# change, nothing is published.
#
# Downloads what is new, builds the source's table, publishes it with
# registries/publish.R into a copy of what is online, checks the files, and
# uploads them to the four places that hold the snapshots:
#   public:  GitHub scienceverse/snapshots, branch data   and  EOSC container metacheck
#   private: GitHub scienceverse/snapshots-private, main  and  EOSC container metacheck-private
# A registry update then rebuilds the search database of every registry
# (search_db.R) in the EOSC container's folder search/.
# Personal contact information goes to the private places only. A failed step
# stops the update; nothing is uploaded before every check has passed, and a
# run started again goes on where the stored downloads end. One update runs at
# a time; a second one waits for it.
set -u
SOURCE="${1:?which source: ctgov, ictrp, ictrp-check, osf, prospero, databases or aspredicted}"
case "$SOURCE" in ctgov|ictrp|ictrp-check|osf|prospero|databases|aspredicted) ;; *) echo "unknown source $SOURCE"; exit 2 ;; esac
WORK="$HOME/snapshots_work"
CODE="$WORK/snapshots"            # snapshots main: publish.R, private.R, these scripts
PUBLIC="$WORK/public"             # snapshots data: registries/ (git, shallow)
PRIVATE="$WORK/private"           # snapshots-private main: registries_private/ (git)
METACHECK="$HOME/metacheck"       # metacheck dev: the download scripts
# the databases update may use a copy of its own, while the functions it needs
# are on a branch not yet in dev (the copy follows that branch with git pull)
if [ "$SOURCE" = databases ] && [ -d "$HOME/metacheck-databases" ]; then METACHECK="$HOME/metacheck-databases"; fi
REMOTE="eosc-s3:metacheck"
REMOTE_PRIVATE="eosc-s3:metacheck-private"
EOSC_URL="https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck"
GITHUB_RAW="https://raw.githubusercontent.com/scienceverse/snapshots"
DAY="$(date -u +%F)"
DATA="$WORK/data"   # every source adds to its stored downloads
LOG="$WORK/logs/$SOURCE-$(date -u +%Y-%m).log"
mkdir -p "$DATA" "$WORK/logs"
exec >>"$LOG" 2>&1
# WHO agreed to one request at a time: the two ICTRP downloads (the weekly one
# and the check) each hold this file while they ask the portal
WHO_LOCK="$WORK/who.lock"

say() { echo "$(date -u +%FT%TZ) $*"; }
finish() { # $1 = OK or FAILED, $2 = what happened
  say "$1: $2"
  printf '%s %s %s update: %s\n' "$(date -u +%FT%TZ)" "$1" "$SOURCE" "$2" > "$WORK/last_$SOURCE.txt"
  rclone copyto "$WORK/last_$SOURCE.txt" "$REMOTE/status/${SOURCE}_update.txt" || true
  [ "$1" = OK ] && exit 0 || exit 1
}
step() { say "start: $1"; shift; "$@" || finish FAILED "step failed: $*"; }

# A repository folder made equal to its branch on GitHub, with only the last
# commit kept (the data are large and their history is on GitHub)
fresh_copy() { # $1 = folder, $2 = branch
  git -C "$1" fetch --depth 1 origin "$2" &&
    git -C "$1" reset -q --hard FETCH_HEAD &&
    git -C "$1" clean -qfdx &&
    git -C "$1" reflog expire --expire=now --all &&
    git -C "$1" gc -q --prune=now
}

# Commit and push what changed in a repository folder, in commits of at most
# about 1 GB (GitHub refuses a push over 2 GB); the index files come last
commit_in_parts() { # $1 = folder, $2 = branch, $3 = message
  local dir="$1" branch="$2" msg="$3" part=1 size=0 f s
  git -C "$dir" add -A
  git -C "$dir" diff --cached --quiet && { say "nothing changed in $dir"; return 0; }
  local files; files="$(git -C "$dir" diff --cached --name-only --no-renames --diff-filter=AM | grep -v -e 'manifest\.json$' -e 'fields\.tsv$')"
  git -C "$dir" reset -q
  local batch=()
  push_batch() {
    [ ${#batch[@]} -eq 0 ] && return 0
    git -C "$dir" add -- "${batch[@]}" &&
      git -C "$dir" commit -q -m "$msg (part $part)" &&
      git -C "$dir" push -q origin "HEAD:$branch" || return 1
    say "pushed part $part (${#batch[@]} files, $((size / 1048576)) MB) to $branch"
    part=$((part + 1)); size=0; batch=()
  }
  for f in $files; do
    s=$(stat -c %s "$dir/$f")
    if [ $((size + s)) -gt 1000000000 ]; then push_batch || return 1; fi
    batch+=("$f"); size=$((size + s))
  done
  push_batch || return 1
  # deletions, the field list and the index files
  git -C "$dir" add -A &&
    { git -C "$dir" diff --cached --quiet || { git -C "$dir" commit -q -m "$msg" && git -C "$dir" push -q origin "HEAD:$branch"; }; } || return 1
  say "pushed the index of $branch"
}

# Upload a folder to an EOSC container: data files, comparison, index file,
# then removal of files no longer listed
to_eosc() { # $1 = local folder, $2 = remote folder
  rclone copy "$1" "$2" --exclude manifest.json --exclude '.git/**' --checksum --transfers 8 &&
    rclone check "$1" "$2" --exclude manifest.json --exclude '.git/**' --one-way &&
    rclone copyto "$1/manifest.json" "$2/manifest.json" &&
    rclone sync "$1" "$2" --exclude '.git/**' --checksum
}

# Run an upload to the EOSC again while the storage refuses our keys: twice
# (2026-12-21 and 2026-12-23) it answered "403 SignatureDoesNotMatch" to every
# request with the keys for 2 to 5 hours, and then accepted them again. A
# failure while the keys are accepted is not tried again. Every 30 minutes, for
# at most 6 hours (EOSC_RETRY_WAIT seconds, EOSC_RETRY_TRIES times).
eosc_keys_work() { rclone lsd "${REMOTE%%:*}:" >/dev/null 2>&1; }
eosc_retry() {
  local try=0 tries="${EOSC_RETRY_TRIES:-12}" wait="${EOSC_RETRY_WAIT:-1800}"
  until "$@"; do
    eosc_keys_work && return 1
    try=$((try + 1))
    [ "$try" -le "$tries" ] || return 1
    say "the EOSC storage refuses the keys; trying again in $((wait / 60)) minutes ($try of $tries)"
    sleep "$wait"
  done
}

# The check of every ICTRP trial: its exports and its comparison stay in
# data/ictrp/check/ and change nothing else, so it runs before the turn of this
# update; a check that was stopped goes on where it was. The table step below
# takes its exports.
if [ "$SOURCE" = ictrp-check ]; then
  say "check of every ICTRP trial begins"
  # metacheck's newest code, unless another update is using the folder now
  flock -n "$WORK/lock" git -C "$METACHECK" pull -q --ff-only || say "metacheck's code was not updated; the copy that is here is used"
  ( cd "$METACHECK" && METACHECK_SNAPSHOT_DIR="$DATA" flock "$WHO_LOCK" Rscript data-raw/ictrp_snapshot.R check ) ||
    finish FAILED "step failed: check of every ICTRP trial"
  SOURCE=ictrp
fi
exec 9>"$WORK/lock"; flock -w 43200 9 || finish FAILED "waited 12 hours for another update"

export METACHECK_SNAPSHOT_DIR="$DATA" SNAPSHOTS_OUT_DIR="$PUBLIC" SNAPSHOTS_PRIVATE_DIR="$PRIVATE" \
  SNAPSHOTS_SOURCES="$SOURCE" METACHECK_PATH="$METACHECK"
unset OSF_PAT GITHUB_PAT
free_kb() { df --output=avail -k "$WORK/" | tail -1; }
say "update of $SOURCE begins; free disk: $(df -h --output=avail "$WORK/" | tail -1)"
[ "$(free_kb)" -gt 2000000 ] || finish FAILED "less than 2 GB of free disk"

# 0. the code
step "code of the snapshots" git -C "$CODE" pull -q --ff-only
git -C "$METACHECK" pull -q --ff-only || say "metacheck's code could not be updated; the copy that is here is used"
cd "$METACHECK" || finish FAILED "no metacheck folder"
CHECKS="$CODE/registries/eosc/checks.R"

# The databases other than the registries (databases/publish.R: FLoRA): a new
# version from the source when there is one, then the public places only (they
# hold no personal information). Uploads and checks run also without a new
# version, so a place that missed the last upload gets it now.
if [ "$SOURCE" = databases ]; then
  step "copy of the public files" fresh_copy "$PUBLIC" data
  step "databases" Rscript "$CODE/databases/publish.R"
  SUMMARY="$(cat "$DATA/summary_databases.txt" 2>/dev/null)"
  step "public files to GitHub" commit_in_parts "$PUBLIC" data "Data: databases update of $DAY ($SUMMARY)"
  COMMIT="$(git -C "$PUBLIC" rev-parse HEAD)"
  step "public files to the EOSC" eosc_retry to_eosc "$PUBLIC/databases" "$REMOTE/databases"
  step "files at the EOSC" Rscript "$CODE/databases/publish.R" online "$EOSC_URL"
  step "files at GitHub" Rscript "$CODE/databases/publish.R" online "$GITHUB_RAW/$COMMIT"
  fresh_copy "$PUBLIC" data || true
  finish OK "$SUMMARY"
fi

# 1. the download and the table; SNAPSHOTS_PUBLISH_ONLY=1 skips both and
# publishes the table that is there (built elsewhere, or after a failed upload)
if [ "${SNAPSHOTS_PUBLISH_ONLY:-}" = 1 ]; then
  say "download and table skipped (SNAPSHOTS_PUBLISH_ONLY=1)"
else
case "$SOURCE" in
  ctgov)
    # the studies changed since the last download; every half year all studies
    # (ctgov_snapshot.R auto; the download before goes to ctgov/previous)
    step "download" Rscript data-raw/ctgov_snapshot.R auto
    step "check of the download" Rscript "$CHECKS" ctgov fetch
    if [ ! -f "$DATA/ctgov/ctgov.parquet" ] || [ -n "$(find "$DATA/ctgov/raw" "$DATA/ctgov/updates" -newer "$DATA/ctgov/ctgov.parquet" -name 'page_*' 2>/dev/null | head -1)" ]; then
      step "table" Rscript data-raw/ctgov_snapshot.R build
    fi ;;
  ictrp)
    # new trials, by date of registration; not while the check asks the portal
    if flock -n "$WHO_LOCK" true; then
      step "download of the last 90 days" flock "$WHO_LOCK" Rscript data-raw/ictrp_snapshot.R update
      step "download of days not covered" flock "$WHO_LOCK" Rscript data-raw/ictrp_snapshot.R gaps
    else
      say "the check of every ICTRP trial is downloading; no download of new trials in this update"
    fi
    # the table takes the exports of a finished check, unless more trials
    # changed than ICTRP_CHECK_MAX_CHANGED allows (default 0.2): then they wait
    # for a run with ICTRP_CHECK_ACCEPT=1. The check's report (numbers only)
    # is put online.
    step "table" env ICTRP_PARQUET_ONLY=1 Rscript data-raw/ictrp_snapshot.R build
    REPORT="$(ls -d "$DATA"/ictrp/check/*/ 2>/dev/null | tail -1)report.txt"
    [ -f "$REPORT" ] && { rclone copyto "$REPORT" "$REMOTE/status/ictrp_check_report.txt" || true; }
    grep -l '^held' "$DATA"/ictrp/check/*/status.txt 2>/dev/null | while read -r f; do
      [ -f "$(dirname "$f")/taken.txt" ] || say "ICTRP check $(basename "$(dirname "$f")") waits: $(head -1 "$f")"
    done ;;
  osf)
    step "download of new registrations" Rscript data-raw/osf_snapshot.R update
    step "templates" Rscript data-raw/osf_snapshot.R templates
    step "long contributor lists" Rscript data-raw/osf_snapshot.R contributors
    step "table" Rscript data-raw/osf_snapshot.R build ;;
  prospero)
    # new reviews only: a review already stored is not fetched again for a new version
    step "list of reviews" Rscript data-raw/prospero_snapshot.R list
    step "download of new reviews" Rscript data-raw/prospero_snapshot.R fetch
    # the build keeps its rows per folder of downloads (build_parts) and builds
    # only the folders with new records, or all when the reading code changed;
    # prospero.parquet only: prospero.rds and prospero.tsv.gz need the memory of
    # the whole table twice (8 GB) and nothing here reads them
    step "table" env METACHECK_BUILD_CORES=2 PROSPERO_PARQUET_ONLY=1 Rscript data-raw/prospero_snapshot.R build ;;
  aspredicted)
    # built once on another computer, then added to each day (see the top of
    # this file); nothing new, nothing published
    [ -f "$DATA/aspredicted/aspredicted.parquet" ] || finish FAILED "no table in $DATA/aspredicted"
    [ -f "$DATA/aspredicted/private/aspredicted_private.parquet" ] || finish FAILED "no private table in $DATA/aspredicted/private"
    BEFORE="$(stat -c %Y "$DATA/aspredicted/aspredicted.parquet")"
    # (at most 600 PDFs a day, about 2 hours, while the other updates wait;
    # the PDFs left are looked at the next day)
    step "new preregistrations" env -u ASPREDICTED_API -u RESEARCHBOX_API_KEY ASPREDICTED_DOWNLOADS=600 Rscript data-raw/aspredicted_snapshot.R update
    if [ "$(stat -c %Y "$DATA/aspredicted/aspredicted.parquet")" = "$BEFORE" ]; then
      finish OK "no new preregistrations ($(cat "$DATA/aspredicted/update/last.txt" 2>/dev/null))"
    fi
    say "$(cat "$DATA/aspredicted/update/last.txt")" ;;
esac
fi

# 2. what is online now, then the new files next to it
step "copy of the public files" fresh_copy "$PUBLIC" data
step "copy of the private files" fresh_copy "$PRIVATE" main
cp "$PUBLIC/registries/manifest.json" "$DATA/manifest_before.json" || finish FAILED "no public index file"
# without the private index file the other registries' private files would be dropped
[ -f "$PRIVATE/registries_private/manifest.json" ] || finish FAILED "no private index file"
step "files" Rscript "$CODE/registries/publish.R"
step "check of the files" Rscript "$CHECKS" "$SOURCE" files
SUMMARY="$(cat "$DATA/summary_$SOURCE.txt" 2>/dev/null)"

# 3. upload: GitHub, then the EOSC; private first, then public. Both GitHub
# uploads come first, so that the public copy metacheck reads does not wait for
# the EOSC when that refuses our keys
step "private files to GitHub" commit_in_parts "$PRIVATE" main "Private part: $SOURCE update of $DAY"
step "public files to GitHub" commit_in_parts "$PUBLIC" data "Data: $SOURCE update of $DAY ($SUMMARY)"
COMMIT="$(git -C "$PUBLIC" rev-parse HEAD)"
step "private files to the EOSC" eosc_retry to_eosc "$PRIVATE/registries_private" "$REMOTE_PRIVATE/registries_private"
step "public files to the EOSC" eosc_retry to_eosc "$PUBLIC/registries" "$REMOTE/registries"

# 4. both public addresses give the new records (GitHub by commit, which is not cached)
step "lookups at the EOSC" Rscript "$CHECKS" "$SOURCE" online "$EOSC_URL"
step "lookups at GitHub" Rscript "$CHECKS" "$SOURCE" online "$GITHUB_RAW/$COMMIT"

# 5. the search database of every registry's public records (search_db.R),
# which the Scienceverse Database website searches in the browser, to the
# EOSC container's folder search/: the chunks of the new database, then its
# description (asked of the server each time), then the old chunks removed.
# The published files are already online: a failure here is reported with the
# update, which does not count as failed for it.
SEARCH="$WORK/search"
search_db() {
  SQLITE_TMPDIR="$WORK" Rscript "$CODE/registries/search_db.R" "$PUBLIC/registries" "$SEARCH" &&
    eosc_retry search_db_upload
}
search_db_upload() {
  rclone copy "$SEARCH" "$REMOTE/search" --exclude registrations.json --transfers 8 &&
    rclone copyto "$SEARCH/registrations.json" "$REMOTE/search/registrations.json" --header-upload "Cache-Control: no-cache" &&
    rclone sync "$SEARCH" "$REMOTE/search" --exclude registrations.json &&
    # the first chunk the description names is online and is an SQLite database
    curl -sf -r 0-15 "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["urlPrefix"] + "000.png")' "$SEARCH/registrations.json")" |
      grep -q "SQLite format 3"
}
SEARCH_NOTE=""
say "start: search database"
search_db || { say "WARNING: the search database was not updated"; SEARCH_NOTE="; WARNING: the search database was not updated"; }

# 6. tidy up: the history the pushes left here
fresh_copy "$PUBLIC" data || true
fresh_copy "$PRIVATE" main || true
WARN="$SEARCH_NOTE"
[ "$(free_kb)" -gt 5000000 ] || WARN="$WARN; WARNING: less than 5 GB of free disk"
finish OK "$SUMMARY; free disk: $(df -h --output=avail "$WORK/" | tail -1 | tr -d ' ')$WARN"
