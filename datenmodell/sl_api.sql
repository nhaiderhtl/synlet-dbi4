-- =====================================================================================================================
-- SynLet: Einstieg für die Wissenschaftlerin, "Patientin mit mutiertem Gen X -> welche Gene zusätzlich ausschalten?"
--
--   SELECT * FROM TABLE(get_sl_partners('BRCA1'));
--   SELECT * FROM TABLE(get_sl_partners('h13'));          -- Synonym, Groß-/Kleinschreibung egal
--   SELECT * FROM TABLE(get_sl_partners('672'));          -- Entrez-ID von BRCA1
--   SELECT * FROM TABLE(get_sl_partners('KRAS')) WHERE target_essential = 'N';
--
-- Die Logik steckt in der View v_sl_target; die Funktion löst nur den Namen auf und sortiert (design.md D9, D12).
-- Reihenfolge:  ... -> views.sql -> sl_api.sql
-- =====================================================================================================================

-- Typen nur neu anlegen, wenn sich etwas geändert hat: erst Funktion und Tabellentyp löschen (Fehler ignorieren).
BEGIN
    FOR o IN (SELECT 'FUNCTION get_sl_partners' AS stmt FROM dual
              UNION ALL SELECT 'TYPE t_sl_partner_tab' FROM dual
              UNION ALL SELECT 'TYPE t_sl_partner' FROM dual) LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP ' || o.stmt;
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE NOT IN (-4043) THEN      -- ORA-04043: Objekt existiert nicht
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

-- Eine Ergebniszeile
CREATE TYPE t_sl_partner AS OBJECT (
    query_gene_id     NUMBER,
    query_symbol      VARCHAR2(50),
    target_gene_id    NUMBER,
    target_symbol     VARCHAR2(50),
    probability       NUMBER,
    n_support_species NUMBER,
    support_species   VARCHAR2(400),
    n_mappings        NUMBER,
    n_publications    NUMBER,
    min_score         NUMBER,
    target_essential  CHAR(1)
);
/

CREATE TYPE t_sl_partner_tab AS TABLE OF t_sl_partner;
/

CREATE OR REPLACE FUNCTION get_sl_partners (p_gene_name IN VARCHAR2)
    RETURN t_sl_partner_tab PIPELINED
IS
    v_found NUMBER;
BEGIN
    -- Name beim Menschen auflösen (Symbol, Synonym, Entrez, UniProt, OMA-ID)
    SELECT COUNT(DISTINCT gene_id)
    INTO   v_found
    FROM   v_gene_lookup
    WHERE  ncbi_taxon_id = 9606
    AND    name_upper = UPPER(TRIM(p_gene_name));

    IF v_found = 0 THEN
        RAISE_APPLICATION_ERROR(-20001,
            'Gen "' || p_gene_name || '" ist beim Menschen unbekannt (gesucht in Symbol, Synonymen und IDs).');
    END IF;

    -- passt der Name auf mehrere Gene, kommen die Partner aller Gene (unterscheidbar über query_symbol)
    FOR r IN (
        SELECT t.*
        FROM   v_sl_target t
        WHERE  t.query_gene_id IN (SELECT gene_id
                                   FROM   v_gene_lookup
                                   WHERE  ncbi_taxon_id = 9606
                                   AND    name_upper = UPPER(TRIM(p_gene_name)))
        ORDER  BY t.probability DESC, t.n_publications DESC, t.n_mappings DESC, t.min_score ASC NULLS LAST,
                  t.target_symbol
    ) LOOP
        PIPE ROW (t_sl_partner(r.query_gene_id, r.query_symbol, r.target_gene_id, r.target_symbol,
                               r.probability, r.n_support_species, r.support_species, r.n_mappings,
                               r.n_publications, r.min_score, r.target_essential));
    END LOOP;
    RETURN;
END get_sl_partners;
/

SHOW ERRORS FUNCTION get_sl_partners


-- =====================================================================================================================
-- Variante nach Evidenzstärke: get_sl_partners_ranked(name)
--
--   SELECT * FROM TABLE(get_sl_partners_ranked('BRCA1'));
--   SELECT * FROM TABLE(get_sl_partners_ranked('KRAS')) WHERE throughput = 'HTP';
--
-- Sortierung: throughput (HTP vor LTP vor unbekannt), dann best_score aufsteigend (stärkster, also kleinster Score
-- zuerst; NULL zuletzt), dann Anzahl Studien und Symbol.
--
-- Anders als get_sl_partners zählt hier nur die Evidenz BEIM MENSCHEN: throughput und score stehen an der einzelnen
-- Messung (INTERACTION), nicht am über Orthologie abgeleiteten Paar. Gefiltert wie v_sl_pair:
-- counts_as_sl = 'Y' und score <= score_max.
-- =====================================================================================================================

BEGIN
    FOR o IN (SELECT 'FUNCTION get_sl_partners_ranked' AS stmt FROM dual
              UNION ALL SELECT 'TYPE t_sl_ranked_tab' FROM dual
              UNION ALL SELECT 'TYPE t_sl_ranked' FROM dual) LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP ' || o.stmt;
        EXCEPTION
            WHEN OTHERS THEN
                IF SQLCODE NOT IN (-4043) THEN      -- ORA-04043: Objekt existiert nicht
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

CREATE TYPE t_sl_ranked AS OBJECT (
    query_gene_id    NUMBER,
    query_symbol     VARCHAR2(50),
    target_gene_id   NUMBER,
    target_symbol    VARCHAR2(50),
    throughput       VARCHAR2(3),      -- stärkster Nachweis des Paares: HTP, sonst LTP, sonst NULL
    n_htp            NUMBER,
    n_ltp            NUMBER,
    n_interactions   NUMBER,
    n_publications   NUMBER,
    best_score       NUMBER,           -- kleinster (stärkster) Score aller Messungen, NULL wenn keine bewertet ist
    cell_lines       VARCHAR2(400),
    target_essential CHAR(1)
);
/

CREATE TYPE t_sl_ranked_tab AS TABLE OF t_sl_ranked;
/

CREATE OR REPLACE FUNCTION get_sl_partners_ranked (p_gene_name IN VARCHAR2)
    RETURN t_sl_ranked_tab PIPELINED
IS
    v_found NUMBER;
BEGIN
    -- Name beim Menschen auflösen (Symbol, Synonym, Entrez, UniProt, OMA-ID)
    SELECT COUNT(DISTINCT gene_id)
    INTO   v_found
    FROM   v_gene_lookup
    WHERE  ncbi_taxon_id = 9606
    AND    name_upper = UPPER(TRIM(p_gene_name));

    IF v_found = 0 THEN
        RAISE_APPLICATION_ERROR(-20001,
            'Gen "' || p_gene_name || '" ist beim Menschen unbekannt (gesucht in Symbol, Synonymen und IDs).');
    END IF;

    FOR r IN (
        WITH query_gene AS (
            SELECT DISTINCT gene_id
            FROM   v_gene_lookup
            WHERE  ncbi_taxon_id = 9606
            AND    name_upper = UPPER(TRIM(p_gene_name))
        ),
        -- menschliche SL-Messungen, aus Sicht des gesuchten Gens (beide Richtungen des ungerichteten Paares)
        evidence AS (
            SELECT i.gene_a_id AS query_gene_id, i.gene_b_id AS target_gene_id, i.throughput, i.score,
                   i.publication_id, i.cell_line
            FROM   interaction i
            JOIN   interaction_type t ON t.type_id = i.type_id
            JOIN   species s          ON s.species_id = i.species_id
            WHERE  t.counts_as_sl = 'Y'
            AND    (t.score_max IS NULL OR i.score <= t.score_max)
            AND    s.ncbi_taxon_id = 9606
            AND    i.gene_a_id IN (SELECT gene_id FROM query_gene)
            UNION ALL
            SELECT i.gene_b_id, i.gene_a_id, i.throughput, i.score,
                   i.publication_id, i.cell_line
            FROM   interaction i
            JOIN   interaction_type t ON t.type_id = i.type_id
            JOIN   species s          ON s.species_id = i.species_id
            WHERE  t.counts_as_sl = 'Y'
            AND    (t.score_max IS NULL OR i.score <= t.score_max)
            AND    s.ncbi_taxon_id = 9606
            AND    i.gene_b_id IN (SELECT gene_id FROM query_gene)
        ),
        -- ein Paar pro Zeile: stärkster Throughput, stärkster Score, Anzahl Messungen und Studien
        agg AS (
            SELECT e.query_gene_id,
                   gq.symbol AS query_symbol,
                   e.target_gene_id,
                   gt.symbol AS target_symbol,
                   CASE WHEN COUNT(CASE WHEN e.throughput = 'HTP' THEN 1 END) > 0 THEN 'HTP'
                        WHEN COUNT(CASE WHEN e.throughput = 'LTP' THEN 1 END) > 0 THEN 'LTP'
                   END                                              AS throughput,
                   COUNT(CASE WHEN e.throughput = 'HTP' THEN 1 END) AS n_htp,
                   COUNT(CASE WHEN e.throughput = 'LTP' THEN 1 END) AS n_ltp,
                   COUNT(*)                                         AS n_interactions,
                   COUNT(DISTINCT e.publication_id)                 AS n_publications,
                   MIN(e.score)                                     AS best_score,
                   gt.is_essential                                  AS target_essential
            FROM   evidence e
            JOIN   gene gq ON gq.gene_id = e.query_gene_id
            JOIN   gene gt ON gt.gene_id = e.target_gene_id
            GROUP  BY e.query_gene_id, gq.symbol, e.target_gene_id, gt.symbol, gt.is_essential
        )
        SELECT a.query_gene_id, a.query_symbol, a.target_gene_id, a.target_symbol,
               a.throughput, a.n_htp, a.n_ltp, a.n_interactions, a.n_publications, a.best_score,
               -- jede Zelllinie einmal; bei sehr vielen wird die Liste abgeschnitten statt ORA-01489 zu werfen
               (SELECT SUBSTR(LISTAGG(c.cell_line, ', ') WITHIN GROUP (ORDER BY c.cell_line), 1, 400)
                FROM   (SELECT DISTINCT e2.cell_line
                        FROM   evidence e2
                        WHERE  e2.query_gene_id  = a.query_gene_id
                        AND    e2.target_gene_id = a.target_gene_id
                        AND    e2.cell_line IS NOT NULL) c) AS cell_lines,
               a.target_essential
        FROM   agg a
        ORDER  BY CASE a.throughput WHEN 'HTP' THEN 1 WHEN 'LTP' THEN 2 ELSE 3 END,
                  a.best_score ASC NULLS LAST,
                  a.n_publications DESC,
                  a.target_symbol
    ) LOOP
        PIPE ROW (t_sl_ranked(r.query_gene_id, r.query_symbol, r.target_gene_id, r.target_symbol,
                              r.throughput, r.n_htp, r.n_ltp, r.n_interactions, r.n_publications,
                              r.best_score, r.cell_lines, r.target_essential));
    END LOOP;
    RETURN;
END get_sl_partners_ranked;
/

SHOW ERRORS FUNCTION get_sl_partners_ranked
