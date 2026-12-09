# Design

## Context

Schema und Daten stehen (`setup-oracle-database`, `load-raw-data`). `datenmodell/ERD.md` beschreibt die 5 Views und die
Wahrscheinlichkeit; dieser Change setzt sie um. Motivation: siehe `proposal.md`, Verhalten: siehe
`specs/sl-target-query`.

Datenstand (gemessen auf der geladenen Datenbank, 2026-12-09):

| | Paare |
|---|---|
| menschliche SL-Paare (MI:2370, MI:2369, MI:2373 ≤ −20) | 2.556 |
| menschliche Paare, über *E. coli*-Orthologe gestützt | 1.630 |
| von beiden gestützt | **0** |
| Ratte | keine SL-Daten |

Heute hat also jedes Paar `probability` 1/3. Das ist ein Datenbefund, kein Fehler der Views, wirkt sich aber auf
die Sortierung aus (D5).

```
 INTERACTION --+--> v_sl_pair (species, a, b, n_evidence)
 INTERACTION_TYPE      |
                       v
 ORTHOLOGY ---> v_orthology (beide Richtungen, Typ aus Sicht des Gens)
                       |
                       v
                 v_sl_support (human A < B, species, n_mappings, n_evidence, support_1to1)
                       |
 SPECIES (Nenner) -----+--> v_sl_target (query -> target, probability, ...)
 GENE (essential) -----+
 GENE, GENE_ALIAS ----------> v_gene_lookup (gene_id, taxon, name, name_type)
```

## Goals / Non-Goals

**Goals:**

- Reines SQL in einem Skript, wiederholbar, ohne Schemaänderung.
- Jede Zahl in `v_sl_target` lässt sich über `v_sl_support` → `v_sl_pair` → `INTERACTION` zurückverfolgen.
- Keine Spezies fest im View-Text: Der Mensch wird über `ncbi_taxon_id = 9606` gefunden, alle anderen Spezies ergeben
  sich aus den Daten.

**Non-Goals:**

- Abfrage-Optimierung über die vorhandenen Indizes hinaus, materialisierte Views.
- Abbildung auf andere Zielspezies als den Menschen.

## Decisions

### D1: Ein Skript `datenmodell/views.sql` mit `CREATE OR REPLACE VIEW`

Wiederholbar, unabhängig von den Daten; Reihenfolge der Views nach Abhängigkeit. Läuft wie die anderen Skripte per
`sqlplus` im Container. *Alternative:* Views in `ddl.sql`. Verworfen: Dann müsste man für eine View-Änderung alle
Daten neu laden.

### D2: Der Mensch als Zielspezies über die Taxonomie-ID

`v_sl_support` und `v_sl_target` beziehen sich auf die Spezies mit `ncbi_taxon_id = 9606` (über einen Join auf
SPECIES, nicht über eine feste `species_id`). Das ist die einzige feste Konstante; sie steht in einer CTE am Anfang
der View.

### D3: `v_sl_support` in zwei Teilen

```
 direct:  v_sl_pair der Zielspezies                -> (A, B, S=Mensch, n_mappings 1, n_evidence, '1:1' = Y)
 mapped:  v_sl_pair jeder anderen Spezies (a, b)
          x v_orthology(a -> A) x v_orthology(b -> B), A <> B
          -> (LEAST(A,B), GREATEST(A,B), S, ...)
 UNION ALL, dann GROUP BY (A, B, S):
          n_mappings   = Anzahl (Quell-Paar, Weg a->A, Weg b->B)
          n_evidence   = Summe der Messungen der Quell-Paare (je Weg gezählt)
          support_1to1 = 'Y', wenn irgendein Weg beide Male Typ '1:1' hat
```

Weil `v_sl_pair` ungerichtet ist (a < b), deckt der Join beide Zuordnungen ab; das Paar wird danach mit
`LEAST`/`GREATEST` normalisiert. `A <> B` verwirft Paraloge, die auf dasselbe menschliche Gen fallen.

### D4: Nenner und Spalten von `v_sl_target`

`probability = n_support_species / (SELECT COUNT(*) FROM species)`, ungerundet (Anzeige rundet). Der Nenner ist
bewusst die Anzahl aller Spezies (entschieden für diesen Change; die Alternative steht in `ERD.md` „Offene Punkte“). Jede Zeile von
`v_sl_support` wird in beide Richtungen entfaltet (`UNION ALL` von (A→B) und (B→A)), dann je (query, target)
aggregiert: `n_support_species`, `support_species = LISTAGG(common_name, ', ') WITHIN GROUP (ORDER BY species_id)`,
`n_support_1to1` (Spezies mit `support_1to1 = 'Y'`), `n_mappings`, `n_evidence`, dazu Symbole beider Gene und
`target_essential` aus GENE.

### D5: `n_support_1to1` und `n_evidence` als Zusatzspalten (kein Gewicht)

Weil heute alle Paare `probability` 1/3 haben, braucht die Liste eine nachvollziehbare zweite Sortierung. Die Views
rechnen dafür nichts in die Wahrscheinlichkeit ein (ERD: keine Gewichte), liefern aber `n_support_1to1` (Ortholog-Typ,
entschieden: alle Typen zählen, `1:1` wird markiert) und `n_evidence` (Anzahl Messungen). Die Beispielabfrage sortiert
`ORDER BY probability DESC, n_support_1to1 DESC, n_evidence DESC`.
*Alternative:* nur `1:1` zählen lassen. Verworfen (Entscheidung): Paraloge sind Hypothesen, aber keine Fehler.

### D6: `v_gene_lookup` als `UNION` aus Symbol und Aliasen

`SELECT gene_id, taxon, symbol, 'SYMBOL'` `UNION` `SELECT gene_id, taxon, value, alias_type` (Duplikate entfernt).
Ein Name kann mehrere Gene treffen (`H13` → HM13, DFFA); die Beispielabfrage nutzt deshalb `IN`, nicht `=` (sonst
ORA-01427). Groß-/Kleinschreibung bleibt wie gespeichert; `ix_gene_symbol` und `ix_gene_alias_value` tragen die Suche.

### D7: Tests mit eigenen Daten in einer Transaktion

`test_views.sql` legt Testgene (Präfix `TEST_`) in Mensch und *E. coli*, SL-Interaktionen und Orthologe an, prüft jede
View über `PASS`/`FAIL` (wie `test_constraints.sql`) und macht am Ende `ROLLBACK`. Das deckt Fälle ab, die die echten
Daten heute nicht haben (zwei Spezies, `m:n`-Weg, neue Spezies im Nenner). Die echten Daten werden in den Tasks mit
den Spec-Szenarien BRCA1, GALK1, H13/HM13 geprüft.

## Risks / Trade-offs

- [Alle Paare haben heute 1/3] → Zusatzspalten (D5) und Dokumentation in `ERD.md`/`README.md`; sobald Ratten-SL-Daten
  oder eine weitere Spezies geladen werden, unterscheidet sich die Wahrscheinlichkeit von selbst.
- [`v_sl_target` rechnet bei jeder Abfrage alles neu] → Auf ~4.200 gestützten Paaren unkritisch; Abnahme: Beispiel-
  abfrage unter 5 s. Wird es langsam, ist eine materialisierte View ein eigener Change.
- [m:n-Orthologe vervielfachen `n_mappings`] → Gewollt als Information; geht nicht in die Wahrscheinlichkeit ein.
- [`ddl.sql` erzeugt Tabellen neu] → Views werden ungültig und kompilieren beim nächsten Zugriff neu; `test_views.sql`
  prüft am Anfang, dass alle Views `VALID` sind bzw. sich kompilieren lassen.

## Migration Plan

`views.sql` nach `ddl.sql`/`seed.sql` ausführen (vor oder nach `load_data.py`). Rückgängig: `DROP VIEW` der 5 Views
(steht als Kommentar am Ende von `views.sql`).
