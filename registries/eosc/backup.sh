#!/bin/bash
# Weekly copy of what only the EOSC computer eosc-small holds to pCloud, run
# by snapshots-backup.timer (next to this script):
#
#   backup.sh
#
# The published snapshots are in four places (GitHub and the EOSC containers),
# but the stored downloads they are built from are only on this computer:
# PROSPERO's records of reviews that PROSPERO no longer lists, every OSF and
# ICTRP download, the AsPredicted tables. This script packs each source's
# folder of $WORK/data, and the private tables ($WORK/private without its git
# store, which is on GitHub), into one tar file each, and copies these to the
# pCloud folder backups/eosc-small/ (rclone remote "pcloud", the folder
# Applications/metacheck of the pCloud account):
#
#   current/<name>.tar         the newest copy of each folder
#   current/<name>.tar.sha256  its checksum
#   current/kuma/              Uptime Kuma's database, as kuma_backup.sh
#                              copies it each night to the EOSC container
#   old/<day>/<name>.tar       a copy that a newer one replaced on that day;
#                              kept for 5 weeks
#
# The tar files are made with their files in a fixed order, so a folder that
# did not change gives the same file, which is not sent again (rclone
# compares the checksums). The folders are packed while the registry updates
# wait (the lock of update.sh), so each copy shows one moment; the upload runs
# after the lock is given back. The downloads of the three-monthly ICTRP
# check do not take that lock, so a copy made during one may hold part of it;
# the next week's copy is whole again.
#
# To restore a folder: rclone copy pcloud:backups/eosc-small/current/<name>.tar .
# then tar -xf <name>.tar -C ~/snapshots_work/data (or -C ~/snapshots_work
# for private.tar). Each run writes one line to $WORK/last_backup.txt and to
# status/backup_update.txt in the container metacheck (no file names or
# contents, only counts and sizes).
set -u
WORK="$HOME/snapshots_work"
DATA="$WORK/data"
DIR="${BACKUP_DIR:-$WORK/backup}"
# (BACKUP_REMOTE and BACKUP_DIR are for a test: another pCloud folder, which
# then gets no status line, and another working folder)
REMOTE="${BACKUP_REMOTE:-pcloud:backups/eosc-small}"
KEEP_DAYS=35
DAY="$(date -u +%F)"
LOG="$WORK/logs/backup-$(date -u +%Y-%m).log"
mkdir -p "$DIR" "$WORK/logs"
exec >>"$LOG" 2>&1
exec 8>"$DIR/lock"; flock -n 8 || { echo "$(date -u +%FT%TZ) another copy is running"; exit 0; }

say() { echo "$(date -u +%FT%TZ) $*"; }
status() { # $1 = the line
  printf '%s %s\n' "$(date -u +%FT%TZ)" "$1" > "$WORK/last_backup.txt"
  [ -n "${BACKUP_REMOTE:-}" ] || rclone copyto "$WORK/last_backup.txt" "eosc-s3:metacheck/status/backup_update.txt" || true
}
fail() { say "FAILED: $1"; status "FAILED backup: $1"; exit 1; }

# the folders: each source in data/, and the private tables
NAMES=()
for d in "$DATA"/*/; do NAMES+=("$(basename "$d")"); done
NAMES+=(private)
[ "${#NAMES[@]}" -gt 1 ] || fail "no folders in $DATA"

# room for the tar files: the size of the folders and 10 GB more
need=$(du -sk "$DATA" "$WORK/private" --exclude=.git | awk '{s += $1} END {print s + 10000000}')
free=$(df --output=avail -k "$DIR/" | tail -1)
[ "$free" -gt "$need" ] || fail "less free disk ($((free / 1000000)) GB) than the copies need ($((need / 1000000)) GB)"

# pack, while the updates wait (at most 12 hours, as update.sh waits)
say "waiting for the updates' lock"
exec 9>"$WORK/lock"; flock -w 43200 9 || fail "waited 12 hours for an update to end"
say "packing ${#NAMES[@]} folders"
rm -f "$DIR"/*.tar "$DIR"/*.tar.sha256
for n in "${NAMES[@]}"; do
  if [ "$n" = private ]; then base="$WORK"; else base="$DATA"; fi
  tar --sort=name --format=gnu --exclude=.git --exclude=lock -C "$base" -cf "$DIR/$n.tar" "$n" ||
    { exec 9>&-; fail "$n could not be packed"; }
  (cd "$DIR" && sha256sum "$n.tar" > "$n.tar.sha256")
done
exec 9>&-
say "packed: $(du -ch "$DIR"/*.tar | tail -1 | cut -f1); the updates may run again"

# send what changed; a replaced copy goes to old/<day>/
before=$(rclone lsf "$REMOTE/current" --files-only --format "hp" --hash sha256 2>/dev/null | sort)
rclone copy "$DIR" "$REMOTE/current" --include "*.tar" --include "*.tar.sha256" --checksum \
  --backup-dir "$REMOTE/old/$DAY" --transfers 4 || fail "the copies could not be sent to pCloud"
rclone check "$DIR" "$REMOTE/current" --include "*.tar" --one-way --checksum ||
  fail "the copies on pCloud differ from the ones made here"
after=$(rclone lsf "$REMOTE/current" --files-only --format "hp" --hash sha256 | sort)
changed=$(comm -13 <(echo "$before") <(echo "$after") | grep -c '\.tar$' || true)

# Uptime Kuma's database, from its nightly copy in the EOSC container
rclone copy eosc-s3:kuma-backup-eosc-small "$REMOTE/current/kuma" --backup-dir "$REMOTE/old/$DAY/kuma" ||
  say "Uptime Kuma's database could not be copied (the rest is done)"

# copies replaced more than KEEP_DAYS days ago
cutoff=$(date -u -d "-$KEEP_DAYS days" +%F)
for d in $(rclone lsf "$REMOTE/old" --dirs-only 2>/dev/null | tr -d /); do
  [[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && [[ "$d" < "$cutoff" ]] || continue
  say "removing the copies replaced on $d"
  rclone purge "$REMOTE/old/$d" || say "old/$d could not be removed"
done

total=$(du -ch "$DIR"/*.tar | tail -1 | cut -f1)
rm -f "$DIR"/*.tar "$DIR"/*.tar.sha256
say "OK: ${#NAMES[@]} folders ($total), $changed sent anew"
status "OK backup: ${#NAMES[@]} folders ($total), $changed sent anew"
