# Tasks

## 1. Basis-Views (D1, D6)

- [ ] 1.1 `datenmodell/views.sql` anlegen (Kopf mit Reihenfolge, `CREATE OR REPLACE VIEW`, `DROP`-Kommentar am Ende)
      mit `v_gene_lookup`; verifiziert durch die Szenarien „Altes Symbol“ (H13 → HM13, DFFA) und „Externe ID“ (7298)
- [ ] 1.2 `v_orthology` (beide Richtungen, Typ aus Sicht des Gens: `1:n` ↔ `m:1`); verifiziert durch „Von beiden
      Seiten“ (TYMS/thyA) und „Typ aus Sicht des Gens“ (TALDO1/talB)
- [ ] 1.3 `v_sl_pair` (`counts_as_sl`, `score_max`, `n_evidence`); verifiziert durch „Mehrere Messungen“ und eine
      Zählung: 2.556 menschliche Paare, *E. coli* nur Paare mit Score ≤ −20

## 2. Stütze und Ergebnis (D2–D5)

- [ ] 2.1 `v_sl_support` nach D3 (direkt + über Orthologe, `n_mappings`, `n_evidence`, `support_1to1`, A ≠ B);
      verifiziert durch „Direkt beim Menschen“ (BRCA1–PARP1) und „Über E. coli“ (GALK1–SLC26A11), Zählung 2.556 +
      1.630 Zeilen
- [ ] 2.2 `v_sl_target` nach D4 (beide Richtungen, `probability`, `support_species`, `n_support_1to1`, `n_mappings`,
      `n_evidence`, `target_essential`); verifiziert durch „Bekanntes Paar“, „Beide Richtungen“ und „Gen ohne Treffer“
      (HM13)

## 3. Tests (D7)

- [ ] 3.1 `datenmodell/test_views.sql`: Testdaten in Mensch und *E. coli*, PASS/FAIL für „Score-Grenze“, „Ohne Score
      bei Grenze“, „Paraloge fallen auf ein Gen“, „Nur über m:n“, „Zwei Spezies“ (2/3), „Essentielles Zielgen“, „Neue
      Spezies ändert den Nenner“ (1/4), Prüfung „alle Views VALID“, `ROLLBACK` am Ende; verifiziert, wenn die Ausgabe
      nur `PASS` enthält und danach keine `TEST_`-Zeilen mehr existieren
- [ ] 3.2 Neuaufbau-Lauf `ddl.sql` → `seed.sql` → `views.sql` → `load_data.py` → `test_views.sql`; verifiziert, wenn
      alles fehlerfrei läuft und nur `PASS` ausgegeben wird

## 4. Abfrage und Dokumentation

- [ ] 4.1 Beispielabfrage Name + Taxon → SL-Partner (mit `IN`, Sortierung nach D5) in `README.md` („Abfragen“) und
      `ERD.md` (bisheriges Beispiel mit `=` ersetzen); verifiziert durch „Abfrage aus der README“ (BRCA1, unter 5 s)
- [ ] 4.2 `ERD.md`: Views-Tabelle um `n_support_1to1`/`n_evidence`, Ablauf um `views.sql`, „Offene Punkte“ um den
      Datenstand (0 Paare von Mensch und *E. coli* zugleich, heute überall 1/3; HM13 ohne Treffer); `README.md`: Ablauf
      um `sql views.sql`; `TODO.md`: Views abhaken; verifiziert, wenn die Links auf die Dateien zeigen

## Workflow follow-up

- „Abfrage testen: bekannte Paare (BRCA1/2–PARP1, SMARCA4–SMARCA2) müssen oben stehen“ aus `TODO.md` danach mit dem
  Team bewerten: Heute stehen alle Paare bei 1/3, die Reihenfolge ergibt sich aus den Zusatzspalten.
- `load-raw-data` und `setup-oracle-database` archivieren, dann diesen Change.
