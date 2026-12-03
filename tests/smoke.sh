#!/usr/bin/env bash
# Smoke test: two tiny corpora, no ck, checks query + validate exit codes.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")/irowitness"
fx="$(mktemp -d)"
trap 'rm -rf "$fx"' EXIT
mkdir -p "$fx/notes" "$fx/code"
printf 'deploy checklist\nrun the database migration before the release\n' > "$fx/notes/deploy.md"
printf 'class MigrationRunner:\n    def run_migrations(self):\n        pass\n' > "$fx/code/migrate.py"
printf '{"notes": {"path": "%s/notes", "ck_indexed": false, "rg_pattern": "true"},\n "code": {"path": "%s/code", "ck_indexed": false, "rg_pattern": "true"}}\n' "$fx" "$fx" > "$fx/corpora.json"
export IROWITNESS_CONFIG="$fx/corpora.json"
cd "$fx"
out="$("$root" query "database migration")"
echo "$out" | grep -q 'migrate.py' || { echo "FAIL: expected migrate.py in results"; echo "$out"; exit 1; }
out_deploy="$("$root" query "deploy checklist")"
echo "$out_deploy" | grep -q 'deploy.md' || { echo "FAIL: expected deploy.md in deploy checklist results"; echo "$out_deploy"; exit 1; }
"$root" validate --path "$fx/notes/deploy.md" "migration" >/dev/null && echo "validate: found, ok"
"$root" validate --path "$fx/notes/deploy.md" "zebra" >/dev/null && { echo "FAIL: zebra should not be found"; exit 1; } || echo "validate: absent term correctly not found"
bash "$here/test_validate.sh"
echo "SMOKE PASS"
