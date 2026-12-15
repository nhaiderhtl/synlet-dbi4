-- =====================================================================================================================
-- SynLet: prüft den geladenen Datenstand, die Views und beide Funktionen des Pakets sl_api.
-- Reihenfolge: nach load.py, api/views.sql und api/sl_api.sql.
--
-- Jede Prüfung gibt PASS oder FAIL aus (mit dem gemessenen Wert). Ändert nichts an den Daten.
-- Erwartete Zahlen stammen aus der Vorab-Auswertung der Rohdaten (docs/DOKUMENTATION.md, Abschnitt
-- „Ergebnisse“) und haben eine Toleranz; weicht eine Zahl stark ab, zuerst den ID-Abgleich in load.py prüfen.
-- =====================================================================================================================

SET SERVEROUTPUT ON SIZE UNLIMITED

DECLARE
    v_fails PLS_INTEGER := 0;
    v_tests PLS_INTEGER := 0;

    FUNCTION num(p_sql VARCHAR2) RETURN NUMBER IS
        v NUMBER;
    BEGIN
        EXECUTE IMMEDIATE p_sql INTO v;
        RETURN v;
    END;

    PROCEDURE check_true(p_name VARCHAR2, p_condition BOOLEAN, p_detail VARCHAR2 DEFAULT NULL) IS
    BEGIN
        v_tests := v_tests + 1;
        IF p_condition THEN
            DBMS_OUTPUT.PUT_LINE('PASS  ' || p_name || CASE WHEN p_detail IS NOT NULL THEN '  (' || p_detail || ')' END);
        ELSE
            v_fails := v_fails + 1;
            DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || CASE WHEN p_detail IS NOT NULL THEN '  (' || p_detail || ')' END);
        END IF;
    END;

    -- Wert einer Zählabfrage liegt zwischen p_lo und p_hi
    PROCEDURE check_between(p_name VARCHAR2, p_sql VARCHAR2, p_lo NUMBER, p_hi NUMBER) IS
        v NUMBER := num(p_sql);
    BEGIN
        check_true(p_name, v BETWEEN p_lo AND p_hi, 'Wert ' || v || ', erwartet ' || p_lo || ' bis ' || p_hi);
    END;

    PROCEDURE expect_error(p_name VARCHAR2, p_sql VARCHAR2, p_code PLS_INTEGER) IS
        v NUMBER;
    BEGIN
        v_tests := v_tests + 1;
        EXECUTE IMMEDIATE p_sql INTO v;
        v_fails := v_fails + 1;
        DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || '  (kein Fehler)');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = p_code THEN
                DBMS_OUTPUT.PUT_LINE('PASS  ' || p_name || '  (' || SQLERRM || ')');
            ELSE
                v_fails := v_fails + 1;
                DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || '  (' || SQLERRM || ')');
            END IF;
    END;
BEGIN
    DBMS_OUTPUT.PUT_LINE('--- Referenzdaten unverändert');
    check_between('SPECIES hat 3 Zeilen', 'SELECT COUNT(*) FROM species', 3, 3);
    check_between('INTERACTION_TYPE hat 3 Zeilen', 'SELECT COUNT(*) FROM interaction_type', 3, 3);

    DBMS_OUTPUT.PUT_LINE('--- Gene und Aliase');
    check_between('keine Entrez-/UniProt-ID bei zwei Genen derselben Spezies',
        q'[SELECT COUNT(*) FROM (SELECT g.species_id, a.alias_type, a.value FROM gene_alias a
           JOIN gene g ON g.gene_id = a.gene_id WHERE a.alias_type IN ('ENTREZ', 'UNIPROT')
           GROUP BY g.species_id, a.alias_type, a.value HAVING COUNT(DISTINCT a.gene_id) > 1)]', 0, 0);
    check_between('jedes Gen hat ein Symbol', 'SELECT COUNT(*) FROM gene WHERE symbol IS NULL', 0, 0);
    check_between('Mensch: rund 1.511 essentielle Gene',
        q'[SELECT COUNT(*) FROM gene g JOIN species s ON s.species_id = g.species_id
           WHERE s.ncbi_taxon_id = 9606 AND g.is_essential = 'Y']', 1450, 1570);
    check_between('Mensch: rund 17.017 nicht essentielle Gene',
        q'[SELECT COUNT(*) FROM gene g JOIN species s ON s.species_id = g.species_id
           WHERE s.ncbi_taxon_id = 9606 AND g.is_essential = 'N']', 16500, 17500);
    check_between('Essentialität nur beim Menschen',
        q'[SELECT COUNT(*) FROM gene g JOIN species s ON s.species_id = g.species_id
           WHERE s.ncbi_taxon_id <> 9606 AND g.is_essential IS NOT NULL]', 0, 0);
    check_between('thyA (P0A884) ist genau ein E. coli-Gen',
        q'[SELECT COUNT(DISTINCT a.gene_id) FROM gene_alias a WHERE a.alias_type = 'UNIPROT' AND a.value = 'P0A884']',
        1, 1);
    check_between('thyA hat BioGRID-Interaktionen (W3110)',
        q'[SELECT COUNT(*) FROM interaction i JOIN gene_alias a ON a.gene_id IN (i.gene_a_id, i.gene_b_id)
           WHERE a.alias_type = 'UNIPROT' AND a.value = 'P0A884']', 1, 1000);

    DBMS_OUTPUT.PUT_LINE('--- Interaktionen');
    check_between('Mensch: 2.216 (+/- 1 %) SL-Paare MI:2370',
        q'[SELECT COUNT(DISTINCT i.gene_a_id || '-' || i.gene_b_id) FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id WHERE t.psi_mi_code = 'MI:2370']', 2194, 2238);
    check_between('E. coli: rund 94.500 gemessene Paare MI:2373',
        q'[SELECT COUNT(DISTINCT i.gene_a_id || '-' || i.gene_b_id) FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id JOIN species s ON s.species_id = i.species_id
           WHERE t.psi_mi_code = 'MI:2373' AND s.ncbi_taxon_id = 83333]', 92600, 96400);
    check_between('E. coli: rund 25.200 Paare mit Score <= -20',
        q'[SELECT COUNT(DISTINCT i.gene_a_id || '-' || i.gene_b_id) FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id JOIN species s ON s.species_id = i.species_id
           WHERE t.psi_mi_code = 'MI:2373' AND s.ncbi_taxon_id = 83333 AND i.score <= -20]',
        24700, 25700);
    check_between('Seed bestimmt die Arten: Mensch hat rund 9.400 Messungen MI:2373',
        q'[SELECT COUNT(*) FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id JOIN species s ON s.species_id = i.species_id
           WHERE t.psi_mi_code = 'MI:2373' AND s.ncbi_taxon_id = 9606]', 9200, 9650);
    check_between('Mensch MI:2373 mit Score <= -20 zählt als SL: B4GALT1-B4GALT3 in v_sl_pair',
        q'[SELECT COUNT(*) FROM v_sl_pair p JOIN gene ga ON ga.gene_id = p.gene_a_id
           JOIN gene gb ON gb.gene_id = p.gene_b_id
           WHERE (ga.symbol, gb.symbol) IN (('B4GALT1', 'B4GALT3'), ('B4GALT3', 'B4GALT1'))]', 1, 1);
    check_between('SL-Datei und MITAB zusammengeführt: MI:2370 behält den Durchsatz (höchstens 2 ohne)',
        q'[SELECT COUNT(*) FROM interaction i JOIN interaction_type t ON t.type_id = i.type_id
           WHERE t.psi_mi_code = 'MI:2370' AND i.throughput IS NULL]', 0, 2);
    check_between('Ratte: keine Interaktionen',
        q'[SELECT COUNT(*) FROM interaction i JOIN species s ON s.species_id = i.species_id
           WHERE s.ncbi_taxon_id = 10116]', 0, 0);
    check_between('bekannte Paare BRCA1-PARP1, BRCA2-PARP1, SMARCA4-SMARCA2 (MI:2370)',
        q'[SELECT COUNT(DISTINCT ga.symbol || '-' || gb.symbol) FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id
           JOIN gene ga ON ga.gene_id = LEAST(i.gene_a_id, i.gene_b_id)
           JOIN gene gb ON gb.gene_id = GREATEST(i.gene_a_id, i.gene_b_id)
           WHERE t.psi_mi_code = 'MI:2370'
           AND   (ga.symbol, gb.symbol) IN (('BRCA1','PARP1'),('PARP1','BRCA1'),('BRCA2','PARP1'),('PARP1','BRCA2'),
                                            ('SMARCA4','SMARCA2'),('SMARCA2','SMARCA4'))]', 3, 3);
    check_between('Zelllinien beim Menschen erkannt (T47D, HeLa, DLD-1, ...)',
        'SELECT COUNT(DISTINCT cell_line) FROM interaction WHERE cell_line IS NOT NULL', 6, 20);

    DBMS_OUTPUT.PUT_LINE('--- Orthologe');
    check_between('rund 1.850 menschliche SL-Gene mit Ratten-Ortholog (OMA + NCBI)',
        q'[SELECT COUNT(*) FROM (SELECT gene_a_id g FROM v_sl_pair p JOIN species s USING (species_id)
           WHERE s.ncbi_taxon_id = 9606 AND EXISTS (SELECT 1 FROM interaction i JOIN interaction_type t
           ON t.type_id = i.type_id WHERE t.psi_mi_code = 'MI:2370' AND i.gene_a_id = p.gene_a_id)
           UNION SELECT gene_b_id FROM v_sl_pair p JOIN species s USING (species_id)
           WHERE s.ncbi_taxon_id = 9606 AND EXISTS (SELECT 1 FROM interaction i JOIN interaction_type t
           ON t.type_id = i.type_id WHERE t.psi_mi_code = 'MI:2370' AND i.gene_b_id = p.gene_b_id)) sl
           WHERE EXISTS (SELECT 1 FROM v_orthology o JOIN species s ON s.species_id = o.ortholog_species_id
                         WHERE o.gene_id = sl.g AND s.ncbi_taxon_id = 10116)]', 1800, 1910);
    check_between('rund 2.100 menschliche SL-Paare (MI:2370) mit beiden Genen in der Ratte',
        q'[SELECT COUNT(*) FROM (SELECT DISTINCT i.gene_a_id, i.gene_b_id FROM interaction i
           JOIN interaction_type t ON t.type_id = i.type_id WHERE t.psi_mi_code = 'MI:2370') p
           WHERE EXISTS (SELECT 1 FROM v_orthology o JOIN species s ON s.species_id = o.ortholog_species_id
                         WHERE o.gene_id = p.gene_a_id AND s.ncbi_taxon_id = 10116)
           AND   EXISTS (SELECT 1 FROM v_orthology o JOIN species s ON s.species_id = o.ortholog_species_id
                         WHERE o.gene_id = p.gene_b_id AND s.ncbi_taxon_id = 10116)]', 2050, 2170);
    check_between('rund 16.900 Ortholog-Zeilen aus NCBI',
        q'[SELECT COUNT(*) FROM orthology WHERE source = 'NCBI']', 16500, 17300);
    check_between('KRAS hat genau ein Ratten-Ortholog: Kras (Entrez 24525), Quelle NCBI',
        q'[SELECT COUNT(*) FROM v_orthology o JOIN gene h ON h.gene_id = o.gene_id
           JOIN gene r ON r.gene_id = o.ortholog_gene_id JOIN species s ON s.species_id = r.species_id
           JOIN gene_alias a ON a.gene_id = r.gene_id AND a.alias_type = 'ENTREZ' AND a.value = '24525'
           WHERE h.symbol = 'KRAS' AND s.ncbi_taxon_id = 10116 AND r.symbol = 'Kras'
           AND o.sources LIKE '%NCBI%' AND o.n_orthologs = 1]', 1, 1);
    check_between('CSK -> Csk (Entrez 315707), geht in OMA über die Isoform verloren',
        q'[SELECT COUNT(*) FROM v_orthology o JOIN gene h ON h.gene_id = o.gene_id
           JOIN gene r ON r.gene_id = o.ortholog_gene_id
           JOIN gene_alias a ON a.gene_id = r.gene_id AND a.alias_type = 'ENTREZ' AND a.value = '315707'
           WHERE h.symbol = 'CSK' AND r.symbol = 'Csk']', 1, 1);
    check_between('kein Ratten-Gen doppelt: neben einem NCBI-Ortholog kein Ortholog nur über OMA-ID',
        q'[SELECT COUNT(*) FROM orthology o JOIN species s ON s.species_id = o.species_id_2
           WHERE s.ncbi_taxon_id = 10116 AND o.source = 'OMA'
           AND NOT EXISTS (SELECT 1 FROM gene_alias a WHERE a.gene_id = o.gene_id_2 AND a.alias_type = 'ENTREZ')
           AND EXISTS (SELECT 1 FROM orthology n WHERE n.source = 'NCBI' AND n.gene_id_1 = o.gene_id_1)]', 0, 0);
    check_between('Ratten-Symbole aus NCBI: Entrez 24525 = Kras, 29261 = Tyms',
        q'[SELECT COUNT(*) FROM v_gene_lookup WHERE ncbi_taxon_id = 10116
           AND (name, symbol) IN (('24525', 'Kras'), ('29261', 'Tyms'))]', 2, 2);
    check_between('weniger als 1 % der Ratten-Gene mit Entrez-ID haben ein ID-artiges Symbol (Promille)',
        q'[SELECT ROUND(1000 * AVG(CASE WHEN REGEXP_LIKE(g.symbol,
               '^([OPQ][0-9][A-Z0-9]{3}[0-9]|[A-NR-Z][0-9]([A-Z][A-Z0-9]{2}[0-9]){1,2})$|^ENS|^[NX]P_|^[0-9]+$')
               THEN 1 ELSE 0 END))
           FROM gene g JOIN species s ON s.species_id = g.species_id WHERE s.ncbi_taxon_id = 10116
           AND EXISTS (SELECT 1 FROM gene_alias a WHERE a.gene_id = g.gene_id AND a.alias_type = 'ENTREZ')]', 0, 9);
    check_between('rund 65 menschliche SL-Gene mit E. coli-Ortholog',
        q'[SELECT COUNT(DISTINCT o.gene_id) FROM v_orthology o
           JOIN species s ON s.species_id = o.ortholog_species_id
           JOIN interaction i ON o.gene_id IN (i.gene_a_id, i.gene_b_id)
           JOIN interaction_type t ON t.type_id = i.type_id
           WHERE s.ncbi_taxon_id = 83333 AND t.psi_mi_code = 'MI:2370']', 60, 70);
    check_between('rund 485 E. coli-Gene mit menschlichem Ortholog',
        q'[SELECT COUNT(DISTINCT o.gene_id) FROM v_orthology o
           JOIN species s1 ON s1.species_id = o.species_id JOIN species s2 ON s2.species_id = o.ortholog_species_id
           WHERE s1.ncbi_taxon_id = 83333 AND s2.ncbi_taxon_id = 9606]', 470, 500);
    check_between('OMA ohne Entrez-ID beim Menschen: HSP90AB1 -> htpG über RefSeq NP_001258899 zugeordnet',
        q'[SELECT COUNT(*) FROM orthology o JOIN gene h ON h.gene_id = o.gene_id_1
           JOIN gene e ON e.gene_id = o.gene_id_2 JOIN species s ON s.species_id = e.species_id
           WHERE h.symbol = 'HSP90AB1' AND e.symbol = 'htpG' AND s.ncbi_taxon_id = 83333 AND o.source = 'OMA']', 1, 1);

    DBMS_OUTPUT.PUT_LINE('--- Views');
    check_between('v_gene_lookup: H13 -> HM13 (Mensch)',
        q'[SELECT COUNT(*) FROM v_gene_lookup WHERE ncbi_taxon_id = 9606 AND name_upper = 'H13' AND symbol = 'HM13']',
        1, 1);
    check_between('v_gene_lookup: 7298 -> TYMS',
        q'[SELECT COUNT(*) FROM v_gene_lookup WHERE ncbi_taxon_id = 9606 AND name = '7298' AND symbol = 'TYMS']', 1, 1);
    check_between('v_orthology: TYMS <-> thyA in beiden Richtungen',
        q'[SELECT COUNT(*) FROM v_orthology o JOIN gene g1 ON g1.gene_id = o.gene_id
           JOIN gene g2 ON g2.gene_id = o.ortholog_gene_id
           WHERE (g1.symbol, g2.symbol) IN (('TYMS', 'thyA'), ('thyA', 'TYMS'))]', 2, 2);
    check_between('v_orthology: TYMS <-> Tyms eine Zeile pro Richtung, Quellen NCBI, OMA, eindeutig',
        q'[SELECT COUNT(*) FROM v_orthology o JOIN gene g1 ON g1.gene_id = o.gene_id
           JOIN gene g2 ON g2.gene_id = o.ortholog_gene_id
           WHERE (g1.symbol, g2.symbol) IN (('TYMS', 'Tyms'), ('Tyms', 'TYMS'))
           AND o.sources = 'NCBI, OMA' AND o.n_orthologs = 1]', 2, 2);
    check_between('v_orthology: jedes Paar pro Richtung genau einmal',
        q'[SELECT COUNT(*) FROM (SELECT gene_id, ortholog_gene_id FROM v_orthology
           GROUP BY gene_id, ortholog_gene_id HAVING COUNT(*) > 1)]', 0, 0);
    check_between('v_sl_pair: kein E. coli-Paar mit Score über -20',
        q'[SELECT COUNT(*) FROM v_sl_pair p JOIN species s USING (species_id)
           WHERE s.ncbi_taxon_id = 83333 AND (p.min_score > -20 OR p.min_score IS NULL)]', 0, 0);
    check_between('v_sl_pair: jedes Paar genau einmal',
        q'[SELECT COUNT(*) FROM (SELECT species_id, gene_a_id, gene_b_id FROM v_sl_pair
           GROUP BY species_id, gene_a_id, gene_b_id HAVING COUNT(*) > 1)]', 0, 0);
    check_between('v_sl_support: rund 1.580 menschliche Paare von E. coli gestützt',
        q'[SELECT COUNT(*) FROM v_sl_support v JOIN species s ON s.species_id = v.support_species_id
           WHERE s.ncbi_taxon_id = 83333]', 1540, 1620);
    check_between('v_sl_support: kein Paar aus zwei gleichen Genen',
        'SELECT COUNT(*) FROM v_sl_support WHERE human_gene_a_id >= human_gene_b_id', 0, 0);
    check_between('v_sl_target: BRCA1 -> PARP1, gestützt vom Menschen, probability 1/3',
        q'[SELECT COUNT(*) FROM v_sl_target WHERE query_symbol = 'BRCA1' AND target_symbol = 'PARP1'
           AND support_species = 'Mensch' AND ABS(probability - 1/3) < 1e-9]', 1, 1);
    check_between('v_sl_target: beide Richtungen gleich viele Zeilen',
        q'[SELECT ABS((SELECT COUNT(*) FROM v_sl_target t1 WHERE t1.query_gene_id < t1.target_gene_id)
                    - (SELECT COUNT(*) FROM v_sl_target t2 WHERE t2.query_gene_id > t2.target_gene_id)) FROM dual]',
        0, 0);

    DBMS_OUTPUT.PUT_LINE('--- get_sl_partners');
    check_between('BRCA1 liefert PARP1',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners('BRCA1')) WHERE target_symbol = 'PARP1']', 1, 1);
    check_between('h13 wird zu HM13 aufgelöst (alle Zeilen query_symbol = HM13)',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners('h13')) WHERE query_symbol <> 'HM13']', 0, 0);
    check_between('Entrez-ID 672 liefert dieselben Partner wie BRCA1',
        q'[SELECT ABS((SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners('672')))
                    - (SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners('BRCA1')))) FROM dual]', 0, 0);
    expect_error('unbekanntes Gen bricht mit ORA-20001 ab',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners('GIBTESNICHT'))]', -20001);

    DBMS_OUTPUT.PUT_LINE('--- get_sl_partners_ranked');
    check_between('BRCA1 -> PARP1 mit throughput HTP und Zelllinie HeLa',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1'))
           WHERE target_symbol = 'PARP1' AND throughput = 'HTP' AND cell_lines = 'HeLa']', 1, 1);
    check_between('KRAS: erste Zeile ist HTP (staerkste Evidenz zuerst)',
        q'[SELECT COUNT(*) FROM (SELECT throughput FROM TABLE(sl_api.get_sl_partners_ranked('KRAS')) FETCH FIRST 1 ROWS ONLY)
           WHERE throughput = 'HTP']', 1, 1);
    check_between('KRAS: rund 738 HTP-Partner',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('KRAS')) WHERE throughput = 'HTP']', 700, 780);
    -- Sortierung: Rang = Throughput-Gruppe (HTP 1, LTP 2, unbekannt 3), darin best_score aufsteigend (NULL zuletzt).
    -- Der Rang darf von Zeile zu Zeile nie kleiner werden.
    check_between('KRAS: Sortierung nach throughput und best_score monoton',
        q'[SELECT COUNT(*) FROM (SELECT CASE WHEN LAG(k) OVER (ORDER BY rn) > k THEN 1 END AS verstoss FROM
           (SELECT ROWNUM AS rn, CASE throughput WHEN 'HTP' THEN 1 WHEN 'LTP' THEN 2 ELSE 3 END * 1000000
                   + NVL(best_score, 999999) AS k FROM TABLE(sl_api.get_sl_partners_ranked('KRAS')))) WHERE verstoss = 1]',
        0, 0);
    check_between('CSK: Sortierung nach throughput und best_score monoton',
        q'[SELECT COUNT(*) FROM (SELECT CASE WHEN LAG(k) OVER (ORDER BY rn) > k THEN 1 END AS verstoss FROM
           (SELECT ROWNUM AS rn, CASE throughput WHEN 'HTP' THEN 1 WHEN 'LTP' THEN 2 ELSE 3 END * 1000000
                   + NVL(best_score, 999999) AS k FROM TABLE(sl_api.get_sl_partners_ranked('CSK')))) WHERE verstoss = 1]',
        0, 0);
    check_between('nur HTP, LTP oder NULL als throughput',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('KRAS'))
           WHERE throughput NOT IN ('HTP', 'LTP')]', 0, 0);
    check_between('Zaehlspalten stimmig: n_htp + n_ltp <= n_interactions, kein Partner ohne Messung',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('KRAS'))
           WHERE n_htp + n_ltp > n_interactions OR n_interactions < 1]', 0, 0);
    check_between('kein Gen ist sein eigener Partner',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('KRAS')) WHERE query_gene_id = target_gene_id]', 0, 0);
    -- Menschliche Evidenz ist eine Teilmenge aller (auch über Orthologie) gestützten Paare
    check_between('jeder Partner kommt auch in get_sl_partners vor',
        q'[SELECT COUNT(*) FROM (SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners_ranked('KRAS'))
           MINUS SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners('KRAS')))]', 0, 0);
    check_between('h13 wird zu HM13 aufgeloest (alle Zeilen query_symbol = HM13)',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('h13')) WHERE query_symbol <> 'HM13']', 0, 0);
    check_between('Entrez-ID 672 liefert dieselben Partner wie BRCA1',
        q'[SELECT COUNT(*) FROM ((SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners_ranked('672'))
           MINUS SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1')))
           UNION ALL (SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners_ranked('BRCA1'))
           MINUS SELECT target_gene_id FROM TABLE(sl_api.get_sl_partners_ranked('672'))))]', 0, 0);
    expect_error('unbekanntes Gen bricht mit ORA-20001 ab',
        q'[SELECT COUNT(*) FROM TABLE(sl_api.get_sl_partners_ranked('GIBTESNICHT'))]', -20001);

    DBMS_OUTPUT.PUT_LINE('---');
    DBMS_OUTPUT.PUT_LINE(CASE WHEN v_fails = 0 THEN 'ALLE ' || v_tests || ' PRÜFUNGEN PASS'
                              ELSE v_fails || ' von ' || v_tests || ' Prüfungen FAIL' END);
END;
/
