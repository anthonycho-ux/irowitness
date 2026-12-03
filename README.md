# irowitness

**Local search that checks its own answers.** irowitness searches your own
files the way grep never could — exact words and meaning at the same time —
and every hit comes back as a real `file:line` you can open and verify.

The name: an answer is only as good as its witnesses. A hit found by *both*
the exact-text search and the meaning-based search counts as a stronger
witness than either alone, and the output marks it that way. True
cross-**corpus** validation (two independent folders agreeing, with a
claim-level validity score) is the next milestone — see
[Roadmap](#roadmap).

## What it does

1. **Discover** — lists the corpora it knows (your configured folders) and
   whether the meaning-index covering them is complete.
2. **Query** — runs two retrieval lanes per corpus in parallel:
   *exact-text* (ripgrep) and *meaning-based* (ck, both its lexical and its
   semantic lane). The rankings are fused (reciprocal rank fusion) and
   re-scored on evidence found *inside the file content* — headings, literal
   phrases, definition sites (`class X`, `def X`, …).
3. **Validate** — confirms whether a term actually occurs in a given file.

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
  "notes":    { "path": "~/Documents/notes", "ck_indexed": false, "rg_pattern": "\\.(md|txt)$" },
  "projects": { "path": "~/code",            "ck_indexed": true,  "rg_pattern": "true" }
}
```

- `ck_indexed: true` means you ran `ck --index` on that folder, so
  meaning-based search applies to it. Without it, the corpus is searched by
  exact text only.
- `rg_pattern` filters which file names exact search looks at; `"true"`
  means every file.
- With no config file at all, it searches the **current directory**.

## Use

```bash
irowitness query "how to build agent workflows"   # conceptual question
irowitness query ContribuReportList               # exact identifier
irowitness query "deploy checklist" --json --explain
irowitness validate --path ~/Documents/notes/deploy.md "migration"
irowitness discover                               # corpus + index health
```

Exit codes: `0` hits, `1` no hits, `2` invalid input, `3` a search backend
was degraded (details on stderr).

Output marks confidence per hit: ● high (both lanes surfaced the file),
◐ medium, ○ low — and each hit carries a `path:line` grounding reference.

## Test

```bash
bash tests/smoke.sh   # builds two tiny corpora in a temp dir, checks exit codes
```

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

Measured on the author's machine, 2026-12: p95 query latency 1.5–1.9 s,
ranking quality (NDCG@10) 0.997 on a tuned test set and 1.0 on held-out
identifier queries.

## Roadmap

- **Cross-corpus validation** — the original design goal. `validate` becomes
  a claim checker: run the pipeline for the claim, count independent corpora
  that support it, report a validity score with supporting and conflicting
  evidence. High confidence then means *two independent corpora agree*, not
  two search methods hitting one folder.
- Stale flags (results older than N days) and recency weighting.
- Snippets in the plain-text output.

## License

MIT — see [LICENSE](LICENSE).
