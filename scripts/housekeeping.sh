#!/usr/bin/env bash
# Bounded housekeeping for the Kamailio softswitch host.
# Usage: housekeeping.sh (--apply | --dry-run)
# stdout: one JSON object per line ("kind", "freedBytes"); logs on stderr.
set -Eeuo pipefail

usage() {
  echo "usage: housekeeping.sh (--apply | --dry-run)" >&2
}

if [[ $# -ne 1 ]]; then
  usage
  exit 2
fi
case "$1" in
  --apply) dry_run=0 ;;
  --dry-run) dry_run=1 ;;
  *) usage; exit 2 ;;
esac

helper="${MNSCLOUD_RUNTIME_KIT_DIR:-/opt/mnscloud/runtime-kit}/lib/retention.sh"
if [[ ! -f "$helper" ]]; then
  echo "[housekeeping] runtime-kit retention helper missing: ${helper}" >&2
  printf '%s\n' '{"kind":"lifecycle-backups","skipped":"runtime-kit retention helper missing","freedBytes":0}'
  exit 0
fi
# shellcheck source=/dev/null
source "$helper"

backup_dir="${KAMAILIO_SOFTSWITCH_BACKUP_DIR:-/var/backups/mnscloud/kamailio-softswitch}"
# update-kamailio-softswitch.sh creates lifecycle-$(date -u +%Y%m%dT%H%M%SZ)
regex='lifecycle-[0-9]{8}T[0-9]{6}Z'

args=("$backup_dir" "$regex" 10 30)
if [[ $dry_run -eq 1 ]]; then
  args+=(--dry-run)
fi

line="$(mrtk_retention_prune "${args[@]}")"
printf '%s\n' "$line" | sed '1s/^{/{"kind":"lifecycle-backups",/'
