#!/bin/bash
# The Scienceverse Database website's code search, copied to the EOSC
# container, run on the EOSC computer eosc-small every 2 hours by
# snapshots-sitecode.timer (next to this script):
#
#   site_code.sh
#
# The website (scienceverse/scienceverse-database) is near GitHub Pages'
# limit of 1 GB, and half of it is the code search. Its nightly build puts the
# code search, packed, on the release "code-index" (code-index.tar.gz, and its
# checksum, uploaded last). This script takes a new one from there, checks it
# against the checksum, unpacks it, and puts its files in the public container
# metacheck, folder site-code/: the database chunks code.<tag>.sqlite3.NNN.png
# and the texts blocks-<tag>/<n>.zst first, then code.json, the description
# the website reads, with the full addresses of those files. The <tag> changes
# with every new index, so the new files never replace the old ones while a
# page reads them; the files of the index before stay, those of older ones are
# removed. Nothing here is personal: the code is what the studies shared.
#
# It has its own lock and does not wait for the registry updates
# (update.sh). Each run writes one line to $WORK/last_sitecode.txt and to
# status/sitecode_update.txt in the container.
set -u
WORK="$HOME/snapshots_work"
DIR="${SITE_CODE_DIR:-$WORK/site_code}"
# (SITE_CODE_REMOTE, SITE_CODE_URL, SITE_CODE_RELEASE and SITE_CODE_DIR are
# for a test: another folder of the container, another source, another
# working folder)
REMOTE="${SITE_CODE_REMOTE:-eosc-s3:metacheck/site-code}"
URL="${SITE_CODE_URL:-https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck/site-code}"
RELEASE="${SITE_CODE_RELEASE:-https://github.com/scienceverse/scienceverse-database/releases/download/code-index}"
LOG="$WORK/logs/sitecode-$(date -u +%Y-%m).log"
mkdir -p "$DIR" "$WORK/logs"
exec >>"$LOG" 2>&1
exec 8>"$DIR/lock"; flock -n 8 || { echo "$(date -u +%FT%TZ) another copy is running"; exit 0; }

say() { echo "$(date -u +%FT%TZ) $*"; }
finish() { # $1 = OK or FAILED, $2 = what happened
  say "$1: $2"
  printf '%s %s sitecode update: %s\n' "$(date -u +%FT%TZ)" "$1" "$2" > "$WORK/last_sitecode.txt"
  [ -n "${SITE_CODE_REMOTE:-}" ] || rclone copyto "$WORK/last_sitecode.txt" "eosc-s3:metacheck/status/sitecode_update.txt" || true
  rm -rf "$DIR/new" "$DIR/code-index.tar.gz"
  [ "$1" = OK ] && exit 0 || exit 1
}

# 1. Is there a new one? (the checksum of the packed file on the release)
curl -sfL --retry 3 -o "$DIR/release.sha256" "$RELEASE/code-index.tar.gz.sha256" ||
  finish FAILED "the checksum on the release code-index could not be read"
if cmp -s "$DIR/release.sha256" "$DIR/done.sha256"; then
  # nothing new; the status line keeps saying when the last copy was made
  printf '%s OK sitecode update: nothing new since %s\n' "$(date -u +%FT%TZ)" \
    "$(cat "$DIR/done_at.txt" 2>/dev/null || echo "?")" > "$WORK/last_sitecode.txt"
  [ -n "${SITE_CODE_REMOTE:-}" ] || rclone copyto "$WORK/last_sitecode.txt" "eosc-s3:metacheck/status/sitecode_update.txt" || true
  exit 0
fi
say "a new code search on the release; free disk: $(df -h --output=avail "$WORK/" | tail -1)"
[ "$(df --output=avail -k "$WORK/" | tail -1)" -gt 3000000 ] || finish FAILED "less than 3 GB of free disk"

# 2. Download and check it. A checksum that does not fit is a release being
# replaced at this moment (the packed file goes up before its checksum): the
# next run tries again.
curl -sfL --retry 3 -o "$DIR/code-index.tar.gz" "$RELEASE/code-index.tar.gz" ||
  finish FAILED "code-index.tar.gz could not be downloaded"
(cd "$DIR" && sha256sum -c --quiet release.sha256) ||
  finish FAILED "code-index.tar.gz does not have the checksum of the release (being replaced?); tried again at the next run"
rm -rf "$DIR/new" && mkdir -p "$DIR/new" &&
  tar -C "$DIR/new" -xzf "$DIR/code-index.tar.gz" || finish FAILED "code-index.tar.gz could not be unpacked"
CODE="$DIR/new/code"

# 3. Are its files complete? (every chunk code.json counts, and the blocks)
read -r TAG NCHUNK < <(python3 - "$CODE/code.json" <<'PY'
import json, math, sys
c = json.load(open(sys.argv[1]))
tag = c["urlPrefix"].rstrip(".").split("/")[-1].split(".")[1]
print(tag, math.ceil(c["databaseLengthBytes"] / c["serverChunkSize"]))
PY
) || finish FAILED "code.json could not be read"
for ((i = 0; i < NCHUNK; i++)); do
  [ -s "$CODE/$(printf 'code.%s.sqlite3.%03d.png' "$TAG" "$i")" ] || finish FAILED "chunk $i of $NCHUNK of index $TAG is missing"
done
NBLOCK=$(find "$CODE/blocks-$TAG" -name '*.zst' | wc -l)
[ "$NBLOCK" -gt 0 ] || finish FAILED "index $TAG has no blocks of texts"

# 4. Its files to the container, code.json last, with full addresses
OLD_TAG=$(curl -sf "$URL/code.json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["urlPrefix"].split("/")[-1].split(".")[1])' 2>/dev/null || echo none)
rclone copy "$CODE" "$REMOTE" --exclude code.json --checksum --transfers 16 &&
  rclone check "$CODE" "$REMOTE" --exclude code.json --one-way ||
  finish FAILED "the files of index $TAG could not be copied to the container"
python3 - "$CODE/code.json" "$URL" > "$DIR/code.json" <<'PY' || finish FAILED "code.json could not be written"
import json, sys
c = json.load(open(sys.argv[1]))
u = sys.argv[2].rstrip("/") + "/"
c["urlPrefix"] = u + c["urlPrefix"].split("/")[-1]
c["blocks"] = u + c["blocks"].rstrip("/").split("/")[-1] + "/"
json.dump(c, sys.stdout)
PY
# (no-cache: a browser asks for it again rather than keep an old one, as for
# the registrations' search database)
rclone copyto "$DIR/code.json" "$REMOTE/code.json" --header-upload "Cache-Control: no-cache" ||
  finish FAILED "code.json could not be copied to the container"
cp "$DIR/release.sha256" "$DIR/done.sha256"
date -u +%FT%TZ > "$DIR/done_at.txt"

# 5. The files of indexes older than the one before go
for t in $(rclone lsf "$REMOTE" --dirs-only | sed -n 's#^blocks-\(.*\)/$#\1#p'); do
  [ "$t" = "$TAG" ] || [ "$t" = "$OLD_TAG" ] && continue
  say "removing index $t"
  rclone purge "$REMOTE/blocks-$t" || say "blocks-$t could not be removed"
  rclone delete "$REMOTE" --include "code.$t.sqlite3.*" --max-depth 1 || say "the chunks of $t could not be removed"
done

finish OK "index $TAG: $NCHUNK chunks, $NBLOCK blocks of texts, $(python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(c["files"], "code files,", c["texts"], "texts")' "$CODE/code.json")"
