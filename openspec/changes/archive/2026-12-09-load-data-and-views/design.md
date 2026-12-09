# Design

## Context

- Schema und Referenzdaten: `datenmodell/ddl.sql`, `seed.sql` (Change `setup-oracle-database`). Geschrieben, aber noch
  auf keiner Instanz ausgeführt. Lokal läuft Colima, das Image `gvenzl/oracle-free:23-slim-faststart` ist geladen.
- Rohdaten aus `install.sh` (Spalten geprüft am 09.12.2026):

| Datei | Wofür | Schlüssel |
|---|---|---|
| `BIOGRID-SYSTEM-LATEST.tab3/…Synthetic_Lethality-5.0.263…` | Mensch SL (MI:2370), Symbole + Synonyme der SL-Gene, Zelllinie aus `Qualifications` | Entrez |
| `BIOGRID-ORGANISM-4.4.225.mitab/…Homo_sapiens…` (~1 GB) | Symbole + Synonyme aller menschlichen Gene, MI:2369 (353 Zeilen) | Entrez |
| `BIOGRID-ORGANISM-4.4.225.mitab/…Escherichia_coli_K12_W3110…` | *E. coli* MI:2373 (97.586 Zeilen, Score in `Confidence Values`) | UniProt aus `Alt IDs` |
| `BIOGRID-ORGANISM-4.4.225.mitab/…Rattus_norvegicus…` | nur Symbole der Ratte (keine SL) | Entrez |
| `OMA-Orthology/OMA-Pairs-HUMAN-RATNO.csv` | Orthologe Mensch ↔ Ratte | Entrez ↔ Entrez |
| `OMA-Orthology/OMA-Pairs-HUMAN-ECOLI.csv` | Orthologe Mensch ↔ *E. coli* | Entrez ↔ UniProt-Name |
| `ID-Mapping/UniProt-ECOLI-MG1655.tsv` | UniProt-Name → Accession, Symbol | Brücke |
| `Essentiality/G-HumanEssential.tsv` | `is_essential` Mensch (1.511 / 17.017) | Entrez |

- Die Zelllinien-Erkennung (Regex-Liste `CELL_LINES`) existiert schon im Notebook und wird übernommen.
- Motivation und Kennzahlen: siehe `proposal.md`.

```
 Rohdaten ──► load.py ──────────────► GENE, GENE_ALIAS, PUBLICATION, INTERACTION, ORTHOLOGY
   (lesen,    1. alles parsen           (SPECIES, INTERACTION_TYPE kommen aus seed.sql)
    prüfen)   2. IDs vergeben                         │
              3. DELETE + INSERT, 1 Transaktion       ▼
                                          views.sql: v_gene_lookup, v_orthology, v_sl_pair
                                                     └► v_sl_support └► v_sl_target
                                                              │
                                          test_load.sql (PASS/FAIL)   queries.sql (Insights)
```

## Goals / Non-Goals

**Goals:**

- Ein Befehl lädt alles neu; bei einem Fehler bleibt der vorherige Datenstand erhalten.
- Jede übersprungene Zeile wird gezählt und mit Grund ausgegeben, damit Verluste beim ID-Abgleich sichtbar sind.
- Die Views halten sich genau an `ERD.md`; zusätzliche Spalten nur, wenn sie zum Sortieren der Insights nötig sind.

**Non-Goals:**

- Inkrementelles Laden, Laden einzelner Spezies, Performance-Tuning der Views (Datenmengen < 200.000 Zeilen).
- Andere *E. coli*-Organismusdateien als W3110 (die übrigen enthalten keine genetischen Interaktionen in nennenswerter
  Menge).

## Decisions

### D1: Python mit `python-oracledb` statt SQL*Loader oder External Tables

Das Parsen (MITAB-Felder wie `uniprot/swiss-prot:P18196`, Score aus `score:-23.1`, UniProt-Brücke, Regex für
Zelllinien) ist in Python einfach und steht teils schon im Notebook. `python-oracledb` im Thin-Modus braucht keinen
Oracle-Client, läuft mit dem vorhandenen `.venv`. Einfügen mit `executemany` in Blöcken.
*Alternative:* CSVs erzeugen + SQL*Loader. Verworfen: zusätzlicher Schritt und Client-Installation.
*Alternative:* External Tables. Verworfen: Dateien müssten auf dem DB-Server liegen.

### D2: Erst alles parsen, dann in einer Transaktion schreiben

`load.py` liest zuerst alle Dateien in Python-Strukturen, prüft, dass alle Dateien da sind, vergibt `gene_id`,
`publication_id`, `interaction_id`, `orthology_id` selbst (geht dank `IDENTITY BY DEFAULT ON NULL`) und schreibt dann:
`DELETE` in Abhängigkeitsreihenfolge (ORTHOLOGY, INTERACTION, PUBLICATION, GENE_ALIAS, GENE), danach `INSERT`s,
am Ende ein `COMMIT`. Bei jedem Fehler `ROLLBACK`.
*Alternative:* `TRUNCATE`. Verworfen: Oracle verweigert `TRUNCATE` auf Tabellen mit aktiven Fremdschlüsseln
(ORA-02266) und es lässt sich nicht zurückrollen.
*Alternative:* `ddl.sql` vor jedem Laden. Verworfen: würde auch die Seed-Daten löschen.

### D3: Welche Gene angelegt werden

Alle Gene, die in einer geladenen Interaktion oder einer geladenen OMA-Zeile vorkommen, beim Menschen zusätzlich alle
Gene aus der Mensch-MITAB und der Essentialitätsliste (sonst fände `v_gene_lookup` z.B. HM13 nicht, und
`is_essential` wäre nur für einen Teil der Liste gesetzt). Der Schlüssel beim Parsen ist
`(Spezies, externe ID)`: Entrez für Mensch/Ratte, UniProt-Accession für *E. coli*. Ratten-Gene, die in OMA keine
Entrez-ID haben (betrifft die Orthologe von 230 menschlichen SL-Genen), werden über ihre OMA-ID geführt; mit
Entrez allein hätten nur 1.451 statt 1.681 SL-Gene ein Ratten-Ortholog.

| Feld | Mensch | Ratte | *E. coli* |
|---|---|---|---|
| `symbol` | erste `entrez gene/locuslink:`-Angabe in `Alt IDs` der Mensch-MITAB bzw. `Official Symbol` der SL-Datei | Ratten-MITAB, sonst OMA-Canonical-ID ohne `_RAT` | `Gene Names (primary)` aus der UniProt-Tabelle, sonst BioGRID |
| Ersatz, wenn nichts gefunden | OMA-Canonical-ID | OMA-Canonical-ID | UniProt-Accession |
| Aliase | ENTREZ, SYNONYM (MITAB `(gene name synonym)` + SL-Datei), UNIPROT (Swiss-Prot), OMA | ENTREZ, OMA | UNIPROT, ENTREZ (beide Stämme), OMA, SYNONYM (b-Nummer) |
| `is_essential` | aus `G-HumanEssential.tsv` | NULL | NULL |

Doppelte Aliase und Synonyme gleich dem Symbol werden verworfen; Werte werden auf die Spaltenlänge geprüft.
*Alternative:* nur Gene aus SL-Paaren und ihre Orthologe. Verworfen: Regel ist schwerer zu prüfen, und `v_gene_lookup`
soll auch Gene ohne SL finden (z.B. HM13).

### D4: *E. coli* über UniProt, Stämme zusammengeführt

BioGRID-Taxid 316407 (W3110) wird auf Spezies 83333 abgebildet. Gen-Schlüssel ist die Swiss-Prot-Accession aus den
`Alt IDs`; Zeilen ohne Accession (2.517) werden übersprungen und gezählt. OMA (MG1655) liefert UniProt-Namen
(`THYA_ECOLI`), die über `UniProt-ECOLI-MG1655.tsv` zur Accession werden.

### D5: Interaktionen

| Quelle | Filter | `type_id` | `score` | `throughput` | `cell_line` |
|---|---|---|---|---|---|
| SL-Datei | `Organism ID` A und B = 9606 | MI:2370 | NULL (`-`) | High → `HTP`, Low → `LTP`, beides → NULL | Regex auf `Qualifications`, mehrere kommagetrennt |
| Mensch-MITAB | Taxid A und B = 9606, `MI:2369` | MI:2369 | NULL | NULL | NULL |
| *E. coli*-MITAB | Taxid A und B = 316407, `MI:2373` | MI:2373 | aus `score:` | NULL | NULL |

Paare werden nach `gene_id` sortiert, Selbst-Paare übersprungen. `source_record_id` = BioGRID Interaction ID
(SL-Datei Spalte 1, MITAB `biogrid:` in `Interaction Identifiers`). Taucht eine ID doppelt auf, zählt die erste.
Typ-IDs werden über `psi_mi_code` aus INTERACTION_TYPE gelesen, nicht fest kodiert.

### D6: Veröffentlichungen

SL-Datei: `PUBMED:12686605` → `pubmed_id`, `Goehring AS (2003)` → `first_author`, `pub_year`. MITAB: `pubmed:` aus
`Publication Identifiers`, Autor/Jahr aus `Publication 1st Author`. Eine Zeile pro PubMed-ID; ohne PubMed-ID bleibt
`publication_id` leer.

### D7: Orthologe

OMA Mensch ↔ Ratte über beide Entrez-Spalten, Mensch ↔ *E. coli* über Entrez ↔ UniProt-Name → Accession. Zeilen mit
leerer oder nicht auflösbarer ID werden gezählt und übersprungen, doppelte Genpaare zusammengefasst (ein OMA-Protein
kann mehrere Entrez-IDs haben). Gespeichert mit `species_id_1 < species_id_2`. Der OMA-Typ (`1:1`, `1:n`, …) wird
nicht gespeichert, weil das ERD keine Spalte dafür hat; `v_orthology` leitet die Vielfachheit durch Zählen ab.

### D8: Views

- `v_gene_lookup`: `symbol` UNION `gene_alias.value`, zusätzlich `UPPER(name)` als Suchspalte.
- `v_orthology`: ORTHOLOGY in beiden Richtungen (`UNION ALL`), dazu
  `COUNT(*) OVER (PARTITION BY gene_id, ortholog_species_id) AS n_orthologs`.
- `v_sl_pair`: INTERACTION ⋈ INTERACTION_TYPE mit der Regel aus dem ERD, `GROUP BY species_id, gene_a_id, gene_b_id`
  mit `n_interactions`, `n_publications`, `min_score`.
- `v_sl_support`: (a) menschliche Paare aus `v_sl_pair` (`n_mappings = 1`); (b) SL-Paare anderer Spezies, beide Gene
  über `v_orthology` auf menschliche Gene abgebildet, menschliches Paar mit `LEAST/GREATEST` sortiert,
  `GROUP BY` menschliches Paar und Spezies, `n_mappings = COUNT(*)`, dazu `min_score` der Quellpaare.
- `v_sl_target`: `v_sl_support` in beide Richtungen aufgeklappt, `GROUP BY query_gene_id, target_gene_id`:
  `COUNT(DISTINCT species_id)`, `LISTAGG(DISTINCT common_name, ', ')` (bei Oracle < 19 über eine Unterabfrage),
  `probability = n_support_species / (SELECT COUNT(*) FROM species)`, `SUM(n_mappings)`, `n_publications` des
  menschlichen Paars, `min_score`, `target_essential`. Die letzten drei sind Zusatzspalten zum Sortieren.

### D9: Sortierung der Insights

Weil jedes Paar derzeit von höchstens einer Spezies gestützt wird (siehe `proposal.md`), sortieren alle Abfragen nach
`probability DESC`, dann `n_publications DESC`, `n_mappings DESC`, `min_score ASC`. Gewichte kommen nicht in die
Views (ERD-Prinzip 4).

### D10: Verbindung und Prüfung

Verbindung über Umgebungsvariablen `SYNLET_DB_DSN`, `SYNLET_DB_USER`, `SYNLET_DB_PASSWORD` (optional aus einer nicht
committeten `.env`). `test_load.sql` prüft wie `test_constraints.sql` mit `PASS`/`FAIL` über `DBMS_OUTPUT`: Zeilenzahlen
mit Toleranz, keine doppelten externen IDs, H13 → HM13, die drei bekannten Paare, BRCA1 → PARP1 in `v_sl_target`.

### D11: Oracle-Instanz

Empfehlung: lokal `gvenzl/oracle-free` (Oracle 23ai Free) in Docker über Colima. Geht schnell, jedes Teammitglied hat
dasselbe Setup, und das Neuladen stört niemanden. Der Schulserver geht genauso; es ändert sich nur der DSN (D10).

### D12: `get_sl_partners` als Pipelined Table Function

`sl_api.sql` legt einen Objekttyp `t_sl_partner` (eine Ergebniszeile), einen Tabellentyp `t_sl_partner_tab` und die
Funktion `get_sl_partners(p_gene_name VARCHAR2) RETURN t_sl_partner_tab PIPELINED` an. Sie sucht in `v_gene_lookup`
(`UPPER(name) = UPPER(p_gene_name)`, Taxon 9606), wirft bei keinem Treffer `RAISE_APPLICATION_ERROR(-20001, …)` mit
dem Namen und liefert für alle Treffer die Zeilen aus `v_sl_target` in der Reihenfolge aus D9. Die Logik bleibt in
der View; die Funktion ist nur der Einstieg für die Wissenschaftlerin.
*Alternative:* Prozedur mit `SYS_REFCURSOR`. Verworfen: Ergebnis lässt sich nicht in SQL weiterfiltern oder joinen.
*Alternative:* SQL-Macro (`SQL_MACRO(TABLE)`). Verworfen: erst ab Oracle 19.7/21c, die Schulserver-Version ist
unbekannt. *Alternative:* nur die View. Verworfen: Die Angabe verlangt „queries/procedures“, und der Aufruf mit einem
Gennamen ist für Laien einfacher als der Join über `v_gene_lookup`.

### D13: Projekt-Dokumentation `DOKUMENTATION.md`

Ein Dokument im Wurzelordner, das auf die bestehenden Dateien verweist, statt sie zu wiederholen:

1. Aufgabe und Ergebnis in einem Absatz.
2. Datenquellen mit Versionen und Download-Datum (BioGRID 5.0.263 / 4.4.225, OMA `All.May2026`, SNAP, UniProt).
3. Annahmen (aus `ARBEITSABLAUF.md` „Versionen und Annahmen“, `ERD.md` „Offene Punkte“).
4. Entscheidungen mit Begründung (Kurzfassung der Designprinzipien in `ERD.md` und D1–D12, mit Links).
5. Ergebnisse: die Kennzahlen aus `queries.sql` (Mapping-Bilanz, *E. coli* → Mensch, keine Überlappung) und was sie
   bedeuten.
6. Bedienung: Reihenfolge der Skripte.
7. Verantwortlichkeiten: Tabelle Person → Aufgaben. Vorbefüllt aus `git log` (Autoren `nhaiderhtl`, `jbrunnerhtl`,
   `Julian Mostbauer`/`julian`), **vom Team zu bestätigen**, weil die Commit-Historie die Arbeitsteilung nicht
   vollständig zeigt.
8. Offene Fragen an die Auftraggeberin.

### D14: Abgabe-ZIP über `package.sh`

`package.sh` packt `git ls-files` (also nur versionierte Dateien: Skripte, SQL, Doku, Notebook, Bericht, Ergebnis-CSVs)
in `synlet-dbi4-abgabe.zip`. Rohdaten (~1,1 GB), `.venv`, `.idea` und `openspec/` bleiben draußen; `install.sh`
lädt die Rohdaten nach. Das Skript bricht ab, wenn es nicht committete Änderungen gibt, damit das ZIP dem Stand im Repo
entspricht.
*Alternative:* Rohdaten mitpacken. Verworfen, solange die Auftraggeberin es nicht verlangt (siehe Open Questions).

## Risks / Trade-offs

- [Alle Kandidaten haben `probability = 0.33`, die Zahl unterscheidet nichts] → Sortierung nach D9; im Team besprechen,
  ob der Nenner auf „Spezies, in denen beide Gene ein Ortholog haben“ geändert wird (wäre eine ERD-Änderung, eigener
  Change).
- [BioGRID-Versionen gemischt: SL-Datei 5.0.263, Organismus-Dateien 4.4.225] → MI:2369 kommt nur aus 4.4.225, MI:2370
  nur aus 5.0.263, also keine doppelten Messungen über Versionen; gleiche Interaction-IDs sind über D5 abgefangen.
- [Mensch-MITAB ist ~1 GB, Laden dauert Minuten] → Datei nur einmal zeilenweise lesen, nur benötigte Spalten
  auswerten; Fortschritt ausgeben.
- [OMA ist streng, nur 463 *E. coli*-Gene haben ein menschliches Ortholog] → Bilanz in `queries.sql` sichtbar machen;
  eggNOG bleibt optional (`TODO.md`).
- [1:n-Orthologe vervielfachen Abbildungen] → `n_mappings` und `n_orthologs` zeigen es an, die Wahrscheinlichkeit
  bleibt unberührt.
- [`symbol` ist nicht eindeutig, z.B. bei Ersatzwerten] → Suche läuft über `v_gene_lookup` mit Spezies; Abfragen
  geben immer `gene_id` mit aus.
- [Zahlen in den Specs stammen aus der Python-Vorab-Auswertung] → Toleranzen in `test_load.sql`; weicht eine Zahl stark
  ab, ist zuerst der ID-Abgleich zu prüfen.

## Migration Plan

1. Oracle-Instanz bereitstellen, `ddl.sql` → `seed.sql` → `test_constraints.sql` (offene Tasks aus
   `setup-oracle-database`).
2. `pip install -r requirements.txt`, Umgebungsvariablen setzen, `python datenmodell/load.py`.
3. `@datenmodell/views.sql`, `@datenmodell/sl_api.sql`, `@datenmodell/test_load.sql` (nur `PASS`), dann
   `queries.sql`.

Rückgängig: `load.py` rollt bei Fehlern selbst zurück. Views entfernen mit `DROP VIEW`; Daten entfernen durch erneutes
`ddl.sql` + `seed.sql`.

## Open Questions

- Schulserver oder lokale Instanz (D11)? Ändert nur den DSN.
- Sollen die Rohdaten ins Abgabe-ZIP (D14)? Ändert nur, was `package.sh` mitnimmt. Frage an die Auftraggeberin.
- Wer hat was gemacht (D13)? Vom Team auszufüllen.
- Soll der Nenner der Wahrscheinlichkeit geändert werden? Betrifft das ERD, nicht diesen Change; die Views sind so
  gebaut, dass sich nur `v_sl_target` ändern müsste.
