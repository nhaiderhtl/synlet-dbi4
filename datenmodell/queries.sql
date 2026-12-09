-- =====================================================================================================================
-- SynLet: Insight-Abfragen. Jede Abfrage ist einzeln ausführbar (in SQL Developer: Cursor hineinsetzen, Strg+Enter).
-- Voraussetzung: ddl.sql -> seed.sql -> load.py -> views.sql -> sl_api.sql
--
--   1  Überblick pro Spezies
--   2  Mapping-Bilanz: welche menschlichen SL-Gene und -Paare haben Orthologe?
--   3  E. coli -> Mensch: neue Hypothesen (nur von E. coli gestützt)
--   4  Konserviert? E. coli-Status jedes menschlichen SL-Paars
--   5  Ratte testbar: beide Gene mit genau einem Ratten-Ortholog
--   6  Gen -> SL-Partner (get_sl_partners)
--   7  Plausibilität: bekannte klinische Paare
--   8  Belegkette eines Paars bis zur Veröffentlichung
--
-- "Ergebnis" unter jeder Abfrage: Stand des ersten Laufs (09.12.2026; BioGRID 5.0.263 / 4.4.225, OMA All.May2026).
-- =====================================================================================================================


-- ---------------------------------------------------------------------------------------------------------------------
-- 1  Überblick pro Spezies: Gene, Interaktionen, SL-Paare, Gene mit menschlichem Ortholog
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
-- Ergebnis (3 Zeilen):
--   Mensch   21.434 Gene    2.605 Interaktionen    2.554 SL-Paare (2.216 SL + 349 synthetic growth defect, 11 beides)
--   Ratte    16.326 Gene        0 Interaktionen        0 SL-Paare   16.326 mit menschlichem Ortholog (kommen nur aus OMA)
--   E. coli   3.913 Gene   95.069 Interaktionen   25.187 SL-Paare      463 mit menschlichem Ortholog (12 %)
--   -> Die Ratte hat in BioGRID keine genetischen Interaktionen. E. coli liefert zehnmal mehr SL-Paare als der Mensch,
--      aber nur jedes achte E. coli-Gen hat ein menschliches Ortholog.


-- ---------------------------------------------------------------------------------------------------------------------
-- 2  Mapping-Bilanz: menschliche SL-Gene / -Paare mit Ortholog in jeder anderen Spezies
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
-- Ergebnis (2 Zeilen):
--   Ratte    2.216 SL-Gene, 1.899 mit Ortholog (86 %);  2.554 Paare, 798 mit beiden Genen abbildbar (31 %)
--   E. coli  2.216 SL-Gene,    71 mit Ortholog ( 3 %);  2.554 Paare,   2 mit beiden Genen abbildbar
--   (nur MI:2370: 1.954 Gene, davon 1.681 mit Ratten- und 65 mit E. coli-Ortholog)
--   -> Bei der Ratte haben fast alle Gene ein Ortholog, trotzdem lassen sich nur 31 % der Paare abbilden: Die drei
--      Köder-Gene der großen Screens KRAS (774 Paare), CSK (685) und FBXW7 (122) haben in unseren OMA-Daten kein
--      Ratten-Ortholog. Bei KRAS fehlt es in OMA selbst; bei CSK hat OMA es (CSK_RAT), aber die Haupt-Isoform des
--      menschlichen Proteins ist keiner Entrez-ID zugeordnet (siehe DOKUMENTATION.md, Grenzen).
--   -> Nach E. coli lassen sich nur 2 Paare übertragen: Die meisten menschlichen SL-Gene (Signalwege, Chromatin,
--      DNA-Reparatur-Regulation) haben kein Bakterien-Ortholog.


-- ---------------------------------------------------------------------------------------------------------------------
-- 3  E. coli -> Mensch: menschliche Paare, die NUR von E. coli gestützt werden (beim Menschen nicht als SL bekannt).
--    Hypothesen für neue Experimente. Sortiert nach stärkstem E. coli-Score, dann Anzahl Abbildungen.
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
-- Ergebnis: 1.434 Paare insgesamt (ohne FETCH FIRST), mit 155 menschlichen Genen, alle nur von E. coli gestützt
--   (probability 0,33). Stärkstes Paar: GK-BOLA1 (E. coli glpK-bolA, Score -21,6).
--   1.144 Paare mit zwei nicht essentiellen Genen, 209 mit mindestens einem essentiellen Gen, der Rest unbekannt.
--   Viele Paare entstehen über Genfamilien: AUH, ECHDC2, ECH1 (je 110 Paare) sind Enoyl-CoA-Hydratasen, die alle auf
--   dieselben E. coli-Gene (caiD, fadB, ...) abbilden -> ein E. coli-Paar wird zu vielen menschlichen Paaren.
--   Viele Scores liegen genau bei -20: Die Babu-Studie hat ihre Scores bei -20 abgeschnitten.
--   Für die Auswahl sinnvoll: WHERE ga.is_essential = 'N' AND gb.is_essential = 'N'.


-- ---------------------------------------------------------------------------------------------------------------------
-- 4a Konserviert: menschliche SL-Paare, die zusätzlich von einer anderen Spezies gestützt werden
-- ---------------------------------------------------------------------------------------------------------------------
SELECT query_symbol AS gen_a, target_symbol AS gen_b, support_species, probability, n_mappings
FROM   v_sl_target
WHERE  n_support_species >= 2
AND    query_gene_id < target_gene_id
ORDER  BY probability DESC, n_mappings DESC;
-- Ergebnis: 0 Zeilen. Kein Paar wird von zwei Spezies gestützt (warum: siehe 4b).

-- ---------------------------------------------------------------------------------------------------------------------
-- 4b E. coli-Status jedes menschlichen SL-Paars
--    SL                 Ortholog-Paar in E. coli mit Score <= -20
--    gemessen, nicht SL Ortholog-Paar in E. coli gemessen, aber Score > -20
--    nicht gemessen     beide Gene haben ein E. coli-Ortholog, das Paar wurde aber nie gemessen
--    kein Ortholog      mindestens ein Gen hat kein E. coli-Ortholog
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606),
ecoli AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 83333),
sl_pair AS (SELECT gene_a_id, gene_b_id FROM v_sl_pair WHERE species_id = (SELECT species_id FROM human)),
mapped AS (   -- alle E. coli-Ortholog-Kombinationen eines menschlichen Paars
    SELECT p.gene_a_id, p.gene_b_id,
           LEAST(oa.ortholog_gene_id, ob.ortholog_gene_id)    AS e_a,
           GREATEST(oa.ortholog_gene_id, ob.ortholog_gene_id) AS e_b
    FROM   sl_pair p
    JOIN   v_orthology oa ON oa.gene_id = p.gene_a_id AND oa.ortholog_species_id = (SELECT species_id FROM ecoli)
    JOIN   v_orthology ob ON ob.gene_id = p.gene_b_id AND ob.ortholog_species_id = (SELECT species_id FROM ecoli)
    WHERE  oa.ortholog_gene_id <> ob.ortholog_gene_id
),
status AS (
    SELECT p.gene_a_id, p.gene_b_id,
           CASE
               WHEN EXISTS (SELECT 1 FROM mapped m JOIN v_sl_pair e ON e.gene_a_id = m.e_a AND e.gene_b_id = m.e_b
                            WHERE m.gene_a_id = p.gene_a_id AND m.gene_b_id = p.gene_b_id) THEN 'SL'
               WHEN EXISTS (SELECT 1 FROM mapped m JOIN interaction i ON i.gene_a_id = m.e_a AND i.gene_b_id = m.e_b
                            WHERE m.gene_a_id = p.gene_a_id AND m.gene_b_id = p.gene_b_id) THEN 'gemessen, nicht SL'
               -- beide Gene haben ein Ortholog (auch wenn es dasselbe E. coli-Gen ist: dann nicht als Paar messbar)
               WHEN EXISTS (SELECT 1 FROM v_orthology o WHERE o.gene_id = p.gene_a_id
                            AND o.ortholog_species_id = (SELECT species_id FROM ecoli))
                AND EXISTS (SELECT 1 FROM v_orthology o WHERE o.gene_id = p.gene_b_id
                            AND o.ortholog_species_id = (SELECT species_id FROM ecoli)) THEN 'nicht gemessen'
               ELSE 'kein Ortholog'
           END AS ecoli_status
    FROM   sl_pair p
)
SELECT ecoli_status, COUNT(*) AS paare
FROM   status
GROUP  BY ecoli_status
ORDER  BY paare DESC;
-- Ergebnis (2 Zeilen):  kein Ortholog 2.552   nicht gemessen 2   (gemessen, nicht SL: 0   SL: 0)
--   -> Konservierte SL lässt sich mit diesen Daten nicht zeigen: Nur 2 menschliche SL-Paare haben überhaupt auf beiden
--      Seiten ein E. coli-Ortholog (ME3-ME2 und ALDH2-RPL11), und keines davon wurde in den E. coli-Screens gemessen.
--      ME3 und ME2 bilden sogar auf dasselbe E. coli-Gen ab und sind dort gar nicht als Paar messbar.


-- ---------------------------------------------------------------------------------------------------------------------
-- 5  Ratte testbar: menschliche SL-Paare, bei denen beide Gene GENAU EIN Ratten-Ortholog haben (1:1)
--    -> Hypothesen, die sich im Tiermodell Ratte prüfen ließen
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
-- Ergebnis: 766 Paare (von 2.554), angeführt von ATR-PRIM1, ATR-RAD17, EGFR-TP53, PARP1-BRCA2 (je 2 Studien).
--   Ratten-Symbole ohne Eintrag in den BioGRID-Rattendaten stammen aus OMA (UniProt-Name ohne "_RAT", UniProt-
--   Accession oder Ensembl-ID), z.B. TYSY statt Tyms, Q66MH4 statt Brca2.


-- ---------------------------------------------------------------------------------------------------------------------
-- 6  Gen -> SL-Partner: die Abfrage für "Patientin mit mutiertem Gen X"
-- ---------------------------------------------------------------------------------------------------------------------
SELECT * FROM TABLE(get_sl_partners('BRCA1'));
-- Ergebnis: 7 Partner, alle nur vom Menschen gestützt (probability 0,33): PARP1, SETX, TCEA2, TCEANC (nicht
--   essentiell) und SSRP1, SUPT16H, TONSL (essentiell -> als Angriffsziel ungeeignet).

SELECT * FROM TABLE(get_sl_partners('KRAS')) WHERE target_essential = 'N';
-- Ergebnis: 422 von 774 Partnern. KRAS ist das Köder-Gen der großen Screens (DLD-1, HCT116) und das Gen mit den
--   meisten Partnern (vor CSK 685, TP53 153, FBXW7 122, ETAA1 120).

SELECT * FROM TABLE(get_sl_partners('H13'));
-- Ergebnis: 0 Zeilen. H13 wird zu HM13 aufgelöst, für HM13 gibt es aber weder beim Menschen noch über Orthologe
--   einen SL-Beleg. Ein unbekannter Name bricht mit ORA-20001 ab.


-- ---------------------------------------------------------------------------------------------------------------------
-- 7  Plausibilität: bekannte klinische SL-Paare müssen gefunden werden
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
-- Ergebnis (5 Zeilen): BRCA1-PARP1, BRCA2-PARP1 (2 Studien), SMARCA4-SMARCA2 gefunden; ARID1A-ARID1B und MTAP-PRMT5
--   fehlen, wie erwartet: bekannte SL-Paare, die BioGRID nicht enthält -> die Datenbasis ist unvollständig.


-- ---------------------------------------------------------------------------------------------------------------------
-- 8a Belegkette BRCA1-PARP1: stützende Spezies -> Interaktion -> Veröffentlichung
-- ---------------------------------------------------------------------------------------------------------------------
SELECT s.common_name AS spezies, ga.symbol AS gen_a, gb.symbol AS gen_b, t.name AS interaktionsart,
       i.source_record_id AS biogrid_id, i.throughput, i.cell_line, p.pubmed_id, p.first_author, p.pub_year
FROM   interaction i
JOIN   interaction_type t ON t.type_id = i.type_id
JOIN   species s ON s.species_id = i.species_id
JOIN   gene ga ON ga.gene_id = i.gene_a_id
JOIN   gene gb ON gb.gene_id = i.gene_b_id
LEFT   JOIN publication p ON p.publication_id = i.publication_id
WHERE  (ga.symbol, gb.symbol) IN (('BRCA1', 'PARP1'), ('PARP1', 'BRCA1'));
-- Ergebnis: 1 Interaktion: BioGRID 2342182, synthetic lethality, HTP, Zelllinie HeLa, PubMed 27453043 (Srivas R, 2016).

-- ---------------------------------------------------------------------------------------------------------------------
-- 8b Belegkette eines nur von E. coli gestützten Paars: menschliches Paar -> E. coli-Orthologe -> E. coli-Messung
--    -> Veröffentlichung. Paar oben in 'gen_a'/'gen_b' eintragen (z.B. aus Abfrage 3).
-- ---------------------------------------------------------------------------------------------------------------------
WITH paar AS (
    SELECT v.human_gene_a_id, v.human_gene_b_id, v.support_species_id
    FROM   v_sl_support v
    JOIN   species s ON s.species_id = v.support_species_id AND s.ncbi_taxon_id = 83333
    ORDER  BY v.min_score, v.n_mappings DESC
    FETCH  FIRST 1 ROWS ONLY                 -- stärkstes Paar aus Abfrage 3; alternativ über Symbole filtern
)
SELECT ha.symbol AS mensch_a, hb.symbol AS mensch_b, ea.symbol AS ecoli_a, eb.symbol AS ecoli_b,
       i.score, i.source_record_id AS biogrid_id, pub.pubmed_id, pub.first_author, pub.pub_year
FROM   paar
JOIN   v_orthology oa ON oa.gene_id = paar.human_gene_a_id AND oa.ortholog_species_id = paar.support_species_id
JOIN   v_orthology ob ON ob.gene_id = paar.human_gene_b_id AND ob.ortholog_species_id = paar.support_species_id
JOIN   interaction i  ON i.gene_a_id = LEAST(oa.ortholog_gene_id, ob.ortholog_gene_id)
                     AND i.gene_b_id = GREATEST(oa.ortholog_gene_id, ob.ortholog_gene_id)
JOIN   gene ha ON ha.gene_id = paar.human_gene_a_id
JOIN   gene hb ON hb.gene_id = paar.human_gene_b_id
JOIN   gene ea ON ea.gene_id = oa.ortholog_gene_id
JOIN   gene eb ON eb.gene_id = ob.ortholog_gene_id
LEFT   JOIN publication pub ON pub.publication_id = i.publication_id
ORDER  BY i.score;
-- Ergebnis: GK-BOLA1 <- E. coli glpK-bolA, Score -21,63, BioGRID 1376320, PubMed 24586182 (Babu M, 2014).
