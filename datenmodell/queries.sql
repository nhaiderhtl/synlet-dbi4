-- =====================================================================================================================
-- SynLet: Insight-Abfragen. Jede Abfrage ist einzeln ausführbar (in SQL Developer: Cursor hineinsetzen, Strg+Enter).
-- Voraussetzung: ddl.sql -> seed.sql -> load.py -> views.sql -> sl_api.sql
--
--   1  Überblick pro Spezies
--   2  Mapping-Bilanz: welche menschlichen SL-Gene und -Paare haben Orthologe?
--      2b Herkunft der Orthologe (OMA, NCBI), 2c Widersprüche zwischen OMA und NCBI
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
--   Mensch   21.519 Gene   12.025 Interaktionen    2.556 SL-Paare (2.216 SL + 349 synthetic growth defect, 11 beides,
--                                                  + 2 negativ genetisch mit Score <= -20)
--   Ratte    18.270 Gene        0 Interaktionen        0 SL-Paare   18.270 mit menschlichem Ortholog (OMA + NCBI)
--   E. coli   3.915 Gene   95.069 Interaktionen   25.187 SL-Paare      485 mit menschlichem Ortholog (12 %)
--   -> Die Ratte hat in BioGRID keine genetischen Interaktionen; ihre Gene kommen nur über die Orthologe in die
--      Datenbank. E. coli liefert zehnmal mehr SL-Paare als der Mensch, aber nur jedes achte E. coli-Gen hat ein
--      menschliches Ortholog.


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
--   Ratte    2.219 SL-Gene, 2.112 mit Ortholog (95 %);  2.556 Paare, 2.446 mit beiden Genen abbildbar (96 %)
--   E. coli  2.219 SL-Gene,    76 mit Ortholog ( 3 %);  2.556 Paare,     2 mit beiden Genen abbildbar
--   (nur MI:2370: 1.954 Gene, davon 1.858 mit Ratten- und 68 mit E. coli-Ortholog; 2.119 von 2.216 Paaren abbildbar)
--   -> Mit OMA allein (load.py --no-ncbi) waren es bei der Ratte nur 33 % der Paare (844): Die Köder-Gene der großen Screens KRAS
--      (774 Paare), CSK (685) und FBXW7 (122) hatten kein Ratten-Ortholog. Bei KRAS fehlt es in OMA selbst, bei CSK
--      und FBXW7 ist die Haupt-Isoform des menschlichen Proteins in OMA keiner Entrez-ID zugeordnet. Die NCBI-Orthologe
--      schließen beide Lücken (siehe 2b und DOKUMENTATION.md). Ohne Ratten-Ortholog bleiben nur Gene mit höchstens
--      2 Paaren (z.B. MIA2, PSKH2, KLRF1).
--   -> Nach E. coli lassen sich nur 2 Paare übertragen: Die meisten menschlichen SL-Gene (Signalwege, Chromatin,
--      DNA-Reparatur-Regulation) haben kein Bakterien-Ortholog.


-- ---------------------------------------------------------------------------------------------------------------------
-- 2b Herkunft der Orthologe: welche Quelle liefert welche Mensch-Ortholog-Paare?
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606),
sl_gene AS (SELECT gene_a_id AS gene_id FROM v_sl_pair WHERE species_id = (SELECT species_id FROM human)
            UNION SELECT gene_b_id FROM v_sl_pair WHERE species_id = (SELECT species_id FROM human))
SELECT s.common_name                                                              AS zielspezies,
       o.sources                                                                  AS quellen,
       COUNT(*)                                                                   AS ortholog_paare,
       COUNT(CASE WHEN o.gene_id IN (SELECT gene_id FROM sl_gene) THEN 1 END)    AS davon_mit_sl_gen
FROM   v_orthology o
JOIN   species s ON s.species_id = o.ortholog_species_id
WHERE  o.species_id = (SELECT species_id FROM human)
GROUP  BY s.species_id, s.common_name, o.sources
ORDER  BY s.species_id, o.sources;
-- Ergebnis (4 Zeilen):
--   Ratte    NCBI        3.195 Paare (387 mit SL-Gen)    nur NCBI, z.B. KRAS-Kras, CSK-Csk
--   Ratte    NCBI, OMA  13.717 Paare (1.677 mit SL-Gen)  beide Quellen einig
--   Ratte    OMA         3.311 Paare (171 mit SL-Gen)    nur OMA (meist 1:n, Genkopien)
--   E. coli  OMA           997 Paare (114 mit SL-Gen)    NCBI hat keine Bakterien
--   -> Wo beide Quellen ein Ortholog nennen, stimmen sie fast immer überein. NCBI ergänzt vor allem Gene, die OMA
--      verliert; OMA ergänzt zusätzliche Kopien (1:n).


-- ---------------------------------------------------------------------------------------------------------------------
-- 2c Widersprüche: menschliche Gene, bei denen OMA und NCBI verschiedene Ratten-Gene nennen (keine Überschneidung)
-- ---------------------------------------------------------------------------------------------------------------------
WITH human AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 9606),
rat AS (SELECT species_id FROM species WHERE ncbi_taxon_id = 10116),
hr AS (SELECT gene_id_1 AS h, gene_id_2 AS r, source FROM orthology
       WHERE species_id_1 = (SELECT species_id FROM human) AND species_id_2 = (SELECT species_id FROM rat))
SELECT g.symbol                                                                   AS mensch,
       (SELECT LISTAGG(gr.symbol, ', ') WITHIN GROUP (ORDER BY gr.symbol)
        FROM hr x JOIN gene gr ON gr.gene_id = x.r WHERE x.h = n.h AND x.source = 'OMA') AS ratte_oma,
       gn.symbol                                                                  AS ratte_ncbi,
       (SELECT COUNT(*) FROM v_sl_pair p WHERE n.h IN (p.gene_a_id, p.gene_b_id)) AS sl_paare
FROM   hr n
JOIN   gene g  ON g.gene_id  = n.h
JOIN   gene gn ON gn.gene_id = n.r
WHERE  n.source = 'NCBI'
AND    EXISTS     (SELECT 1 FROM hr o WHERE o.h = n.h AND o.source = 'OMA')
AND    NOT EXISTS (SELECT 1 FROM hr o WHERE o.h = n.h AND o.r = n.r AND o.source = 'OMA')
ORDER  BY sl_paare DESC, g.symbol;
-- Ergebnis: 83 Gene, davon 10 mit SL-Paaren (TRAPPC2L, TUBA1B je 2; A1BG, ALDOA, IFI27, KIAA0101, PLP2, RGCC, SEC61G,
--   UQCR11).
--   Fast immer nennt OMA eine Genkopie oder ein Pseudogen der Ratte (TUBA1B -> Tuba1a, RGCC -> Rgccl1,
--   GAPDH -> Mir100hgl), NCBI das gleichnamige Gen (Tuba1b, Rgcc, Gapdh). Beide Zuordnungen bleiben gespeichert;
--   die Gene haben damit n_orthologs >= 2 und zählen in Abfrage 5 nicht als eindeutig.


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
-- Ergebnis: 1.580 Paare insgesamt (ohne FETCH FIRST), mit 162 menschlichen Genen, alle nur von E. coli gestützt
--   (probability 0,33). Stärkstes Paar: GK-BOLA1 (E. coli glpK-bolA, Score -21,6).
--   1.260 Paare mit zwei nicht essentiellen Genen, 216 mit mindestens einem essentiellen Gen, der Rest unbekannt.
--   Viele Paare entstehen über Genfamilien: AUH, ECHDC2, ECH1 (je 113 Paare) sind Enoyl-CoA-Hydratasen, die alle auf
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
-- Ergebnis (2 Zeilen):  kein Ortholog 2.554   nicht gemessen 2   (gemessen, nicht SL: 0   SL: 0)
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
-- Ergebnis: 2.383 Paare (von 2.556; mit OMA allein waren es 812), angeführt von KRAS-THOC1 (3 Studien), dann
--   ANAPC10-KRAS, ANAPC4-KRAS, ATR-PRIM1, ATR-RAD17, BCAS2-KRAS (je 2). 714 Paare enthalten KRAS, 646 CSK.
--   Die Ratten-Symbole kommen aus NCBI gene_info (Kras, Tyms, Brca2); nur Ratten-Gene ohne Entrez-ID tragen noch
--   die OMA-Kennung (UniProt-Name, Accession oder Ensembl-ID).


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
-- Ergebnis: 2 Interaktionen: BioGRID 2342182, synthetic lethality, HTP, Zelllinie HeLa, PubMed 27453043 (Srivas R,
--   2016), und BioGRID 2208315, negative genetic interaction ohne Score, PubMed 28319113 (Shen JP, 2017). Die zweite
--   zählt nicht als SL (MI:2373 ohne Score liegt nicht unter score_max), zeigt aber eine weitere Studie.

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
