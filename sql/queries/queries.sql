-- =====================================================================================================================
-- SynLet: die Abfragen zum Ziel der Übung - für ein mutiertes menschliches Gen die SL-Partner mit Wahrscheinlichkeit,
-- gestützt auf Belege beim Menschen und über Orthologe aus anderen Spezies.
-- Jede Abfrage ist einzeln ausführbar (in SQL Developer: Cursor hineinsetzen, Strg+Enter).
-- Voraussetzung: schema/ddl.sql -> schema/seed.sql -> load.py -> api/views.sql -> api/sl_api.sql
--
--   1  Datenbestand pro Spezies
--   2  Abbildbarkeit: welche menschlichen SL-Gene und -Paare haben Orthologe?
--   3  Andere Spezies -> Mensch: neue SL-Hypothesen            <- das Ergebnis der Übung
--   4  Im Tiermodell Ratte testbare Paare (beide Gene 1:1)
--   5  Mutiertes Gen -> SL-Partner (sl_api.get_sl_partners)    <- das Ausgabeziel der Übung
--   6  Plausibilität: bekannte klinische Paare
--
-- Die Zahlen unter den Abfragen sind der Stand des Laufs vom 15.12.2026 (BioGRID 5.0.263 / 4.4.225, OMA All.May2026,
-- NCBI-Orthologe vom 15.12.2026). Erklärt werden sie in docs/DOKUMENTATION.md, Abschnitt "Ergebnisse".
-- =====================================================================================================================


-- ---------------------------------------------------------------------------------------------------------------------
-- 1  Datenbestand pro Spezies: Gene, Interaktionen, SL-Paare, Gene mit menschlichem Ortholog
-- ---------------------------------------------------------------------------------------------------------------------
SELECT s.common_name                                                              AS spezies,
       (SELECT COUNT(*) FROM gene g WHERE g.species_id = s.species_id)            AS gene,
       (SELECT COUNT(*) FROM interaction i WHERE i.species_id = s.species_id)     AS interaktionen,
       (SELECT COUNT(*) FROM v_sl_pair p WHERE p.species_id = s.species_id)       AS sl_paare,
       (SELECT COUNT(DISTINCT o.gene_id) FROM v_orthology o
        JOIN species h ON h.species_id = o.ortholog_species_id AND h.ncbi_taxon_id = 9606
        WHERE o.species_id = s.species_id)                                        AS gene_mit_mensch_ortholog
FROM   species s
ORDER  BY s.species_id;
-- Ergebnis: Mensch 21.519 Gene / 12.025 Interaktionen / 2.556 SL-Paare, Ratte 18.270 / 0 / 0 (BioGRID hat für die
--   Ratte keine genetischen Interaktionen, ihre Gene kommen nur über die Orthologe), E. coli 3.915 / 95.069 / 25.187.
--   Mit menschlichem Ortholog: alle 18.270 Ratten-Gene, 485 E. coli-Gene (12 %).


-- ---------------------------------------------------------------------------------------------------------------------
-- 2  Abbildbarkeit: menschliche SL-Gene und -Paare mit Ortholog in jeder anderen Spezies
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606),
sl_pair AS (SELECT gene_a_id, gene_b_id FROM v_sl_pair WHERE species_id = (SELECT species_id FROM human)),
sl_gene AS (SELECT gene_a_id AS gene_id FROM sl_pair UNION SELECT gene_b_id FROM sl_pair)
SELECT s.common_name                                                                         AS zielspezies,
       (SELECT COUNT(*) FROM sl_gene)                                                       AS sl_gene_mensch,
       (SELECT COUNT(*) FROM sl_gene g WHERE EXISTS (SELECT 1 FROM v_orthology o
            WHERE o.gene_id = g.gene_id AND o.ortholog_species_id = s.species_id))          AS gene_mit_ortholog,
       (SELECT COUNT(*) FROM sl_pair)                                                       AS sl_paare_mensch,
       (SELECT COUNT(*) FROM sl_pair p
        WHERE EXISTS (SELECT 1 FROM v_orthology o WHERE o.gene_id = p.gene_a_id AND o.ortholog_species_id = s.species_id)
        AND   EXISTS (SELECT 1 FROM v_orthology o WHERE o.gene_id = p.gene_b_id AND o.ortholog_species_id = s.species_id))
                                                                                             AS paare_beide_mit_ortholog
FROM   species s
WHERE  s.species_id <> (SELECT species_id FROM human)
ORDER  BY s.species_id;
-- Ergebnis: Ratte 2.112 von 2.219 SL-Genen und 2.446 von 2.556 Paaren abbildbar (96 %), E. coli 76 Gene und 2 Paare.
--   Nach E. coli lässt sich also fast nichts übertragen: menschliche SL betrifft vor allem Signalwege und Chromatin.


-- ---------------------------------------------------------------------------------------------------------------------
-- 3  Andere Spezies -> Mensch: menschliche Paare, die NUR von einer anderen Spezies gestützt werden, beim Menschen
--    also noch nicht als SL bekannt sind. Das sind die Hypothesen für neue Experimente.
--    Sortiert nach stärkstem Score der Quellspezies, dann Anzahl Abbildungen.
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606)
SELECT ga.symbol                                    AS gen_a,
       gb.symbol                                    AS gen_b,
       v.min_score                                  AS ecoli_score,
       v.n_source_pairs                             AS ecoli_paare,
       v.n_mappings,
       ga.is_essential                              AS a_essentiell,
       gb.is_essential                              AS b_essentiell,
       (SELECT LISTAGG(e.symbol, ',') WITHIN GROUP (ORDER BY e.symbol) FROM v_orthology o JOIN gene e
          ON e.gene_id = o.ortholog_gene_id WHERE o.gene_id = ga.gene_id AND o.ortholog_species_id = v.support_species_id)
                                                    AS ecoli_orthologe_a,
       (SELECT LISTAGG(e.symbol, ',') WITHIN GROUP (ORDER BY e.symbol) FROM v_orthology o JOIN gene e
          ON e.gene_id = o.ortholog_gene_id WHERE o.gene_id = gb.gene_id AND o.ortholog_species_id = v.support_species_id)
                                                    AS ecoli_orthologe_b
FROM   v_sl_support v
JOIN   species s ON s.species_id = v.support_species_id AND s.ncbi_taxon_id = 83333
JOIN   gene ga   ON ga.gene_id = v.human_gene_a_id
JOIN   gene gb   ON gb.gene_id = v.human_gene_b_id
WHERE  NOT EXISTS (SELECT 1 FROM v_sl_support h
                   WHERE h.human_gene_a_id = v.human_gene_a_id AND h.human_gene_b_id = v.human_gene_b_id
                   AND   h.support_species_id = (SELECT species_id FROM human))
ORDER  BY v.min_score, v.n_mappings DESC, ga.symbol, gb.symbol
FETCH  FIRST 25 ROWS ONLY;
-- Ergebnis: 1.580 Paare (ohne FETCH FIRST), alle aus E. coli, 1.260 davon mit zwei nicht essentiellen Genen.
--   Stärkstes Paar: GK-BOLA1 (E. coli glpK-bolA, Score -21,6). Für die Auswahl sinnvoll:
--   WHERE ga.is_essential = 'N' AND gb.is_essential = 'N'.


-- ---------------------------------------------------------------------------------------------------------------------
-- 4  Im Tiermodell testbar: menschliche SL-Paare, bei denen beide Gene GENAU EIN Ratten-Ortholog haben (1:1)
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606),
rat AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 10116)
SELECT ga.symbol AS gen_a, gb.symbol AS gen_b, ra.symbol AS ratte_a, rb.symbol AS ratte_b,
       p.n_interactions, p.n_publications, ga.is_essential AS a_essentiell, gb.is_essential AS b_essentiell
FROM   v_sl_pair p
JOIN   v_orthology oa ON oa.gene_id = p.gene_a_id AND oa.ortholog_species_id = (SELECT species_id FROM rat)
                     AND oa.n_orthologs = 1
JOIN   v_orthology ob ON ob.gene_id = p.gene_b_id AND ob.ortholog_species_id = (SELECT species_id FROM rat)
                     AND ob.n_orthologs = 1
JOIN   gene ga ON ga.gene_id = p.gene_a_id
JOIN   gene gb ON gb.gene_id = p.gene_b_id
JOIN   gene ra ON ra.gene_id = oa.ortholog_gene_id
JOIN   gene rb ON rb.gene_id = ob.ortholog_gene_id
WHERE  p.species_id = (SELECT species_id FROM human)
ORDER  BY p.n_publications DESC, p.n_interactions DESC, ga.symbol, gb.symbol;
-- Ergebnis: 2.383 der 2.556 Paare, angeführt von KRAS-THOC1 (3 Studien). 714 Paare enthalten KRAS, 646 CSK.


-- ---------------------------------------------------------------------------------------------------------------------
-- 5  Das Ausgabeziel: mutiertes menschliches Gen -> SL-Partner mit Wahrscheinlichkeit und Essentialität.
--    Der Name darf Symbol, Synonym, Entrez- oder UniProt-ID sein, Groß-/Kleinschreibung egal.
-- ---------------------------------------------------------------------------------------------------------------------
SELECT * FROM TABLE(sl_api.get_sl_partners('BRCA1'));
-- Ergebnis: 7 Partner, alle nur vom Menschen gestützt (probability 0,33): PARP1, SETX, TCEA2, TCEANC (nicht
--   essentiell) und SSRP1, SUPT16H, TONSL (essentiell -> als Angriffsziel ungeeignet). PARP1 ist der bekannte
--   klinische Partner von BRCA1 (PARP-Hemmer bei BRCA-mutiertem Brust- und Eierstockkrebs).

SELECT * FROM TABLE(sl_api.get_sl_partners('KRAS')) WHERE target_essential = 'N';
-- Ergebnis: 422 von 774 Partnern. KRAS ist das Köder-Gen der großen Screens und das Gen mit den meisten Partnern.

SELECT * FROM TABLE(sl_api.get_sl_partners('H13'));
-- Ergebnis: 0 Zeilen. H13 wird über GENE_ALIAS zu HM13 aufgelöst, für HM13 gibt es aber keinen SL-Beleg.
--   Ein unbekannter Name bricht mit ORA-20001 ab.

-- Dieselben Partner nach Stärke der Belege beim Menschen sortiert (HTP vor LTP, dann bester Score):
SELECT * FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1'));
-- Ergebnis: dieselben 7 Partner, PARP1 zuerst (HTP, Zelllinie HeLa).


-- ---------------------------------------------------------------------------------------------------------------------
-- 6  Plausibilität: bekannte klinische SL-Paare müssen gefunden werden
-- ---------------------------------------------------------------------------------------------------------------------
SELECT k.gen_a, k.gen_b,
       CASE WHEN t.target_symbol IS NULL THEN 'FEHLT' ELSE 'gefunden' END AS status,
       t.support_species, t.probability, t.n_publications, t.target_essential
FROM  (SELECT 'BRCA1' AS gen_a, 'PARP1' AS gen_b FROM dual UNION ALL
       SELECT 'BRCA2', 'PARP1' FROM dual UNION ALL
       SELECT 'SMARCA4', 'SMARCA2' FROM dual UNION ALL
       SELECT 'ARID1A', 'ARID1B' FROM dual UNION ALL     -- bekannt, laut ARBEITSABLAUF.md nicht in BioGRID
       SELECT 'MTAP', 'PRMT5' FROM dual) k
LEFT  JOIN v_sl_target t ON t.query_symbol = k.gen_a AND t.target_symbol = k.gen_b;
-- Ergebnis: BRCA1-PARP1, BRCA2-PARP1 (2 Studien) und SMARCA4-SMARCA2 gefunden; ARID1A-ARID1B und MTAP-PRMT5 fehlen,
--   wie erwartet: bekannte Paare, die BioGRID nicht enthält -> die Datenbasis ist unvollständig.
