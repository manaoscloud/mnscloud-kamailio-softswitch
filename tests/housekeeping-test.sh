#!/usr/bin/env bash
# Tests scripts/housekeeping.sh against a stubbed runtime-kit retention helper.
set -Eeuo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo/scripts/housekeeping.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

mkdir -p "$tmp/kit/lib"
cat >"$tmp/kit/lib/retention.sh" <<'STUB'
mrtk_retention_prune() {
  printf '%s\n' "$@" >"$RECORD"
  printf '%s\n' '{"path":"/x","kept":3,"removed":1,"freedBytes":42,"dryRun":false}'
}
STUB

export RECORD="$tmp/args"
export MNSCLOUD_RUNTIME_KIT_DIR="$tmp/kit"
export KAMAILIO_SOFTSWITCH_BACKUP_DIR="$tmp/backups"

# --apply
out="$(bash "$script" --apply 2>/dev/null)"
mapfile -t got <"$RECORD"
[[ ${#got[@]} -eq 4 ]] || fail "apply: expected 4 args, got ${#got[@]}"
[[ ${got[0]} == "$tmp/backups" ]] || fail "apply: root ${got[0]}"
[[ ${got[2]} == 10 ]] || fail "apply: keep ${got[2]}"
[[ ${got[3]} == 30 ]] || fail "apply: min age ${got[3]}"
regex="${got[1]}"
[[ "lifecycle-20261128T010203Z" =~ ^(${regex})$ ]] || fail "regex rejects real name"
for bad in "lifecycle-" "lifecycle-20261128" "xlifecycle-20261128T010203Z" \
  "lifecycle-20261128T010203Z.tmp" "other-20261128T010203Z" "lifecycle-20261128T010203"; do
  if [[ "$bad" =~ ^(${regex})$ ]]; then fail "regex accepts $bad"; fi
done
expected='{"kind":"lifecycle-backups","path":"/x","kept":3,"removed":1,"freedBytes":42,"dryRun":false}'
[[ "$out" == "$expected" ]] || fail "kind insertion: $out"

# --dry-run
bash "$script" --dry-run >/dev/null 2>&1
mapfile -t got <"$RECORD"
[[ ${#got[@]} -eq 5 && ${got[4]} == "--dry-run" ]] || fail "dry-run args: ${got[*]}"

# default backup dir
(unset KAMAILIO_SOFTSWITCH_BACKUP_DIR; bash "$script" --apply >/dev/null 2>&1)
[[ "$(head -n1 "$RECORD")" == /var/backups/mnscloud/kamailio-softswitch ]] || fail "default root"

# missing helper
out="$(MNSCLOUD_RUNTIME_KIT_DIR="$tmp/none" bash "$script" --apply 2>/dev/null)" || fail "missing helper exit"
expected='{"kind":"lifecycle-backups","skipped":"runtime-kit retention helper missing","freedBytes":0}'
[[ "$out" == "$expected" ]] || fail "missing helper line: $out"

# bad arguments
for a in "" "--bogus" "--apply --dry-run"; do
  set +e
  # shellcheck disable=SC2086
  bash "$script" $a >/dev/null 2>&1
  rc=$?
  set -e
  [[ $rc -eq 2 ]] || fail "args '$a' exit $rc"
done

echo "housekeeping-test: ok"
