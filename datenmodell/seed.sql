-- =====================================================================================================================
-- SynLet: Referenzdaten. Direkt nach ddl.sql ausführen (in leere Tabellen).
-- =====================================================================================================================

-- Spezies, die geladen werden. Weitere Spezies brauchen nur eine weitere Zeile.
INSERT INTO species (ncbi_taxon_id, scientific_name, common_name) VALUES (9606,  'Homo sapiens',          'Mensch');
INSERT INTO species (ncbi_taxon_id, scientific_name, common_name) VALUES (10116, 'Rattus norvegicus',     'Ratte');
INSERT INTO species (ncbi_taxon_id, scientific_name, common_name) VALUES (83333, 'Escherichia coli K-12', 'E. coli');

-- Interaktionsarten, die als SL zählen. Namen wie in BioGRID.
-- MI:2373 zählt nur bis Score -20 (siehe docs/ERD.md, "Offene Punkte").
INSERT INTO interaction_type (psi_mi_code, name, counts_as_sl, score_max)
    VALUES ('MI:2370', 'synthetic lethality (sensu biogrid)', 'Y', NULL);
INSERT INTO interaction_type (psi_mi_code, name, counts_as_sl, score_max)
    VALUES ('MI:2369', 'synthetic growth defect (sensu biogrid)', 'Y', NULL);
INSERT INTO interaction_type (psi_mi_code, name, counts_as_sl, score_max)
    VALUES ('MI:2373', 'negative genetic interaction (sensu biogrid)', 'Y', -20);

COMMIT;
