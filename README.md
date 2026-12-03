# irowitness

**Local search that checks its own answers.** irowitness searches your own
files the way grep never could — exact words and meaning at the same time —
and every hit comes back as a real `file:line` you can open and verify.

The name: an answer is only as good as its witnesses. A hit found by *both*
the exact-text search and the meaning-based search counts as a stronger
witness than either alone, and the output marks it that way. Cross-**corpus**
claim validation goes one step further: high confidence means independent
folders agree, not merely that two search methods hit one folder.

## What it does

1. **Discover** — lists the corpora it knows (your configured folders) and
   whether the meaning-index covering them is complete.
2. **Query** — runs two retrieval lanes per corpus in parallel:
   *exact-text* (ripgrep) and *meaning-based* (ck, both its lexical and its
   semantic lane). The rankings are fused (reciprocal rank fusion) and
   re-scored on evidence found *inside the file content* — headings, literal
   phrases, definition sites (`class X`, `def X`, …).
3. **Validate** — checks a natural-language claim across every configured
   corpus, counts supporting and conflicting witnesses, and reports a
   validity score. The legacy `validate --path` form still confirms whether
   a term literally occurs in one file.

Five phases: discover → access → analyze → validate → present.
Zero Python dependencies beyond the standard library.
**Fails loud:** a missing or broken backend prints a warning on stderr and
the tool exits with code 3 — it never quietly returns nothing.

## Install

Needs `python3` (3.11+), [`ripgrep`](https://github.com/BurntSushi/ripgrep),
and optionally [`ck`](https://github.com/BeaconBay/ck) for meaning-based
search.

```bash
install -m 755 irowitness ~/.local/bin/irowitness
```

## Configure

Tell it what to search with one JSON file —
`~/.config/irowitness/corpora.json` (or `$IROWITNESS_CONFIG`):

```json
{
  "notes": { "path": "~/notes", "ck_indexed": false, "rg_pattern": "\\.(md|txt)$" },
  "docs":  { "path": "~/docs",  "ck_indexed": true,  "rg_pattern": "true" }
}
```

- `ck_indexed: true` means you ran `ck --index` on that folder, so
  meaning-based search applies to it. Without it, the corpus is searched by
  exact text only.
- `rg_pattern` filters which file names exact search looks at; `"true"`
  means every file.
- With no config file at all, it searches the **current directory**.
- Cross-corpus validation is most useful when at least two corpora can
  independently carry the same fact — for example notes and documentation.

## Use

```bash
irowitness query "how to build agent workflows"   # conceptual question
irowitness query ContribuReportList               # exact identifier
irowitness query "deploy checklist" --json --explain
irowitness validate "the cache is enabled"        # cross-corpus claim check
irowitness validate "the cache is enabled" --json # machine-readable evidence
irowitness validate --path ~/notes/deploy.md "migration"  # legacy one-file check
irowitness discover                               # corpus + index health
```

Exit codes: `0` hits/found or a sufficiently supported claim, `1` no hits,
not found, or insufficient support, `2` invalid input, `3` a search backend
was degraded (details on stderr). For claim validation, exit 0 requires both
validity ≥ 50 and at least one supporting corpus.

Query output marks confidence per hit: ● high (both lanes surfaced the file),
◐ medium, ○ low — and each hit carries a `path:line` grounding reference.

## Cross-corpus claim validation

`irowitness validate "<claim>"` is a lightweight evidence heuristic, not a
fact-checker. The procedure is deliberately simple and inspectable:

1. Tokenize the claim, lowercase and de-duplicate tokens, then discard
   function words and the query pipeline's generic terms. The remaining
   distinct tokens are the claim's content units.
2. Run the existing `analyze()` retrieval pipeline across all configured
   corpora using those units. Retrieval still uses rg everywhere and ck where
   a corpus is marked `ck_indexed`.
3. Inspect up to 25 retrieved files per corpus. Each file is scanned in
   overlapping paragraph-sized windows: at most 8 non-blank lines, advancing
   by 4 lines.
4. A window qualifies when it contains at least 70% of the distinct content
   units. Token matching is exact after Unicode-aware separator
   normalisation; there is no stemming or synonym expansion.
5. A qualifying window is **conflicting** when it contains any negation or
   contradiction cue: `not`, `never`, `no longer`, `replaced`, `retired`,
   `deprecated`, `superseded`, `outdated`, `was`, or `formerly`. Otherwise it
   is **supporting**. If both kinds appear in one file, the conflict is
   reported because it is more decision-relevant.
6. A corpus supports the claim when at least one retrieved file in that
   corpus has a supporting window. Conflicts are counted per evidence file.

The score is:

```text
validity = min(100, 50 × supporting_corpora) - 25 × conflicting_files
```

clamped to the range 0–100. Two independent supporting corpora therefore
score 100; one supporting corpus scores 50; one support plus one conflict
scores 25. These are witness-count semantics, not probabilities of truth.

This heuristic has sharp edges by design. In particular, `was` is only a cue
and can mark a merely historical or passive sentence as a conflict; lexical
matching can miss paraphrases; retrieval can miss a document altogether; and
a corpus may contain both obsolete and current statements. A 0% result means
**no qualifying local evidence was found**, never that the claim is false.
Read the cited `file:line` evidence before acting on the score.

Human output shows the claim, validity, supporting/conflicting counts, and
per-corpus verdicts with grounded snippets. `--json` emits:

```json
{
  "claim": "the cache is enabled",
  "validity": 25,
  "supporting_corpora": ["notes"],
  "conflicting": [
    {"corpus": "docs", "path": "/path/docs/cache.md", "line": 2, "verdict": "conflict", "snippet": "..."}
  ],
  "evidence": [
    {"corpus": "notes", "path": "/path/notes/cache.md", "line": 2, "verdict": "support", "snippet": "..."}
  ]
}
```

The JSON object also includes the extracted content terms, per-corpus
verdicts, backend status, and warnings. Evidence entries always use the
`corpus`, `path`, `line`, `verdict`, and `snippet` fields shown above.

## Test

```bash
bash tests/smoke.sh      # original query/legacy checks plus claim-validation contract
bash tests/test_validate.sh  # just the cross-corpus validation contract
```

The tests build tiny generic `notes/` and `docs/` fixture corpora in a
temporary directory, including an explicit contradiction so the conflict path
is exercised.

## Design rules that cost us something (and why they're worth it)

- **No silent fallback.** A missing backend must be visible. Silent
  degradation turns "no answer found" into "nothing exists", and agents act
  on that.
- **Deterministic results.** Same query, same answer. Candidate collection
  uses one pass per corpus with no early line caps — the earlier design
  re-ranked files depending on thread timing.
- **Score evidence in the document, not in the index.** Ranking features
  read from the first 256 KB of each candidate file.
- **Definition beats mention.** For identifier-shaped queries, the file that
  *defines* `Foo` outranks files that merely talk about it.
- **Corroboration beats fluency.** Claim validation counts independent
  corpora and displays contradictory evidence instead of smoothing it away.

Measured on the author's machine, 2026-12: p95 query latency 1.5–1.9 s,
ranking quality (NDCG@10) 0.997 on a tuned test set and 1.0 on held-out
identifier queries.

## Roadmap

- **Cross-corpus validation — shipped.** `validate "<claim>"` checks whether
  independent corpora support or contradict the claim and reports a grounded
  validity score.
- Stale flags (results older than N days) and recency weighting.
- Snippets in the plain-text query output.

## License

MIT — see [LICENSE](LICENSE).
