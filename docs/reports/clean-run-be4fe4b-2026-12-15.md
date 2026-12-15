# Clean run of synlet-dbi4

| | |
|---|---|
| Commit under test | `be4fe4b` ("Merge pull request #6 from nhaiderhtl/fix/env-example-load-py", `main`) |
| Run and written on | 15.12.2026 |
| Scope | full rebuild from the raw data to the target queries, following `README.md` step by step |

**Verdict: the project runs clean end to end.** 0 of 109 automated checks failed and all 14 target queries in
`datenmodell/queries.sql` returned exactly the results documented in their `-- Ergebnis` comments. Four small
problems were found, none of them in the database or the queries — see [Problems](#problems); all four are
fixed on the branch `fix/clean-run-findings`, which also carries this report.

Raw logs of every step were kept outside the repository (the project ignores `*.log`) at
`~/Schule/DBI/synlet-clean-run-logs-2026-12-15/`, together with the 14 target queries split into
individually runnable files under `queries/`. The "Log" column below names the file per step.

## Environment

| | |
|---|---|
| Host | NixOS, Linux 6.18.64, Docker |
| Database | `gvenzl/oracle-free:23-slim` → reports **Oracle AI Database 26ai Free 23.26.4.0.0** |
| Python | 3.13.18 in `.venv`, `oracledb` 26.2.0 |
| Raw data | BioGRID 5.0.263 (SL) / 4.4.225 (organism), OMA pairs from 02.12.2026, NCBI orthologs downloaded **15.12.2026** |
| Schema state before | tables from an earlier run existed → this run also covered the "`ddl.sql` a second time" scenario |

## Step-by-step log

| # | Step | Result | Log |
|---|---|---|---|
| 1 | `./install.sh` | OK. BioGRID, OMA, essentiality, UniProt already present and skipped; `NCBI-Orthology/` was missing and was downloaded (16,912 human↔rat pairs, `gene_info` 62,192 genes). | `01-install.log` |
| 2 | `docker compose up -d` | OK, container reached `healthy` without intervention | – |
| 3 | `ddl.sql` | OK, 7 tables created, no `ORA-`/`PLS-`/`SP2-` message | `02-ddl.log` |
| 4 | `seed.sql` | OK, 6 rows (3 species, 3 interaction types) | `03-seed.log` |
| 5 | `test_constraints.sql` | **31/31 PASS**, `ALLE TESTS BESTANDEN`, rollback clean | `04-test_constraints.log` |
| 6 | `load.py` (1st run) | OK in **35 s**. GENE 43,704 · GENE_ALIAS 172,447 · PUBLICATION 71 · INTERACTION 107,094 · ORTHOLOGY 34,937. Genes: human 21,519, rat 18,270, *E. coli* 3,915 — identical to `DOKUMENTATION.md` §5. | `05-load1.log` |
| 7 | `load.py` (2nd run) | OK in 65 s. Report **byte-identical** to the first run, row counts identical → repeatable. | `08-load2.log`, `09-…` |
| 8 | `views.sql` | OK, 5 views created | `10-views.log` |
| 9 | `sl_api.sql` | OK, 2 types + function, `No errors` | `11-sl_api.log` |
| 10 | `test_load.sql` | **44/44 PASS**, `ALLE 44 PRÜFUNGEN PASS` | `12-test_load.log` |
| 11 | `test_load_unit.py` | **34/34 OK** in 0.01 s (no database needed) | `06-unittest.log` |
| 12 | 14 target queries, each run on its own | all OK, see below | `13-…` to `17-…` |
| 13 | `docker compose restart` + recount | OK, all rows still there (persistence requirement of `sl-database-environment`) | `18-restart.log` |
| 14 | `load.py --no-ncbi` + remeasure | OK in 71 s, reproduces the documented OMA-only figures | `19-…`, `20-…` |
| 15 | `load.py` again (restore), `test_load.sql` again | OK, **44/44 PASS** — database left in the documented state | `21-…`, `22-…` |

The loader's own skip report matched the documentation line for line, including the awkward ones:
2,517 *E. coli* rows without an Entrez ID/accession, 2,532 OMA rows whose human side cannot be resolved,
1,086 rescued via UniProt/RefSeq, 2,138 OMA rat rows skipped because NCBI already knows the ortholog.

## Target queries: documented vs. measured

Every number below is what this run produced; "=" means it equals the `-- Ergebnis` comment in `queries.sql`.

| Query | Measured | vs. doc |
|---|---|---|
| 1 Overview | human 21,519 genes / 12,025 interactions / 2,556 SL pairs; rat 18,270 / 0 / 0 / 18,270 with human ortholog; *E. coli* 3,915 / 95,069 / 25,187 / 485 | = |
| 2 Mapping balance | rat 2,219 SL genes → 2,112 with ortholog, 2,446 of 2,556 pairs; *E. coli* 76 genes, 2 pairs. MI:2370 only: 1,954 genes, 1,858 rat / 68 *E. coli*, 2,119 of 2,216 pairs | = |
| 2b Ortholog sources | rat NCBI 3,195 (387) · NCBI,OMA 13,717 (1,677) · OMA 3,311 (171); *E. coli* OMA 997 (114) | = |
| 2c OMA vs NCBI conflicts | 83 genes, 10 of them with SL pairs (TRAPPC2L, TUBA1B, A1BG, ALDOA, IFI27, KIAA0101, PLP2, RGCC, SEC61G, UQCR11) | = |
| 3 *E. coli* → human | 1,580 pairs total, 1,260 both non-essential, 216 with ≥1 essential; strongest GK–BOLA1 (glpK–bolA, −21.6312); AUH/ECHDC2/ECH1 113 pairs each | = |
| 4a Conserved | 0 rows | = |
| 4b *E. coli* status | kein Ortholog 2,554 · nicht gemessen 2 (ME3–ME2, ALDH2–RPL11) · gemessen 0 · SL 0 | = |
| 5 Rat testable (1:1) | 2,383 pairs, top KRAS–THOC1 (3 studies), then ANAPC10/ANAPC4/ATR…; 714 contain KRAS, 646 CSK; rat symbols read `Kras`, `Thoc1`, `Tp53` | = |
| 6 `get_sl_partners` | BRCA1 → 7 partners (PARP1, SETX, SSRP1, SUPT16H, TCEA2, TCEANC, TONSL), all probability 0.333; KRAS 774 → 422 non-essential; CSK 685, TP53 153; `H13` → 0 rows (resolved to HM13); `GIBTESNICHT` → ORA-20001 | = |
| 7 Plausibility | BRCA1–PARP1, BRCA2–PARP1 (2 studies), SMARCA4–SMARCA2 `gefunden`; ARID1A–ARID1B, MTAP–PRMT5 `FEHLT` | = |
| 8a Evidence chain | 2 interactions: BioGRID 2342182 (SL, HTP, HeLa, PubMed 27453043 Srivas R 2016) and 2208315 (negative genetic, PubMed 28319113 Shen JP 2017) | = |
| 8b *E. coli* chain | GK–BOLA1 ← glpK–bolA, −21.6312, BioGRID 1376320, PubMed 24586182 Babu M 2014 | = |

Notable: the NCBI files were re-downloaded today (they change daily and are not versioned), yet every
NCBI-dependent number came out the same as on 09.12.2026 — 16,912 pairs, 1,858 genes, 2,119 pairs, 83 conflicts.

`--no-ncbi` also behaves as documented: 844 SL pairs with both genes in the rat, 812 of them 1:1
(query 5), 603 when restricted to MI:2370, KRAS and CSK with **no** rat ortholog, 17,084 rat genes
instead of 18,270. These are exactly the three "OMA alone" numbers quoted in `queries.sql` (844),
`queries.sql` Nr. 5 (812) and `DOKUMENTATION.md` §8 (603) — they are three different measures, not a
contradiction.

## Problems

Nothing blocked the run. Four issues, all small, in roughly this order of importance. Each one is marked
with the fix applied on `fix/clean-run-findings`.

### 1. `OMA-Orthology/OMA-VERSION.txt` is never created (reproducibility)

`DOKUMENTATION.md` §2 and `TODO.md` both cite `OMA-Orthology/OMA-VERSION.txt` as the record of the OMA
release (`All.May2026`). **The file does not exist in this checkout**, and `install.sh` can never create it:
its skip check only looks for the pair CSVs

```bash
for g in "${OMA_OTHER_GENOMES[@]}"; do
    [[ -f "$OMA_DIR/OMA-Pairs-$OMA_BASE_GENOME-$g.csv" ]] || oma_done=0
done
```

so once the CSVs exist, `oma_pairs.py` (which writes the file in `write_version()`) is never called again.
The CSVs here were downloaded on 02.12.2026, before the commit that added `write_version` — so the one
unversioned-but-citable source in the project currently has no provenance record on disk.

**Fixed:** `oma_pairs.py` learned a `--version-only` mode, and `install.sh` calls it when the pairs are
present but the release file is not — so the file is backfilled without re-downloading all pairs. Verified:
the next `./install.sh` wrote `All.May2026`, exactly the release `DOKUMENTATION.md` §2 claims, and the run
after that was a no-op again.

### 2. `clean.sh` would delete a BioGRID file it did not download

`clean.sh` promises "Only files that install.sh creates are deleted", but its pattern

```
BIOGRID-SYSTEM-*.tab3/BIOGRID-SYSTEM-Synthetic_Lethality-*.tab3.txt.csv
```

also matches `BIOGRID-SYSTEM-LATEST.tab3/BIOGRID-SYSTEM-Synthetic_Lethality-5.0.264.tab3.txt.csv`, which is
left over from before the version was pinned and is *not* what `install.sh` fetches (it fetches the pinned
`BIOGRID-SYSTEM-5.0.263.tab3/…`). The hand-made `modified_…csv` next to it survives, so the folder would be
kept but its 5.0.264 file silently removed.
**This was found by reading the script, not by running it** — `clean.sh` was deliberately not executed, since
it would have thrown away the 1.1 GB of raw data this run depends on.

**Fixed:** `clean.sh` now reads `SYSTEM_VERSION` and `ORGANISM_VERSION` out of `install.sh` (and aborts if it
cannot) and pins both its file patterns and its directory list to them, so the two scripts can no longer drift
apart. Verified with `echo n | ./clean.sh`: the 5.0.264 file is gone from the deletion list, `OMA-VERSION.txt`
is in it, and the run aborted without deleting anything.

### 3. `README.md` understates the load time

README says `load.py` takes "~15 s". Measured here: **35 s** on the first load and **65–72 s** on every
later load (the `DELETE` of 107k interactions plus the identity-column `ALTER TABLE`s dominate the repeat
case). Not a bug, but a teammate watching a silent 70-second write phase will wonder whether it hung.

**Fixed:** the README comment now reads `~35 s, wiederholbar: erneut ~70 s`.

### 4. Three stale numbers in `DOKUMENTATION.md` §4 (and one in `TODO.md`)

Row B of the "Ratten-Orthologe: untersuchte Wege" table claimed "bei **12.785** Genen gleich wie OMA,
**78** Widersprüche" and "(**2.118** Paare)". Measured on this run: **13,717** genes where OMA and NCBI name
the same rat gene (of 13,800 known to both), **83** where they disagree, and **2,119** mappable MI:2370
pairs. The first two come straight from `queries.sql` Nr. 2b/2c, which already said 83 — so §4 was the older
text and disagreed with §5 and with `queries.sql`. `TODO.md` repeated the stale "573 → 2.118".

**Fixed:** §4 row B now reads "von den 13.800 Genen, die beide Quellen kennen, nennt NCBI bei 13.717 dasselbe
Ratten-Gen wie OMA und bei 83 ein anderes" with "(2.119 Paare)", and `TODO.md` now reads "603 → 2.119"
(603 being the OMA-only baseline after path G, as §8 and this run's `--no-ncbi` measurement both give).
The investigation figures "573 → 2.075" in that row were left alone on purpose: they record what the
comparison showed at the time, and NCBI-only is not a mode `load.py` offers, so they cannot be re-measured.

### Minor observations (not problems)

- `.venv` contains only `oracledb` and its dependencies — `pandas`, `matplotlib`, `nbformat`, `nbconvert`,
  `ipykernel` from `requirements.txt` are **not** installed, so `analysis/` could not be re-run as-is. The
  database path does not need them and `pip install --dry-run -r requirements.txt` resolves cleanly, but it
  would pull `pandas 3.1.2` / `numpy 2.5.5` today — the pins are open (`pandas>=2.2`), so the notebook is not
  reproducible by version.
- `gvenzl/oracle-free:23-slim` is a floating tag and now serves **Oracle 26ai (23.26.4.0.0)**, not the 23ai
  named in `README.md`/`docker-compose.yml`. Everything passed on it; pin a digest if the team wants the same
  engine everywhere.
- `./package.sh` could **not** be exercised: `zip` is not installed on this machine, and the script stops with
  its own clear message ("Fehler: zip fehlt.") — correct behaviour, but the submission ZIP has not been built
  or checked here. `nix-shell -p zip` before running it.
- The repo was clean before and after; no tracked file was modified by the run itself.

## Reproducing this run

```bash
./install.sh
docker compose up -d                       # wait for "healthy"
sql() { docker compose exec -T oracle sh -c "printf 'set serveroutput on\nwhenever sqlerror exit failure\n@/datenmodell/$1\nexit\n' | sqlplus -s \"\$APP_USER/\$APP_USER_PASSWORD@FREEPDB1\""; }
sql ddl.sql && sql seed.sql && sql test_constraints.sql
.venv/bin/python datenmodell/load.py
sql views.sql && sql sl_api.sql && sql test_load.sql
.venv/bin/python -m unittest discover -s datenmodell -p 'test_*.py'
```

The 14 target queries, split out so each can be run on its own, are in
`~/Schule/DBI/synlet-clean-run-logs-2026-12-15/queries/`; each one runs with
`docker compose exec -T oracle sh -c 'sqlplus -s "$APP_USER/$APP_USER_PASSWORD@FREEPDB1"' < FILE.sql`.
