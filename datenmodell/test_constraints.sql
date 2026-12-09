-- =====================================================================================================================
-- SynLet: prüft die Constraints aus ddl.sql. Nach ddl.sql und seed.sql ausführen.
--
-- Fügt gültige Testzeilen ein und versucht dann jede ungültige Zeile aus der Spec einzufügen. Jede Prüfung gibt
-- PASS oder FAIL aus. Am Ende ROLLBACK: Es bleibt nichts von den Testdaten zurück.
-- Erwartete Fehler:  ORA-00001 Unique,  ORA-02290 Check,  ORA-02291 Fremdschlüssel (Elternzeile fehlt),
--                    ORA-02292 Fremdschlüssel (Kindzeilen vorhanden)
-- =====================================================================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED

DECLARE
    c_unique    CONSTANT PLS_INTEGER := -1;
    c_check     CONSTANT PLS_INTEGER := -2290;
    c_parent    CONSTANT PLS_INTEGER := -2291;
    c_child     CONSTANT PLS_INTEGER := -2292;
    c_not_null  CONSTANT PLS_INTEGER := -1400;

    v_fails     PLS_INTEGER := 0;
    v_human     species.species_id%TYPE;
    v_rat       species.species_id%TYPE;
    v_ecoli     species.species_id%TYPE;
    v_yeast     species.species_id%TYPE;
    v_sl        interaction_type.type_id%TYPE;
    v_neg       interaction_type.type_id%TYPE;
    v_h1        gene.gene_id%TYPE;
    v_h2        gene.gene_id%TYPE;
    v_h3        gene.gene_id%TYPE;
    v_e1        gene.gene_id%TYPE;
    v_e2        gene.gene_id%TYPE;
    v_y1        gene.gene_id%TYPE;
    v_pub       publication.publication_id%TYPE;
    v_int1      interaction.interaction_id%TYPE;
    v_int2      interaction.interaction_id%TYPE;
    v_orth      orthology.orthology_id%TYPE;
    v_count     NUMBER;

    PROCEDURE check_true(p_name VARCHAR2, p_condition BOOLEAN) IS
    BEGIN
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('PASS  ' || p_name);
        ELSE
            v_fails := v_fails + 1;
            DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name);
        END IF;
    END;

    PROCEDURE expect_error(p_name VARCHAR2, p_sql VARCHAR2, p_code PLS_INTEGER) IS
    BEGIN
        EXECUTE IMMEDIATE p_sql;
        v_fails := v_fails + 1;
        DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || '  (kein Fehler, erwartet ORA-' || LPAD(TO_CHAR(-p_code), 5, '0') || ')');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = p_code THEN
                DBMS_OUTPUT.PUT_LINE('PASS  ' || p_name);
            ELSE
                v_fails := v_fails + 1;
                DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || '  (' || SQLERRM || ')');
            END IF;
    END;

    -- INSERT-Text für eine Interaktion (Gen-IDs werden unverändert übernommen, also nicht sortiert)
    FUNCTION interaction_sql(p_species NUMBER, p_a NUMBER, p_b NUMBER, p_type NUMBER, p_source VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN 'INSERT INTO interaction (species_id, gene_a_id, gene_b_id, type_id, source_record_id) VALUES ('
            || p_species || ', ' || p_a || ', ' || p_b || ', ' || p_type || ', '
            || CASE WHEN p_source IS NULL THEN 'NULL' ELSE '''' || p_source || '''' END || ')';
    END;

    FUNCTION orthology_sql(p_g1 NUMBER, p_s1 NUMBER, p_g2 NUMBER, p_s2 NUMBER, p_source VARCHAR2 DEFAULT 'OMA')
        RETURN VARCHAR2 IS
    BEGIN
        RETURN 'INSERT INTO orthology (gene_id_1, species_id_1, gene_id_2, species_id_2, source) VALUES ('
            || p_g1 || ', ' || p_s1 || ', ' || p_g2 || ', ' || p_s2 || ', '
            || CASE WHEN p_source IS NULL THEN 'NULL' ELSE '''' || p_source || '''' END || ')';
    END;
BEGIN
    -- -----------------------------------------------------------------------------------------------------------------
    -- Referenzdaten (seed.sql)
    -- -----------------------------------------------------------------------------------------------------------------
    SELECT species_id INTO v_human FROM species WHERE ncbi_taxon_id = 9606;
    SELECT species_id INTO v_rat   FROM species WHERE ncbi_taxon_id = 10116;
    SELECT species_id INTO v_ecoli FROM species WHERE ncbi_taxon_id = 83333;
    SELECT type_id INTO v_sl  FROM interaction_type WHERE psi_mi_code = 'MI:2370' AND counts_as_sl = 'Y' AND score_max IS NULL;
    SELECT type_id INTO v_neg FROM interaction_type WHERE psi_mi_code = 'MI:2373' AND counts_as_sl = 'Y' AND score_max = -20;
    SELECT COUNT(*) INTO v_count FROM interaction_type
     WHERE psi_mi_code = 'MI:2369' AND counts_as_sl = 'Y' AND score_max IS NULL;
    check_true('Seed: Mensch, Ratte, E. coli, MI:2370, MI:2369 und MI:2373 vorhanden', v_count = 1);
    check_true('Seed: Spezies-IDs in der Reihenfolge Mensch < Ratte < E. coli', v_human < v_rat AND v_rat < v_ecoli);

    -- -----------------------------------------------------------------------------------------------------------------
    -- Gültige Testdaten (müssen alle gespeichert werden)
    -- -----------------------------------------------------------------------------------------------------------------
    INSERT INTO gene (species_id, symbol, is_essential) VALUES (v_human, 'TEST_BRCA1', 'N') RETURNING gene_id INTO v_h1;
    INSERT INTO gene (species_id, symbol)               VALUES (v_human, 'TEST_PARP1')      RETURNING gene_id INTO v_h2;
    INSERT INTO gene (species_id, symbol, is_essential) VALUES (v_ecoli, 'TEST_recA', 'Y')  RETURNING gene_id INTO v_e1;
    INSERT INTO gene (species_id, symbol)               VALUES (v_ecoli, 'TEST_thyA')       RETURNING gene_id INTO v_e2;
    check_true('Automatische IDs: jedes Gen bekommt eine eigene gene_id',
               v_h1 IS NOT NULL AND v_h2 IS NOT NULL AND v_e1 IS NOT NULL AND v_e2 IS NOT NULL
               AND v_h1 <> v_h2 AND v_e1 <> v_e2 AND v_h1 <> v_e1);

    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_h1, 'ENTREZ',  'TEST-672');
    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_h1, 'UNIPROT', 'TEST-P38398');
    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_h1, 'SYNONYM', 'TEST-BRCC1');
    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_e1, 'OMA',     'TEST-ECOLI01');

    INSERT INTO publication (pubmed_id, first_author, pub_year) VALUES (-1, 'Test', 2024)
        RETURNING publication_id INTO v_pub;

    INSERT INTO interaction (species_id, gene_a_id, gene_b_id, type_id, publication_id, source_record_id, throughput)
        VALUES (v_human, LEAST(v_h1, v_h2), GREATEST(v_h1, v_h2), v_sl, v_pub, 'TEST-1', 'LTP')
        RETURNING interaction_id INTO v_int1;
    INSERT INTO interaction (species_id, gene_a_id, gene_b_id, type_id, source_record_id, throughput, score)
        VALUES (v_ecoli, LEAST(v_e1, v_e2), GREATEST(v_e1, v_e2), v_neg, 'TEST-2', 'HTP', -25)
        RETURNING interaction_id INTO v_int2;
    check_true('Interaktion mit und ohne Veröffentlichung gespeichert, IDs vergeben',
               v_int1 IS NOT NULL AND v_int2 IS NOT NULL AND v_int1 <> v_int2);

    INSERT INTO orthology (gene_id_1, species_id_1, gene_id_2, species_id_2, source)
        VALUES (v_h1, v_human, v_e1, v_ecoli, 'OMA')
        RETURNING orthology_id INTO v_orth;
    check_true('Ortholog Mensch - E. coli gespeichert', v_orth IS NOT NULL);

    -- Neue Spezies ohne Schemaänderung
    INSERT INTO species (ncbi_taxon_id, scientific_name, common_name)
        VALUES (559292, 'Saccharomyces cerevisiae S288C', 'Hefe') RETURNING species_id INTO v_yeast;
    INSERT INTO gene (species_id, symbol) VALUES (v_yeast, 'TEST_RAD51') RETURNING gene_id INTO v_y1;
    check_true('Neue Spezies (Hefe) mit Gen gespeichert', v_yeast IS NOT NULL AND v_y1 IS NOT NULL);

    -- -----------------------------------------------------------------------------------------------------------------
    -- Ungültige Daten (müssen abgewiesen werden)
    -- -----------------------------------------------------------------------------------------------------------------

    -- SPECIES
    expect_error('Doppelte Taxonomie-ID',
        'INSERT INTO species (ncbi_taxon_id, scientific_name) VALUES (9606, ''Homo sapiens'')', c_unique);

    -- GENE / GENE_ALIAS
    expect_error('Ungültige Essentialität (X)',
        'INSERT INTO gene (species_id, symbol, is_essential) VALUES (' || v_human || ', ''TEST_X'', ''X'')', c_check);
    expect_error('Gen ohne existierende Spezies',
        'INSERT INTO gene (species_id, symbol) VALUES (-1, ''TEST_X'')', c_parent);
    expect_error('Unbekannter Alias-Typ (ENSEMBL)',
        'INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (' || v_h1 || ', ''ENSEMBL'', ''TEST-ENSG'')', c_check);
    expect_error('Alias ohne existierendes Gen',
        'INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (-1, ''SYNONYM'', ''TEST-X'')', c_parent);

    -- INTERACTION_TYPE
    expect_error('Ungültiges counts_as_sl (J)',
        'INSERT INTO interaction_type (psi_mi_code, name, counts_as_sl) VALUES (''TEST:1'', ''Test'', ''J'')', c_check);
    expect_error('Doppelter PSI-MI-Code',
        'INSERT INTO interaction_type (psi_mi_code, name, counts_as_sl) VALUES (''MI:2370'', ''Test'', ''Y'')', c_unique);

    -- INTERACTION
    expect_error('Interaktion: Gene aus verschiedenen Spezies (Mensch + E. coli)',
        interaction_sql(v_human, LEAST(v_h1, v_e1), GREATEST(v_h1, v_e1), v_sl, NULL), c_parent);
    expect_error('Interaktion: species_id passt nicht zu den Genen',
        interaction_sql(v_rat, LEAST(v_h1, v_h2), GREATEST(v_h1, v_h2), v_sl, NULL), c_parent);
    expect_error('Interaktion: falsche Reihenfolge (gene_a_id > gene_b_id)',
        interaction_sql(v_human, GREATEST(v_h1, v_h2), LEAST(v_h1, v_h2), v_sl, NULL), c_check);
    expect_error('Interaktion: Gen mit sich selbst (gene_a_id = gene_b_id)',
        interaction_sql(v_human, v_h1, v_h1, v_sl, NULL), c_check);
    expect_error('Interaktion: doppelte BioGRID-ID',
        interaction_sql(v_human, LEAST(v_h1, v_h2), GREATEST(v_h1, v_h2), v_neg, 'TEST-1'), c_unique);
    expect_error('Interaktion: unbekannte Interaktionsart',
        interaction_sql(v_human, LEAST(v_h1, v_h2), GREATEST(v_h1, v_h2), -1, NULL), c_parent);
    expect_error('Interaktion: ungültiger Durchsatz (MTP)',
        'INSERT INTO interaction (species_id, gene_a_id, gene_b_id, type_id, throughput) VALUES ('
            || v_human || ', ' || LEAST(v_h1, v_h2) || ', ' || GREATEST(v_h1, v_h2) || ', ' || v_sl || ', ''MTP'')',
        c_check);

    -- ORTHOLOGY
    expect_error('Ortholog: gleiche Spezies (Mensch + Mensch)',
        orthology_sql(v_h1, v_human, v_h2, v_human), c_check);
    expect_error('Ortholog: falsche Richtung (species_id_1 > species_id_2)',
        orthology_sql(v_e2, v_ecoli, v_h2, v_human), c_check);
    expect_error('Ortholog: Spezies passt nicht zum Gen',
        orthology_sql(v_h2, v_rat, v_e2, v_ecoli), c_parent);
    expect_error('Ortholog: doppeltes Genpaar aus derselben Quelle',
        orthology_sql(v_h1, v_human, v_e1, v_ecoli, 'OMA'), c_unique);
    expect_error('Ortholog: ohne Quelle',
        orthology_sql(v_h1, v_human, v_e2, v_ecoli, NULL), c_not_null);
    expect_error('Ortholog: unbekannte Quelle (ENSEMBL)',
        orthology_sql(v_h1, v_human, v_e2, v_ecoli, 'ENSEMBL'), c_check);
    EXECUTE IMMEDIATE orthology_sql(v_h1, v_human, v_e1, v_ecoli, 'NCBI');
    SELECT COUNT(*) INTO v_count FROM orthology WHERE gene_id_1 = v_h1 AND gene_id_2 = v_e1;
    check_true('Ortholog: gleiches Genpaar aus zwei Quellen (OMA + NCBI) erlaubt', v_count = 2);

    -- Löschverhalten
    expect_error('Gen mit Interaktionen kann nicht gelöscht werden',
        'DELETE FROM gene WHERE gene_id = ' || v_h2, c_child);
    expect_error('Spezies mit Genen kann nicht gelöscht werden',
        'DELETE FROM species WHERE species_id = ' || v_yeast, c_child);

    INSERT INTO gene (species_id, symbol) VALUES (v_human, 'TEST_HM13') RETURNING gene_id INTO v_h3;
    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_h3, 'SYNONYM', 'TEST-H13');
    INSERT INTO gene_alias (gene_id, alias_type, value) VALUES (v_h3, 'ENTREZ',  'TEST-81502');
    DELETE FROM gene WHERE gene_id = v_h3;
    SELECT COUNT(*) INTO v_count FROM gene_alias WHERE gene_id = v_h3;
    check_true('Gen löschen löscht seine Aliase mit', v_count = 0);

    -- -----------------------------------------------------------------------------------------------------------------
    DBMS_OUTPUT.PUT_LINE('----------------------------------------');
    IF v_fails = 0 THEN
        DBMS_OUTPUT.PUT_LINE('ALLE TESTS BESTANDEN');
    ELSE
        DBMS_OUTPUT.PUT_LINE(v_fails || ' TEST(S) FEHLGESCHLAGEN');
    END IF;
END;
/

ROLLBACK;

-- Nach dem ROLLBACK dürfen keine Testdaten mehr vorhanden sein
DECLARE
    v_count NUMBER;
BEGIN
    SELECT (SELECT COUNT(*) FROM gene        WHERE symbol LIKE 'TEST\_%' ESCAPE '\')
         + (SELECT COUNT(*) FROM gene_alias  WHERE value  LIKE 'TEST-%')
         + (SELECT COUNT(*) FROM publication WHERE pubmed_id = -1)
         + (SELECT COUNT(*) FROM interaction WHERE source_record_id LIKE 'TEST-%')
         + (SELECT COUNT(*) FROM species     WHERE ncbi_taxon_id = 559292)
      INTO v_count
      FROM dual;
    IF v_count = 0 THEN
        DBMS_OUTPUT.PUT_LINE('PASS  ROLLBACK: keine Testdaten mehr vorhanden');
    ELSE
        DBMS_OUTPUT.PUT_LINE('FAIL  ROLLBACK: ' || v_count || ' Testzeilen noch vorhanden');
    END IF;
END;
/
