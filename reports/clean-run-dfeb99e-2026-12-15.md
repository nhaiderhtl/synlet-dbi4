# Clean run of synlet-dbi4, follow-up

| | |
|---|---|
| Commit under test | `dfeb99e` ("Merge pull request #8 from nhaiderhtl/fix/test-count-doc", `main`) |
| Run and written on | 15.12.2026 |
| Scope | **delta only** — what changed since `be4fe4b` and whether it still holds up |

Companion to [`clean-run-be4fe4b-2026-12-15.md`](clean-run-be4fe4b-2026-12-15.md), which records the full
rebuild from the raw data to the target queries a few hours earlier. That report is a snapshot of `be4fe4b`
and stays as it is; this one only covers the ground that moved.

**Verdict: `main` still runs clean.** 121 automated checks pass (31 constraint + 56 data + 34 unit), the new
`get_sl_partners_ranked` behaves consistently with `get_sl_partners`, and the four fixes merged in `dce0e45`
survived the two merges that landed on top of them.

## What changed since `be4fe4b`

```
dfeb99e Merge pull request #8 from nhaiderhtl/fix/test-count-doc
  78eae13 test_load.sql hat jetzt 56 statt 44 Prüfungen            (kxrim)
d1571e5 Merge pull request #7 from nhaiderhtl/feature/sl-partners-ranked
  27726a0 Funktion get_sl_partners_ranked: SL-Partner nach Throughput und Score   (kxrim)
dce0e45 Merge branch 'fix/clean-run-findings'                      (the four fixes + the first report)
be4fe4b Merge pull request #6 from nhaiderhtl/fix/env-example-load-py
```

Only two files changed in a way that affects behaviour: `datenmodell/sl_api.sql` (+142 lines) and
`datenmodell/test_load.sql` (+46). **`load.py`, `ddl.sql`, `seed.sql`, `views.sql`, `test_constraints.sql`,
`queries.sql` and `test_load_unit.py` are byte-identical to `be4fe4b`** (`git diff be4fe4b dfeb99e --` on
those paths is empty). The data loaded for the first report therefore carries over unchanged, and so do all
14 target-query results it lists — nothing in the loading path or the views was touched.

## Checks run at this commit

| Step | Result |
|---|---|
| `sl_api.sql` on the loaded database | OK — 4 types, 2 functions, `No errors` twice, no `ORA-`/`PLS-` |
| `test_load.sql` | **56/56 PASS**, `ALLE 56 PRÜFUNGEN PASS` (44 as before + 12 for the new function) |
| `test_load_unit.py` | **34/34 OK** |
| `bash -n install.sh clean.sh` | clean |
| `./install.sh` | no-op, everything already present |
| `echo n \| ./clean.sh` | 15 files targeted, the stray `5.0.264` among **0** of them, aborted without deleting |

The 12 new checks that come with `get_sl_partners_ranked` all pass: BRCA1 → PARP1 with `throughput = HTP` and
cell line HeLa, KRAS's first row is HTP, ~738 HTP partners for KRAS, sort monotonicity over throughput and
`best_score` for both KRAS and CSK, only `HTP`/`LTP`/`NULL` as throughput, count columns consistent
(`n_htp + n_ltp <= n_interactions`), no gene its own partner, every ranked partner also present in
`get_sl_partners`, `h13` → HM13, Entrez `672` ≡ `BRCA1`, and ORA-20001 on an unknown gene.

## The new function, checked by hand

```sql
SELECT * FROM TABLE(get_sl_partners_ranked('BRCA1'));
```

| target | throughput | n_htp | n_ltp | n_interactions | n_publications | cell_lines | essential |
|---|---|---|---|---|---|---|---|
| PARP1 | HTP | 1 | 0 | 1 | 1 | HeLa | N |
| SETX | | 0 | 0 | 1 | 1 | | N |
| SSRP1 | | 0 | 0 | 1 | 1 | | Y |
| SUPT16H | | 0 | 0 | 1 | 1 | | Y |
| TCEA2 | | 0 | 0 | 1 | 1 | | N |
| TCEANC | | 0 | 0 | 1 | 1 | | N |
| TONSL | | 0 | 0 | 2 | 1 | | Y |

Same 7 partners as `get_sl_partners('BRCA1')`, but PARP1 — the one with high-throughput evidence from a named
cell line, and the known clinical partner — is ranked first instead of appearing in alphabetical order. That
is the point of the second function: `probability` cannot separate these rows (all 0.33, one supporting
species), so the evidence at the measurement itself does the ranking.

## Fixes from `dce0e45`: still in place

PR #7 branched from `be4fe4b`, before those fixes, and touched README lines next to one of them. The merge
kept both sides; each fix was re-checked at `dfeb99e`:

| Fix | State at `dfeb99e` |
|---|---|
| `oma_pairs.py --version-only` + `install.sh` backfill | present (`install.sh:152`, `oma_pairs.py:164`) |
| `clean.sh` pinned to the versions from `install.sh` | present (`clean.sh:18`), verified by the dry run above |
| README load time `~35 s, wiederholbar: erneut ~70 s` | present (`README.md:50`), next to PR #7's new `sl_api.sql` line |
| `DOKUMENTATION.md` §4 13.717 / 83 / 2.119, `TODO.md` 603 → 2.119 | present |

## Not re-done

A fresh `ddl.sql` → `seed.sql` → `load.py` cycle: pointless here, since every file in that path is identical
to `be4fe4b`, where it was run twice with identical results. The database still holds that load (GENE 43,704 ·
GENE_ALIAS 172,447 · PUBLICATION 71 · INTERACTION 107,094 · ORTHOLOGY 34,937). The caveats from the first
report still stand unchanged — `./package.sh` untested (`zip` missing on this machine), `.venv` without the
`analysis/` dependencies, and `gvenzl/oracle-free:23-slim` serving Oracle 26ai.
