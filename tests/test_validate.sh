#!/usr/bin/env bash
# Cross-corpus claim-validation contract tests using generic fixture corpora.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")/irowitness"
fx="$(mktemp -d)"
trap 'rm -rf "$fx"' EXIT

mkdir -p "$fx/notes" "$fx/docs"

cat > "$fx/notes/backup.md" <<'EOF'
Operations note.
The backup service is enabled for nightly archives.
EOF

cat > "$fx/docs/runbook.md" <<'EOF'
Runbook entry.
The backup service is enabled for nightly archives.
EOF

cat > "$fx/notes/audit.md" <<'EOF'
Audit note.
The audit log is enabled for every administrative change.
EOF

cat > "$fx/notes/cache.md" <<'EOF'
Cache note.
The cache is enabled for the preview deployment.
EOF

cat > "$fx/docs/cache.md" <<'EOF'
Cache runbook.
The cache is no longer enabled — it was retired after the preview deployment.
EOF

cat > "$fx/corpora.json" <<EOF
{
  "notes": {"path": "$fx/notes", "ck_indexed": false, "rg_pattern": "true"},
  "docs": {"path": "$fx/docs", "ck_indexed": false, "rg_pattern": "true"}
}
EOF
export IROWITNESS_CONFIG="$fx/corpora.json"

json_validity() {
  python3 -c 'import json,sys; print(json.loads(sys.argv[1])["validity"])' "$1"
}
json_support_count() {
  python3 -c 'import json,sys; print(len(json.loads(sys.argv[1])["supporting_corpora"]))' "$1"
}
json_conflict_count() {
  python3 -c 'import json,sys; print(len(json.loads(sys.argv[1])["conflicting"]))' "$1"
}
json_evidence_keys_ok() {
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); print(int(all(set(e)=={"corpus","path","line","verdict","snippet"} for e in d["evidence"])))' "$1"
}

run_validate() {
  set +e
  output="$("$root" validate "$1" --json 2>"$fx/stderr")"
  rc=$?
  set -e
  if [ -s "$fx/stderr" ]; then
    echo "FAIL: unexpected stderr for claim: $1" >&2
    cat "$fx/stderr" >&2
    exit 1
  fi
}

fail_with_output() {
  echo "FAIL: $1" >&2
  echo "$output" >&2
  exit 1
}

# True in both independent corpora: two witnesses, high validity, success.
run_validate "the backup service is enabled"
validity="$(json_validity "$output")"
support_count="$(json_support_count "$output")"
conflict_count="$(json_conflict_count "$output")"
keys_ok="$(json_evidence_keys_ok "$output")"
[ "$rc" -eq 0 ] || fail_with_output "both-corpora claim should exit 0, got $rc"
[ "$validity" -ge 80 ] || fail_with_output "both-corpora validity should be >= 80, got $validity"
[ "$support_count" -eq 2 ] || fail_with_output "both-corpora support count should be 2, got $support_count"
[ "$conflict_count" -eq 0 ] || fail_with_output "both-corpora conflict count should be 0, got $conflict_count"
[ "$keys_ok" -eq 1 ] || fail_with_output "evidence entries do not match the required JSON keys"
echo "validate: both-corpora claim passes (validity=$validity, support=$support_count)"

# True in only one corpus: one witness cannot reach high confidence.
run_validate "the audit log is enabled"
validity="$(json_validity "$output")"
support_count="$(json_support_count "$output")"
[ "$validity" -le 60 ] || fail_with_output "one-corpus validity should be <= 60, got $validity"
[ "$support_count" -eq 1 ] || fail_with_output "one-corpus support count should be 1, got $support_count"
echo "validate: one-corpus claim passes (validity=$validity, support=$support_count)"

# Supported in one corpus but explicitly contradicted in another.
run_validate "the cache is enabled"
validity="$(json_validity "$output")"
conflict_count="$(json_conflict_count "$output")"
[ "$rc" -eq 1 ] || fail_with_output "conflicted claim should exit 1, got $rc"
[ "$conflict_count" -gt 0 ] || fail_with_output "conflicted claim should count conflicts, got $conflict_count"
echo "validate: conflicting claim passes (validity=$validity, conflicts=$conflict_count)"

# Absent everywhere: no witnesses, zero validity, failure exit.
run_validate "the telemetry exporter is enabled"
validity="$(json_validity "$output")"
support_count="$(json_support_count "$output")"
[ "$rc" -eq 1 ] || fail_with_output "absent claim should exit 1, got $rc"
[ "$validity" -eq 0 ] || fail_with_output "absent claim validity should be 0, got $validity"
[ "$support_count" -eq 0 ] || fail_with_output "absent claim support count should be 0, got $support_count"
echo "validate: absent claim passes (validity=$validity, support=$support_count)"

# Human output carries file:line grounding.
human="$("$root" validate "the backup service is enabled")"
echo "$human" | grep -q 'notes/backup.md:2' || { echo "FAIL: human output lacks notes/backup.md:2"; echo "$human"; exit 1; }
echo "$human" | grep -q 'docs/runbook.md:2' || { echo "FAIL: human output lacks docs/runbook.md:2"; echo "$human"; exit 1; }
echo "validate: human output includes file:line grounding"

echo "VALIDATE PASS"
