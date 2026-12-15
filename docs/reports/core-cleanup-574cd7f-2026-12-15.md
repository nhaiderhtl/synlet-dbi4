# Reducing the repository to its core

| | |
|---|---|
| Commit | `574cd7f` ("Reduce the repository to the working core") |
| Written on | 15.12.2026 |
| Goal | keep every bit of functionality, drop everything the project does not need to run |

## Result

| | before (`dfeb99e`) | after (`574cd7f`) | change |
|---|---|---|---|
| tracked files | 89 | **26** | **−63 (−70.8 %)** |
| lines | 41,842 | **4,325** | **−37,517 (−89.7 %)** |
| submission ZIP | could not be built here | 26 files, 84 KB | — |

Code and documentation are now separate: 18 files / 3,203 lines of code and configuration in the project root
and `datenmodell/`, 8 files / 1,034 lines of text in `docs/`.

## What was removed, and why it was not needed

| Removed | Files | Lines | Why |
|---|---|---|---|
| `analysis/` | 12 | 33,253 | Exploratory notebook, its HTML report, the report builder and six result CSVs. The notebook answered the project's questions *before* the database existed; `queries.sql` Nr. 1–8 and the views answer the same questions from the loaded data now. `TODO.md` already recorded steps 4/5 as "replaced by the views and `queries.sql`". Nothing in the loading or query path reads any of it. |
| `openspec/` | 31 | 2,403 | Proposals, designs, task lists and specs of four changes, all archived and implemented. They describe how the code came to be, not what it does; `DOKUMENTATION.md` carries the decisions that still matter. |
| `.agents/`, `.claude/skills/` | 18 | 1,499 | A vendored copy of the OpenSpec *agent skill* definitions — tooling for the assistant, not part of the project. |
| `analyze_csv.py` | 1 | 349 | A column profiler run once to understand the BioGRID columns. No script calls it; the column handling it informed now lives in `load.py`. |
| `notes.md` | 1 | 0 | Empty. |

All of it remains reachable in the git history, e.g. `git show dfeb99e:analysis/synthetic_lethality_analyse.ipynb`
or `git checkout dfeb99e -- analysis/`.

## What remains, and who needs it

Every remaining file is reached by the documented workflow in `README.md`:

| File | Needed by |
|---|---|
| `install.sh` | step 1 — downloads BioGRID, OMA, NCBI, essentiality and the UniProt bridge |
| `oma_pairs.py` | called by `install.sh` for the OMA orthologs and the release file |
| `clean.sh` | the counterpart that removes exactly those downloads |
| `docker-compose.yml`, `.env.example` | step 2 — the Oracle instance and its credentials |
| `datenmodell/ddl.sql` | step 3 — the 7 tables |
| `datenmodell/seed.sql` | step 4 — SPECIES and INTERACTION_TYPE; it alone decides which interaction types load |
| `datenmodell/load.py` | step 5 — raw files → tables, in one transaction |
| `datenmodell/views.sql` | step 6 — the 5 views that compute the result |
| `datenmodell/sl_api.sql` | step 7 — `get_sl_partners` and `get_sl_partners_ranked`, the entry point for the researcher |
| `datenmodell/queries.sql` | the 14 target queries (Nr. 1–8) with their documented results |
| `datenmodell/test_constraints.sql` | proves the schema rejects invalid data (31 checks) |
| `datenmodell/test_load.sql` | proves the loaded data, views and both functions (56 checks) |
| `datenmodell/test_load_unit.py` | proves the parsers and ID matching in `load.py` without a database (34 tests) |
| `requirements.txt` | `oracledb`, the only dependency left once the notebook is gone |
| `package.sh` | builds the submission ZIP from the tracked files |
| `.gitignore` | keeps the 1.1 GB of raw data and `.env` out of git |
| `README.md` | the workflow itself |
| `docs/` | the documentation: `DOKUMENTATION.md`, `ERD.md` + `ERD.puml`, `ARBEITSABLAUF.md`, `TODO.md`, `questions.md`, `reports/` |

Removing any one of them breaks a step or removes a deliverable. No file in the tree is unreferenced: a search
for the removed and moved names across every kept file comes back empty, and both Python files were checked
for unused functions and imports with an AST pass — there were none (the apparent hits in
`test_load_unit.py` are the test methods `unittest` discovers).

## Proof that functionality is unchanged

Run on the cleaned tree, after a **full rebuild from the raw data**:

| Step | Result |
|---|---|
| `bash -n` on all three shell scripts, `py_compile` on all Python | clean |
| `./install.sh` | no-op, all raw data present |
| `ddl.sql` | 7 tables |
| `seed.sql` | 6 rows |
| `test_constraints.sql` | **31/31 PASS** |
| `load.py` | 35 s; load report **byte-identical** to the pre-cleanup run (`diff` empty) |
| row counts | GENE 43,704 · GENE_ALIAS 172,447 · PUBLICATION 71 · INTERACTION 107,094 · ORTHOLOGY 34,937 — unchanged |
| `views.sql`, `sl_api.sql` | 5 views, 2 functions, `No errors` |
| `test_load.sql` | **56/56 PASS** |
| `test_load_unit.py` | **34/34 OK** |
| 14 target queries + `get_sl_partners_ranked` | 14 of 15 outputs **byte-identical** to the pre-cleanup run |
| `package.sh` | builds a 26-file, 84 KB ZIP (needs `zip`: `nix-shell -p zip --run ./package.sh`) |

The one output that is not byte-identical is query **8a**, which has no `ORDER BY`: it returned the same two
interactions (BioGRID 2342182 and 2208315) in the other order. Sorting both outputs makes them identical.
A query without `ORDER BY` has no defined row order, so this is the table being rebuilt, not a change in
behaviour.

## Judgement calls

- **Kept although not strictly needed to run:** `clean.sh` (the documented counterpart to `install.sh`),
  `package.sh` (builds the submission), `docs/questions.md` (8 lines), `docs/reports/` (the test-run records),
  and `ERD.puml` next to `ERD.md` — the same diagram in a second format, kept because the task was to keep the
  documentation, and a DBI submission is expected to carry an ERD.
- **`README.md` stayed at the root** rather than moving into `docs/`: it is the entry point, and GitHub renders
  it there.
- **The notebook and HTML report were a visible part of the group's work.** They are gone from the working
  tree, not from the history — if they are part of what gets handed in, restore them with
  `git checkout dfeb99e -- analysis/`.
