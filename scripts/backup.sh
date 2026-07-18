#!/usr/bin/env bash
# ===========================================================================
# backup.sh  —  Daily backup of ALL sites.
#
# Cadence  : driven by systemd/frappe-backup.timer (fires once every 24 h).
# Retention: LOCAL — the KEEP=5 newest backup sets (5 days of history).
#            CLOUD — everything younger than CLOUD_KEEP_DAYS on Google Drive,
#            client-side encrypted via an rclone CRYPT remote.
#            Cloud retention is INDEPENDENT of local pruning: we `rclone copy`
#            (never `sync`), so deleting a set locally can never delete it in
#            the cloud; a separate age-based prune trims the cloud copy.
# Engine   : works with MariaDB (bench backup produces a compressed SQL dump
#            plus the files archives).
#
# One-time prereq: rclone remotes 'gdrive' (drive) + 'gdrive-crypt' (crypt).
# See rclone-setup.md.
# ===========================================================================
set -euo pipefail

BENCH_DIR="$HOME/frappe-bench"
REMOTE="gdrive-crypt:"                     # encrypted remote root
HOSTTAG="$(hostname -s)"
KEEP=5                                     # local: newest backup sets to retain
CLOUD_KEEP_DAYS="${CLOUD_KEEP_DAYS:-32}"   # cloud: age cutoff (30 + safety margin)
export PATH="$HOME/.local/bin:$PATH"

cd "$BENCH_DIR"

echo "==> [$(date -Is)] Backing up all sites (with files)"
# bench writes a timestamped set per site into sites/<site>/private/backups:
#   <TS>-<site>-database.sql.gz, -files.tar, -private-files.tar,
#   -site_config_backup.json   (the leading <TS> groups one 'set')
bench --site all backup --with-files

for dir in sites/*/private/backups; do
  [ -d "$dir" ] || continue
  site="$(echo "$dir" | cut -d/ -f2)"

  # ---- push to the encrypted remote FIRST (copy, never sync: local pruning
  #      must not be able to delete cloud history) ----
  rclone copy "$dir" "${REMOTE}${HOSTTAG}/${site}" \
    --transfers 2 --checkers 2 --exclude "*.lock"

  # ---- prune LOCAL to the newest $KEEP sets ----
  # DB dumps carry the timestamp prefix; sorting them = chronological order.
  # Anything past the newest $KEEP is an older set -> delete the whole set.
  ( cd "$dir"
    ls -1 *-database.sql.gz 2>/dev/null | sort -r | tail -n +"$((KEEP + 1))" \
    | while read -r dbfile; do
        prefix="${dbfile%-database.sql.gz}"   # <TS>-<site>
        rm -f -- "${prefix}"*                 # remove every file in that set
      done
  )

  # ---- prune CLOUD by age (independent of local retention) ----
  # crypt preserves modtimes via the underlying remote, so --min-age works.
  # --drive-use-trash=false: trashed files still count against Drive quota.
  rclone delete "${REMOTE}${HOSTTAG}/${site}" \
    --min-age "${CLOUD_KEEP_DAYS}d" --drive-use-trash=false

  echo "    $site: local $(ls -1 "$dir"/*-database.sql.gz 2>/dev/null | wc -l) set(s), cloud kept <${CLOUD_KEEP_DAYS}d"
done

# Tidy empty dirs pruning may leave behind (never touches the root itself).
rclone rmdirs "${REMOTE}${HOSTTAG}" --leave-root || true

echo "==> [$(date -Is)] Backup complete. Local=${KEEP} sets, cloud=${CLOUD_KEEP_DAYS} days, encrypted."
