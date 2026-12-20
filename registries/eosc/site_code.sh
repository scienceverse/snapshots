#!/bin/bash
# The Scienceverse Database website's code search and variables, copied to the
# EOSC container, run on the EOSC computer eosc-small every 2 hours by
# snapshots-sitecode.timer (next to this script):
#
#   site_code.sh
#
# The website (scienceverse/scienceverse-database) is near GitHub Pages'
# limit of 1 GB; its code search and its variables are most of it. Its nightly
# build puts them, packed, on the release "code-index" (code-index.tar.gz and
# vars-index.tar, each with its checksum, uploaded after it). This script
# takes a new one from there, checks it against its checksum, unpacks it, and
# puts its files in the public container metacheck:
#
#   site-code/  the database chunks code.<tag>.sqlite3.NNN.png and the texts
#               blocks-<tag>/<n>.zst, then code.json
#   site-vars/  vars.<tag>.json.gz and vars_stats.<tag>.json.gz, stored
#               compressed and sent with "Content-Encoding: gzip", so that a
#               browser unpacks them itself; then vars.json
#
# code.json and vars.json are the descriptions the website reads, with the
# full addresses of those files, written last. The <tag> changes with every
# new index, so the new files never replace the old ones while a page reads
# them; the files of the index before stay, those of older ones are removed.
# Nothing here is personal: the code is what the studies shared, the
# variables their names, labels and statistics.
#
# It has its own lock and does not wait for the registry updates
# (update.sh). Each run writes one line to $WORK/last_sitecode.txt and to
# status/sitecode_update.txt in the container.
set -u
WORK="$HOME/snapshots_work"
DIR="${SITE_CODE_DIR:-$WORK/site_code}"
# (SITE_CODE_REMOTE, SITE_CODE_URL, SITE_CODE_RELEASE and SITE_CODE_DIR are
# for a test: another folder of the container, which then gets site-code/
# and site-vars/ and no status line, another source, another working folder)
REMOTE="${SITE_CODE_REMOTE:-eosc-s3:metacheck}"
URL="${SITE_CODE_URL:-https://s3.eu-1.iaas.open-science-cloud.ec.europa.eu/metacheck}"
RELEASE="${SITE_CODE_RELEASE:-https://github.com/scienceverse/scienceverse-database/releases/download/code-index}"
LOG="$WORK/logs/sitecode-$(date -u +%Y-%m).log"
mkdir -p "$DIR" "$WORK/logs"
exec >>"$LOG" 2>&1
exec 8>"$DIR/lock"; flock -n 8 || { echo "$(date -u +%FT%TZ) another copy is running"; exit 0; }

say() { echo "$(date -u +%FT%TZ) $*"; }
status() { # $1 = the line
  printf '%s %s\n' "$(date -u +%FT%TZ)" "$1" > "$WORK/last_sitecode.txt"
  [ -n "${SITE_CODE_REMOTE:-}" ] || rclone copyto "$WORK/last_sitecode.txt" "eosc-s3:metacheck/status/sitecode_update.txt" || true
}
# the tag of the index whose description is in the container now ("none")
tag_online() { # $1 = folder, $2 = description, $3 = its field with a file
  curl -sf "$URL/$1/$2" | python3 -c "import json,sys; print(json.load(sys.stdin)[sys.argv[1]].split('/')[-1].split('.')[1])" "$3" 2>/dev/null || echo none
}

# One packed file: new? download, check, unpack into $DIR/new/<name>, then
# copy_<name>. Sets DONE (what was done) or FAIL (what went wrong).
FAIL="" DONE=""
take() { # $1 = name (code or vars), $2 = file on the release
  local name="$1" file="$2"
  curl -sfL --retry 3 -o "$DIR/$name.sha256" "$RELEASE/$file.sha256" || {
    FAIL+="$name: the checksum on the release code-index could not be read; "; return; }
  if cmp -s "$DIR/$name.sha256" "$DIR/done_$name.sha256"; then
    DONE+="$name: nothing new since $(cat "$DIR/done_${name}_at.txt" 2>/dev/null || echo "?"); "; return
  fi
  say "$name: a new one on the release; free disk: $(df -h --output=avail "$WORK/" | tail -1)"
  [ "$(df --output=avail -k "$WORK/" | tail -1)" -gt 3000000 ] || { FAIL+="$name: less than 3 GB of free disk; "; return; }
  # a checksum that does not fit is a release being replaced at this moment
  # (the packed file goes up before its checksum): the next run tries again
  rm -rf "$DIR/new" "$DIR/$file"
  curl -sfL --retry 3 -o "$DIR/$file" "$RELEASE/$file" || { FAIL+="$name: $file could not be downloaded; "; return; }
  (cd "$DIR" && sed "s/ .*$/  $file/" "$name.sha256" | sha256sum -c --quiet -) || {
    FAIL+="$name: $file does not have the checksum of the release (being replaced?), tried again at the next run; "; rm -f "$DIR/$file"; return; }
  mkdir -p "$DIR/new" && tar -C "$DIR/new" -xf "$DIR/$file" || { FAIL+="$name: $file could not be unpacked; "; rm -rf "$DIR/new" "$DIR/$file"; return; }
  rm -f "$DIR/$file"
  if "copy_$name"; then
    cp "$DIR/$name.sha256" "$DIR/done_$name.sha256"
    date -u +%FT%TZ > "$DIR/done_${name}_at.txt"
  fi
  rm -rf "$DIR/new"
}

# old indexes: every tag of the folder but $2 (new) and $3 (the one before).
# When the new tag is the one already there (the build packs the same index
# again every night), nothing is removed: the one before it stays.
remove_old() { # $1 = folder, $2, $3 = the tags kept, then the tags found
  local folder="$1" keep1="$2" keep2="$3"; shift 3
  [ "$keep1" = "$keep2" ] && return
  for t in "$@"; do
    [ "$t" = "$keep1" ] || [ "$t" = "$keep2" ] && continue
    say "$folder: removing index $t"
    if [ "$folder" = site-code ]; then
      rclone purge "$REMOTE/site-code/blocks-$t" || say "blocks-$t could not be removed"
      rclone delete "$REMOTE/site-code" --include "code.$t.sqlite3.*" --max-depth 1 || say "the chunks of $t could not be removed"
    else
      rclone delete "$REMOTE/site-vars" --include "vars.$t.json.gz" --include "vars_stats.$t.json.gz" --max-depth 1 || say "the files of $t could not be removed"
    fi
  done
}

# The code search: are its files complete (every chunk code.json counts, and
# the blocks)? Then its files to the container, code.json last.
copy_code() {
  local c="$DIR/new/code" tag nchunk nblock old
  read -r tag nchunk < <(python3 - "$c/code.json" <<'PY'
import json, math, sys
c = json.load(open(sys.argv[1]))
tag = c["urlPrefix"].rstrip(".").split("/")[-1].split(".")[1]
print(tag, math.ceil(c["databaseLengthBytes"] / c["serverChunkSize"]))
PY
  ) || { FAIL+="code: code.json could not be read; "; return 1; }
  for ((i = 0; i < nchunk; i++)); do
    [ -s "$c/$(printf 'code.%s.sqlite3.%03d.png' "$tag" "$i")" ] || { FAIL+="code: chunk $i of $nchunk of index $tag is missing; "; return 1; }
  done
  nblock=$(find "$c/blocks-$tag" -name '*.zst' | wc -l)
  [ "$nblock" -gt 0 ] || { FAIL+="code: index $tag has no blocks of texts; "; return 1; }
  old=$(tag_online site-code code.json urlPrefix)
  rclone copy "$c" "$REMOTE/site-code" --exclude code.json --checksum --transfers 16 &&
    rclone check "$c" "$REMOTE/site-code" --exclude code.json --one-way ||
    { FAIL+="code: the files of index $tag could not be copied to the container; "; return 1; }
  python3 - "$c/code.json" "$URL/site-code" > "$DIR/code.json" <<'PY' || { FAIL+="code: code.json could not be written; "; return 1; }
import json, sys
c = json.load(open(sys.argv[1]))
u = sys.argv[2].rstrip("/") + "/"
c["urlPrefix"] = u + c["urlPrefix"].split("/")[-1]
c["blocks"] = u + c["blocks"].rstrip("/").split("/")[-1] + "/"
json.dump(c, sys.stdout)
PY
  # (no-cache: a browser asks for it again rather than keep an old one, as
  # for the registrations' search database)
  rclone copyto "$DIR/code.json" "$REMOTE/site-code/code.json" --header-upload "Cache-Control: no-cache" ||
    { FAIL+="code: code.json could not be copied to the container; "; return 1; }
  remove_old site-code "$tag" "$old" $(rclone lsf "$REMOTE/site-code" --dirs-only | sed -n 's#^blocks-\(.*\)/$#\1#p')
  DONE+="code: index $tag, $nchunk chunks, $nblock blocks of texts, $(python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(c["files"], "code files,", c["texts"], "texts")' "$c/code.json"); "
}

# The variables: are both files there and whole? Then to the container,
# compressed, sent with "Content-Encoding: gzip"; vars.json last.
copy_vars() {
  local v="$DIR/new/vars" tag old f
  read -r tag f < <(python3 - "$v/vars.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
tag = d["vars"].split(".")[1]
assert d["stats"] == f"vars_stats.{tag}.json.gz", "vars and stats of different indexes"
print(tag, d["vars"])
PY
  ) || { FAIL+="vars: vars.json could not be read; "; return 1; }
  for f in "vars.$tag.json.gz" "vars_stats.$tag.json.gz"; do
    gzip -t "$v/$f" 2>/dev/null || { FAIL+="vars: $f is missing or damaged; "; return 1; }
  done
  old=$(tag_online site-vars vars.json vars)
  # (rclone does not check the content of a file sent as gzip-encoded, so the
  # sizes are compared afterwards with what the container answers)
  rclone copy "$v" "$REMOTE/site-vars" --exclude vars.json --transfers 4 \
    --header-upload "Content-Encoding: gzip" --header-upload "Content-Type: application/json" ||
    { FAIL+="vars: the files of index $tag could not be copied to the container; "; return 1; }
  for f in "vars.$tag.json.gz" "vars_stats.$tag.json.gz"; do
    local here there
    here=$(stat -c %s "$v/$f")
    there=$(curl -sfI "$URL/site-vars/$f" | tr -d '\r' | awk 'tolower($1) == "content-length:" {print $2}')
    [ "$here" = "$there" ] || { FAIL+="vars: $f has $there bytes in the container, not $here; "; return 1; }
  done
  python3 - "$v/vars.json" "$URL/site-vars" > "$DIR/vars.json" <<'PY' || { FAIL+="vars: vars.json could not be written; "; return 1; }
import json, sys
d = json.load(open(sys.argv[1]))
u = sys.argv[2].rstrip("/") + "/"
json.dump({k: u + v for k, v in d.items()}, sys.stdout)
PY
  rclone copyto "$DIR/vars.json" "$REMOTE/site-vars/vars.json" --header-upload "Cache-Control: no-cache" \
    --header-upload "Content-Type: application/json" ||
    { FAIL+="vars: vars.json could not be copied to the container; "; return 1; }
  remove_old site-vars "$tag" "$old" $(rclone lsf "$REMOTE/site-vars" --files-only | sed -n 's#^vars\.\([^.]*\)\.json\.gz$#\1#p')
  DONE+="vars: index $tag, $(du -h "$v/vars.$tag.json.gz" | cut -f1) and $(du -h "$v/vars_stats.$tag.json.gz" | cut -f1) compressed; "
}

take code code-index.tar.gz
take vars vars-index.tar
if [ -n "$FAIL" ]; then
  say "FAILED: $FAIL$DONE"
  status "FAILED sitecode update: ${FAIL%; }${DONE:+; ${DONE%; }}"
  exit 1
fi
say "OK: ${DONE%; }"
status "OK sitecode update: ${DONE%; }"
