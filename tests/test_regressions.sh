#!/usr/bin/env bash
# Regression tests for rg_pattern, IROWITNESS_CONFIG, validate polarity/window,
# UTF-8/Korean support, READ_CAP (>256KB), and --path edge cases.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")/irowitness"
fx="$(mktemp -d)"
trap 'rm -rf "$fx"' EXIT

pass_count=0
fail() {
  echo "FAIL: $1" >&2
  exit 1
}
pass() {
  pass_count=$((pass_count + 1))
  echo "PASS: $1"
}

# ---------------------------------------------------------------------------
# 1. rg_pattern filtering & invalid regex handling
# ---------------------------------------------------------------------------
mkdir -p "$fx/rg_corpus"
echo "unique_rg_token in markdown" > "$fx/rg_corpus/keep.md"
echo "unique_rg_token in python" > "$fx/rg_corpus/skip.py"
cat > "$fx/rg_valid.json" <<EOF
{
  "docs": {"path": "$fx/rg_corpus", "ck_indexed": false, "rg_pattern": "\\\\.md$"}
}
EOF
out="$(IROWITNESS_CONFIG="$fx/rg_valid.json" "$root" query "unique_rg_token" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
hits = [h["hit"] for h in d["hits"]]
assert any(h.endswith("keep.md") for h in hits), hits
assert not any(h.endswith("skip.py") for h in hits), hits
' "$out" || fail "rg_pattern did not filter to .md files"
pass "rg_pattern filters matched files"

cat > "$fx/rg_invalid.json" <<EOF
{
  "docs": {"path": "$fx/rg_corpus", "ck_indexed": false, "rg_pattern": "[unclosed"}
}
EOF
set +e
err_out="$(IROWITNESS_CONFIG="$fx/rg_invalid.json" "$root" query "unique_rg_token" 2>&1 >/dev/null)"
rc=$?
set -e
[ "$rc" -eq 3 ] || fail "invalid rg_pattern should exit 3, got $rc"
echo "$err_out" | grep -qi "invalid rg_pattern" || fail "expected invalid rg_pattern warning, got: $err_out"
pass "invalid rg_pattern fails loud with exit 3"

# ---------------------------------------------------------------------------
# 2. IROWITNESS_CONFIG missing / invalid JSON fail-loud (exit 2)
# ---------------------------------------------------------------------------
set +e
err_missing="$(IROWITNESS_CONFIG="$fx/does_not_exist.json" "$root" discover 2>&1 >/dev/null)"
rc_missing=$?
set -e
[ "$rc_missing" -eq 2 ] || fail "missing IROWITNESS_CONFIG should exit 2, got $rc_missing"
echo "$err_missing" | grep -qi "not found" || fail "expected not found error, got: $err_missing"
pass "missing IROWITNESS_CONFIG exits 2"

echo "{not valid json" > "$fx/bad.json"
set +e
err_bad="$(IROWITNESS_CONFIG="$fx/bad.json" "$root" discover 2>&1 >/dev/null)"
rc_bad=$?
set -e
[ "$rc_bad" -eq 2 ] || fail "invalid JSON IROWITNESS_CONFIG should exit 2, got $rc_bad"
echo "$err_bad" | grep -qi "failed to load config" || fail "expected config load error, got: $err_bad"
pass "invalid JSON IROWITNESS_CONFIG exits 2"

# ---------------------------------------------------------------------------
# 3. validate negation polarity, \bwas\b, and tight contradiction window
# ---------------------------------------------------------------------------
mkdir -p "$fx/c1" "$fx/c2"
cat > "$fx/c1/telemetry.md" <<'EOF'
The telemetry flag is not enabled in production.
EOF
cat > "$fx/c2/telemetry.md" <<'EOF'
The telemetry flag is not enabled for any tenant.
EOF

cat > "$fx/c1/job.md" <<'EOF'
The backup job was completed at midnight.
EOF
cat > "$fx/c2/job.md" <<'EOF'
The backup job was completed without errors.
EOF

cat > "$fx/c1/alpha.md" <<'EOF'
## Active
The alpha service is enabled.

## Archive
Line 1
Line 2
Line 3
Line 4
The legacy endpoint was retired/removed.
EOF
cat > "$fx/c2/alpha.md" <<'EOF'
| Service | Status |
| alpha service | enabled |
| beta service | active |
| gamma service | active |
| delta service | retired/old |
EOF

cat > "$fx/val.json" <<EOF
{
  "c1": {"path": "$fx/c1", "ck_indexed": false, "rg_pattern": "true"},
  "c2": {"path": "$fx/c2", "ck_indexed": false, "rg_pattern": "true"}
}
EOF

out_neg="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "the telemetry flag is not enabled" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["validity"] == 100, d
assert len(d["supporting_corpora"]) == 2, d
assert len(d["conflicting"]) == 0, d
' "$out_neg" || fail "negated claim polarity inverted: $out_neg"
pass "negated claim aligns with negated evidence"

set +e
out_pos_vs_neg="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "the telemetry flag is enabled" --json)"
rc_pvn=$?
set -e
[ "$rc_pvn" -eq 1 ] || fail "positive claim vs negated docs should exit 1, got $rc_pvn"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert len(d["conflicting"]) == 2, d
assert d["validity"] == 0, d
' "$out_pos_vs_neg" || fail "positive claim vs negated docs failed: $out_pos_vs_neg"
pass "positive claim conflicts with negated evidence"

out_was="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "the backup job was completed" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["validity"] == 100, d
assert len(d["conflicting"]) == 0, d
' "$out_was" || fail "bare 'was' caused false conflict: $out_was"
pass "bare 'was' does not trigger false conflict"

out_win="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "the alpha service is enabled" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["validity"] == 100, d
assert len(d["supporting_corpora"]) == 2, d
assert len(d["conflicting"]) == 0, d
' "$out_win" || fail "unrelated retired line leaked into contradiction check: $out_win"
pass "tight window prevents unrelated retired line from causing conflict"

# ---------------------------------------------------------------------------
# 4. UTF-8/Korean, READ_CAP (>256KB), and --path edge cases
# ---------------------------------------------------------------------------
cat > "$fx/c1/ko.md" <<'EOF'
백업 서비스가 활성화되어 있다.
EOF
cat > "$fx/c2/ko.md" <<'EOF'
야간 아카이브를 위해 백업 서비스가 활성화되어 있다.
EOF

out_ko_q="$(IROWITNESS_CONFIG="$fx/val.json" "$root" query "백업 서비스" --json)"
echo "$out_ko_q" | grep -q '백업' || fail "JSON output escaped Korean instead of ensure_ascii=False"
pass "query --json emits unescaped UTF-8 Korean"

out_ko_v="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "백업 서비스 활성화" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["validity"] == 100, d
assert len(d["supporting_corpora"]) == 2, d
assert len(d["conflicting"]) == 0, d
' "$out_ko_v" || fail "Korean particle matching failed: $out_ko_v"
pass "Korean validate matches across particles"

cat > "$fx/c2/ko_neg.md" <<'EOF'
백업 서비스 활성화는 더 이상 사용하지 않는다.
EOF
set +e
out_ko_neg="$(IROWITNESS_CONFIG="$fx/val.json" "$root" validate "백업 서비스 활성화" --json)"
set -e
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert len(d["conflicting"]) >= 1, d
' "$out_ko_neg" || fail "Korean negation cue not detected: $out_ko_neg"
pass "Korean negation cue detected as conflict"

# READ_CAP (>256KB) in both query and validate
mkdir -p "$fx/big1" "$fx/big2"
echo "small_shared_anchor" > "$fx/big1/small.md"
python3 -c '
import pathlib, sys
p = pathlib.Path(sys.argv[1])
pad = ("filler line without target words\n" * 9000) # > 280KB
p.write_text(pad + "\nsmall_shared_anchor deep_marker_token is enabled\n", encoding="utf-8")
' "$fx/big1/large.md"
echo "deep_marker_token is enabled" > "$fx/big2/note.md"
cat > "$fx/big.json" <<EOF
{
  "big1": {"path": "$fx/big1", "ck_indexed": false, "rg_pattern": "true"},
  "big2": {"path": "$fx/big2", "ck_indexed": false, "rg_pattern": "true"}
}
EOF

out_big_q="$(IROWITNESS_CONFIG="$fx/big.json" "$root" query "small_shared_anchor deep_marker_token" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
hits = [h["hit"] for h in d["hits"]]
assert any(h.endswith("large.md") for h in hits), hits
' "$out_big_q" || fail "query dropped >256KB match: $out_big_q"
pass "query preserves >256KB match past READ_CAP"

out_big_v="$(IROWITNESS_CONFIG="$fx/big.json" "$root" validate "deep_marker_token is enabled" --json)"
python3 -c '
import json, sys
d = json.loads(sys.argv[1])
assert d["validity"] == 100, d
assert len(d["supporting_corpora"]) == 2, d
' "$out_big_v" || fail "validate dropped >256KB match: $out_big_v"
pass "validate preserves >256KB match past READ_CAP"

# --path <dir> and empty term
set +e
err_dir="$("$root" validate --path "$fx/c1" "telemetry" 2>&1 >/dev/null)"
rc_dir=$?
set -e
[ "$rc_dir" -eq 2 ] || fail "validate --path <dir> should exit 2, got $rc_dir"
echo "$err_dir" | grep -qi "not a file" || fail "expected not a file error, got: $err_dir"
pass "validate --path <dir> exits 2 cleanly"

set +e
err_empty="$("$root" validate --path "$fx/c1/telemetry.md" "" 2>&1 >/dev/null)"
rc_empty=$?
set -e
[ "$rc_empty" -eq 2 ] || fail "validate --path <file> '' should exit 2, got $rc_empty"
echo "$err_empty" | grep -qi "empty" || fail "expected empty term error, got: $err_empty"
pass "validate --path <file> '' exits 2 cleanly"

echo "REGRESSIONS PASS ($pass_count checks)"
