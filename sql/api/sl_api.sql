-- =====================================================================================================================
-- SynLet: Paket SL_API, Einstieg für die Wissenschaftlerin,
-- "Patientin mit mutiertem Gen X -> welche Gene zusätzlich ausschalten?"
--
--   SELECT * FROM TABLE(sl_api.get_sl_partners('BRCA1'));
--   SELECT * FROM TABLE(sl_api.get_sl_partners('h13'));          -- Synonym, Groß-/Kleinschreibung egal
--   SELECT * FROM TABLE(sl_api.get_sl_partners('672'));          -- Entrez-ID von BRCA1
--   SELECT * FROM TABLE(sl_api.get_sl_partners('KRAS')) WHERE target_essential = 'N';
--   SELECT * FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1'));
--
-- Die Logik steckt in den Views (views.sql); das Paket löst nur den Namen auf, sortiert und liefert die Zeilen als
-- Pipelined Table Functions. Die Ergebnistypen stehen im Paket, es gibt keine eigenen Schema-Typen.
-- Reihenfolge:  ... -> api/views.sql -> api/sl_api.sql        Wiederholbar: CREATE OR REPLACE.
-- =====================================================================================================================

-- Die frühere Fassung bestand aus zwei einzelnen Funktionen und vier Schema-Typen: löschen, falls vorhanden.
BEGIN
    FOR o IN (SELECT object_type, object_name FROM user_objects
              WHERE  object_name IN ('GET_SL_PARTNERS', 'GET_SL_PARTNERS_RANKED', 'T_SL_PARTNER_TAB', 'T_SL_PARTNER',
                                     'T_SL_RANKED_TAB', 'T_SL_RANKED')
              AND    object_type IN ('FUNCTION', 'TYPE')
              ORDER  BY object_type, object_name DESC) LOOP     -- Funktionen vor Typen, *_TAB vor dem Elementtyp
        EXECUTE IMMEDIATE 'DROP ' || o.object_type || ' ' || o.object_name;
    END LOOP;
END;
/


CREATE OR REPLACE PACKAGE sl_api AS

    -- Eine Zeile von get_sl_partners: genau die Spalten von v_sl_target
    TYPE t_partner_tab IS TABLE OF v_sl_target%ROWTYPE;

    -- Eine Zeile von get_sl_partners_ranked
    TYPE t_ranked IS RECORD (
        query_gene_id    gene.gene_id%TYPE,
        query_symbol     gene.symbol%TYPE,
        target_gene_id   gene.gene_id%TYPE,
        target_symbol    gene.symbol%TYPE,
        throughput       interaction.throughput%TYPE,   -- stärkster Nachweis des Paares: HTP, sonst LTP, sonst NULL
        n_htp            NUMBER,
        n_ltp            NUMBER,
        n_interactions   NUMBER,
        n_publications   NUMBER,
        best_score       NUMBER,                        -- kleinster (stärkster) Score, NULL wenn keiner bewertet ist
        cell_lines       VARCHAR2(400),
        target_essential gene.is_essential%TYPE
    );
    TYPE t_ranked_tab IS TABLE OF t_ranked;

    -- Mutiertes Gen -> SL-Partner mit Wahrscheinlichkeit (stützende Spezies / alle Spezies).
    -- Sortiert nach probability, Studien, Abbildungen, Score. Unbekannter Name: ORA-20001.
    FUNCTION get_sl_partners (p_gene_name IN VARCHAR2) RETURN t_partner_tab PIPELINED;

    -- Dieselbe Frage, aber nur mit der Evidenz BEIM MENSCHEN (throughput und score stehen an der einzelnen Messung,
    -- nicht am über Orthologie abgeleiteten Paar). Sortiert: HTP vor LTP vor unbekannt, dann best_score aufsteigend
    -- (NULL zuletzt), dann Anzahl Studien und Symbol. Unbekannter Name: ORA-20001.
    FUNCTION get_sl_partners_ranked (p_gene_name IN VARCHAR2) RETURN t_ranked_tab PIPELINED;

END sl_api;
/


CREATE OR REPLACE PACKAGE BODY sl_api AS

    c_human_taxon CONSTANT species.ncbi_taxon_id%TYPE := 9606;

    -- Name beim Menschen auflösen (Symbol, Synonym, Entrez, UniProt, OMA-ID). Passt der Name auf mehrere Gene, kommen
    -- alle (unterscheidbar über query_symbol); passt er auf keines, bricht die Abfrage mit ORA-20001 ab.
    FUNCTION resolve (p_gene_name IN VARCHAR2) RETURN sys.odcinumberlist IS
        v_ids sys.odcinumberlist;
    BEGIN
        SELECT DISTINCT gene_id
        BULK   COLLECT INTO v_ids
        FROM   v_gene_lookup
        WHERE  ncbi_taxon_id = c_human_taxon
        AND    name_upper = UPPER(TRIM(p_gene_name));

        IF v_ids.COUNT = 0 THEN
            RAISE_APPLICATION_ERROR(-20001,
                'Gen "' || p_gene_name || '" ist beim Menschen unbekannt (gesucht in Symbol, Synonymen und IDs).');
        END IF;
        RETURN v_ids;
    END resolve;


    FUNCTION get_sl_partners (p_gene_name IN VARCHAR2) RETURN t_partner_tab PIPELINED IS
        v_ids sys.odcinumberlist := resolve(p_gene_name);
    BEGIN
        FOR r IN (
            SELECT t.*
            FROM   v_sl_target t
            WHERE  t.query_gene_id IN (SELECT column_value FROM TABLE(v_ids))
            ORDER  BY t.probability DESC, t.n_publications DESC, t.n_mappings DESC, t.min_score ASC NULLS LAST,
                      t.target_symbol
        ) LOOP
            PIPE ROW (r);
        END LOOP;
        RETURN;
    END get_sl_partners;


    FUNCTION get_sl_partners_ranked (p_gene_name IN VARCHAR2) RETURN t_ranked_tab PIPELINED IS
        v_ids sys.odcinumberlist := resolve(p_gene_name);
    BEGIN
        FOR r IN (
            -- menschliche SL-Messungen aus Sicht des gesuchten Gens (beide Richtungen des ungerichteten Paares),
            -- gefiltert wie v_sl_pair: counts_as_sl = 'Y' und score <= score_max
            WITH evidence AS (
                SELECT i.gene_a_id AS query_gene_id, i.gene_b_id AS target_gene_id, i.throughput, i.score,
                       i.pubmed_id, i.cell_line
                FROM   interaction i
                JOIN   interaction_type t ON t.type_id = i.type_id
                JOIN   species s          ON s.species_id = i.species_id
                WHERE  t.counts_as_sl = 'Y'
                AND    (t.score_max IS NULL OR i.score <= t.score_max)
                AND    s.ncbi_taxon_id = c_human_taxon
                AND    i.gene_a_id IN (SELECT column_value FROM TABLE(v_ids))
                UNION ALL
                SELECT i.gene_b_id, i.gene_a_id, i.throughput, i.score,
                       i.pubmed_id, i.cell_line
                FROM   interaction i
                JOIN   interaction_type t ON t.type_id = i.type_id
                JOIN   species s          ON s.species_id = i.species_id
                WHERE  t.counts_as_sl = 'Y'
                AND    (t.score_max IS NULL OR i.score <= t.score_max)
                AND    s.ncbi_taxon_id = c_human_taxon
                AND    i.gene_b_id IN (SELECT column_value FROM TABLE(v_ids))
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
                       COUNT(DISTINCT e.pubmed_id)                      AS n_publications,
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
            PIPE ROW (r);
        END LOOP;
        RETURN;
    END get_sl_partners_ranked;

END sl_api;
/

SHOW ERRORS PACKAGE BODY sl_api
