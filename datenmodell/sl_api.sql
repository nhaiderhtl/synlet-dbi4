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
