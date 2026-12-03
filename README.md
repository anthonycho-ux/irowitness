# irowitness

Local search over your files combining exact text (ripgrep) and meaning (ck), returning file:line references and cross-corpus claim checks. Zero Python dependencies beyond the standard library. Missing or broken backends fail loud: warnings go to stderr and irowitness exits with code 3.

[한국어](README.ko.md) · Korean quickstart: 파일을 정확한 단어와 의미로 동시에 검색하고 결과를 `파일:줄번호`로 돌려주는 도구다. `install -m 755 irowitness ~/.local/bin/irowitness` 후 `irowitness query "검색어"`로 바로 쓸 수 있다.

## Install

Requires python3 (3.11+), ripgrep, and optionally ck for meaning-based search.

```bash
install -m 755 irowitness ~/.local/bin/irowitness
```

## Configure

Set corpora in `~/.config/irowitness/corpora.json` (or `$IROWITNESS_CONFIG`):

```json
{
  "notes": { "path": "~/notes", "ck_indexed": false, "rg_pattern": "\\.(md|txt)$" },
  "docs":  { "path": "~/docs",  "ck_indexed": true,  "rg_pattern": "true" }
}
```

- `ck_indexed: true` enables ck (lexical + semantic) alongside ripgrep and reciprocal rank fusion; otherwise exact text only.
- `rg_pattern` filters file names (`"true"` matches all files).
- Without a config file, it searches the current directory.

## Use

```bash
irowitness query "how to build agent workflows"
irowitness query MigrationRunner
irowitness query "deploy checklist" --json --explain
irowitness validate "the cache is enabled"
irowitness validate "the cache is enabled" --json
irowitness validate --path ~/notes/deploy.md "migration"
irowitness discover
```

Exit codes: `0` hits/found or supported claim (validity ≥ 50 and at least one supporting corpus); `1` no hits or insufficient support; `2` invalid input; `3` degraded backend. Query hits mark lane agreement (● both lanes, ◐ medium, ○ low) with path:line locations.

## Claim validation

`irowitness validate "<claim>"` is a lightweight evidence heuristic, not a fact-checker:

1. Extract distinct non-stopword content tokens from the claim and retrieve across corpora using rg (and ck where `ck_indexed` is true).
2. Scan up to 25 files per corpus in 8-line windows stepping by 4 lines.
3. Windows containing at least 70% of content tokens (exact match after Unicode separator normalization; no stemming or synonyms) qualify.
4. Qualification with contradiction cues (`not`, `never`, `no longer`, `replaced`, `retired`, `deprecated`, `superseded`, `outdated`, `was`, `formerly`) counts as conflicting; otherwise supporting. Conflicts take precedence per file.

Validity score:

```
validity = clamp(0, 100, 50 * supporting_corpora - 25 * conflicting_files)
```

**A 0% result means no qualifying local evidence was found, never that the claim is false.** Inspect cited file:line evidence and snippets before acting. `--json` outputs claim, validity, supporting_corpora, conflicting, evidence (corpus, path, line, verdict, snippet), extracted terms, verdicts, and backend status.

## Test

```bash
bash tests/smoke.sh
bash tests/test_validate.sh
```

## Design rules

- **Fail loud, never silently.** Missing or broken backends exit 3 with stderr output rather than returning empty results.
- **Deterministic retrieval.** Single-pass corpus collection without thread-timing re-ranking; scores inspect document content (first 256 KB) and prioritize definitions over mentions.
- **Corroboration over fluency.** Cross-corpus validation counts independent corpora and surfaces contradictions instead of smoothing them over.

## Roadmap

Next: staleness flags, recency weighting, and snippets in plain-text query output.

## License

MIT — see [LICENSE](LICENSE).
