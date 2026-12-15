-- =====================================================================================================================
-- SynLet: Views. Berechnen das Ergebnis aus den Rohdaten (docs/ERD.md, Abschnitt "Views"). Speichern nichts.
--
-- Reihenfolge:  schema/ddl.sql -> schema/seed.sql -> load.py -> api/views.sql -> api/sl_api.sql -> (optional) test_load.sql
-- Wiederholbar: CREATE OR REPLACE.
--
-- Abhängigkeiten:  v_gene_lookup, v_orthology, v_sl_pair  ->  v_sl_support  ->  v_sl_target
-- =====================================================================================================================


-- ---------------------------------------------------------------------------------------------------------------------
-- v_gene_lookup: ein Gen unter jedem seiner Namen (Symbol und alle Aliase).
-- Suche ohne Rücksicht auf Groß-/Kleinschreibung über name_upper:
--   SELECT gene_id FROM v_gene_lookup WHERE name_upper = UPPER('h13') AND ncbi_taxon_id = 9606;
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_gene_lookup AS
SELECT g.gene_id, g.species_id, s.ncbi_taxon_id, g.symbol,
       g.symbol        AS name,
       UPPER(g.symbol) AS name_upper,
       'SYMBOL'        AS name_type
FROM   gene g
JOIN   species s ON s.species_id = g.species_id
UNION
SELECT g.gene_id, g.species_id, s.ncbi_taxon_id, g.symbol,
       a.value,
       UPPER(a.value),
       a.alias_type
FROM   gene_alias a
JOIN   gene g    ON g.gene_id = a.gene_id
JOIN   species s ON s.species_id = g.species_id;


-- ---------------------------------------------------------------------------------------------------------------------
-- v_orthology: Ortholog-Paare in beiden Richtungen, ein Paar pro Richtung genau einmal, auch wenn es aus mehreren
-- Quellen stammt (sources = 'NCBI, OMA'). Die Gruppierung ist nötig, sonst würde ein doppelt belegtes Paar in
-- v_sl_support doppelt gezählt.
-- n_orthologs = Anzahl verschiedener Orthologe des Gens in der Zielspezies (1 = eindeutig, > 1 = Genkopien / 1:n).
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_orthology AS
SELECT gene_id, species_id, ortholog_gene_id, ortholog_species_id, sources,
       COUNT(*) OVER (PARTITION BY gene_id, ortholog_species_id) AS n_orthologs
FROM (
    SELECT gene_id, species_id, ortholog_gene_id, ortholog_species_id,
           LISTAGG(source, ', ') WITHIN GROUP (ORDER BY source) AS sources
    FROM (
        SELECT gene_id_1 AS gene_id, species_id_1 AS species_id, gene_id_2 AS ortholog_gene_id,
               species_id_2 AS ortholog_species_id, source
        FROM   orthology
        UNION ALL
        SELECT gene_id_2, species_id_2, gene_id_1, species_id_1, source
        FROM   orthology
    )
    GROUP BY gene_id, species_id, ortholog_gene_id, ortholog_species_id
);


-- ---------------------------------------------------------------------------------------------------------------------
-- v_sl_pair: SL-Paare jeder Spezies, ein Paar pro Zeile (gene_a_id < gene_b_id).
-- Zählt nur Interaktionen mit counts_as_sl = 'Y' und score <= score_max (falls score_max gesetzt).
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_sl_pair AS
SELECT i.species_id, i.gene_a_id, i.gene_b_id,
       COUNT(*)                       AS n_interactions,
       COUNT(DISTINCT i.pubmed_id)    AS n_publications,
       MIN(i.score)                   AS min_score
FROM   interaction i
JOIN   interaction_type t ON t.type_id = i.type_id
WHERE  t.counts_as_sl = 'Y'
AND    (t.score_max IS NULL OR i.score <= t.score_max)
GROUP  BY i.species_id, i.gene_a_id, i.gene_b_id;


-- ---------------------------------------------------------------------------------------------------------------------
-- v_sl_support: welche Spezies welches MENSCHLICHE Paar stützt (eine Zeile pro Paar und Spezies).
--   Mensch:         das Paar steht selbst in v_sl_pair.
--   andere Spezies: ein SL-Paar (a, b) dieser Spezies mit a Ortholog von A und b Ortholog von B.
-- n_mappings     = über wie viele Kombinationen (Quellpaar x Ortholog-Wege) das Paar erreicht wird
-- n_source_pairs = wie viele verschiedene Paare der Spezies auf das menschliche Paar abbilden
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_sl_support AS
WITH human AS (
    SELECT species_id FROM species WHERE ncbi_taxon_id = 9606
)
SELECT p.gene_a_id      AS human_gene_a_id,
       p.gene_b_id      AS human_gene_b_id,
       p.species_id     AS support_species_id,
       1                AS n_mappings,
       1                AS n_source_pairs,
       p.n_interactions,
       p.n_publications,
       p.min_score
FROM   v_sl_pair p
WHERE  p.species_id = (SELECT species_id FROM human)
UNION ALL
SELECT LEAST(oa.ortholog_gene_id, ob.ortholog_gene_id),
       GREATEST(oa.ortholog_gene_id, ob.ortholog_gene_id),
       p.species_id,
       COUNT(*),
       COUNT(DISTINCT p.gene_a_id || '-' || p.gene_b_id),
       SUM(p.n_interactions),
       NULL,
       MIN(p.min_score)
FROM   v_sl_pair p
JOIN   v_orthology oa ON oa.gene_id = p.gene_a_id AND oa.ortholog_species_id = (SELECT species_id FROM human)
JOIN   v_orthology ob ON ob.gene_id = p.gene_b_id AND ob.ortholog_species_id = (SELECT species_id FROM human)
WHERE  p.species_id <> (SELECT species_id FROM human)
AND    oa.ortholog_gene_id <> ob.ortholog_gene_id
GROUP  BY LEAST(oa.ortholog_gene_id, ob.ortholog_gene_id),
          GREATEST(oa.ortholog_gene_id, ob.ortholog_gene_id),
          p.species_id;


-- ---------------------------------------------------------------------------------------------------------------------
-- v_sl_target: pro (mutiertem) menschlichem Gen die SL-Partner mit Wahrscheinlichkeit.
--   probability = Anzahl stützende Spezies / Anzahl Spezies in SPECIES
-- Zusatzspalten zum Sortieren (Wahrscheinlichkeit ist derzeit für alle Paare gleich, siehe design.md D9):
--   n_publications (Studien beim Menschen), n_mappings, min_score (stärkster Score der anderen Spezies)
-- target_essential wird nur angezeigt, nicht eingerechnet.
-- ---------------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_sl_target AS
WITH both_directions AS (
    SELECT human_gene_a_id AS query_gene_id, human_gene_b_id AS target_gene_id, support_species_id,
           n_mappings, n_publications, min_score
    FROM   v_sl_support
    UNION ALL
    SELECT human_gene_b_id, human_gene_a_id, support_species_id,
           n_mappings, n_publications, min_score
    FROM   v_sl_support
)
SELECT d.query_gene_id,
       gq.symbol                                                         AS query_symbol,
       d.target_gene_id,
       gt.symbol                                                         AS target_symbol,
       COUNT(*) / (SELECT COUNT(*) FROM species)                        AS probability,
       COUNT(*)                                                          AS n_support_species,
       -- eine Zeile pro Spezies und Paar in v_sl_support, daher ohne DISTINCT (läuft auch vor Oracle 19c)
       LISTAGG(s.common_name, ', ') WITHIN GROUP (ORDER BY s.species_id) AS support_species,
       SUM(d.n_mappings)                                                 AS n_mappings,
       NVL(SUM(d.n_publications), 0)                                     AS n_publications,
       MIN(d.min_score)                                                  AS min_score,
       gt.is_essential                                                   AS target_essential
FROM   both_directions d
JOIN   species s ON s.species_id = d.support_species_id
JOIN   gene gq   ON gq.gene_id = d.query_gene_id
JOIN   gene gt   ON gt.gene_id = d.target_gene_id
GROUP  BY d.query_gene_id, gq.symbol, d.target_gene_id, gt.symbol, gt.is_essential;


COMMENT ON TABLE v_gene_lookup IS 'Gen unter jedem Namen (Symbol, Aliase); Suche über name_upper und ncbi_taxon_id';
COMMENT ON TABLE v_orthology   IS 'Orthologe in beiden Richtungen, ein Paar einmal (sources = Quellen), n_orthologs = Anzahl verschiedener Orthologe in der Zielspezies';
COMMENT ON TABLE v_sl_pair     IS 'SL-Paare pro Spezies (counts_as_sl = Y, Score bis score_max)';
COMMENT ON TABLE v_sl_support  IS 'Stützende Spezies pro menschlichem Paar, mit Anzahl Abbildungen';
COMMENT ON TABLE v_sl_target   IS 'Mutiertes Gen -> SL-Partner mit probability = stützende Spezies / alle Spezies';
