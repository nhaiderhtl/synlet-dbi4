-- Example 1: human SL partners of a gene. For BRCA1 this returns TONSL, SETX, PARP1 and others:
SELECT CASE WHEN i.gene_a_id = g.gene_id THEN gb.symbol ELSE ga.symbol END AS partner,
       t.psi_mi_code, COUNT(*) AS n
FROM   gene g
JOIN   species s          ON s.species_id = g.species_id AND s.ncbi_taxon_id = 9606
JOIN   interaction i      ON g.gene_id IN (i.gene_a_id, i.gene_b_id)
JOIN   interaction_type t ON t.type_id = i.type_id
JOIN   gene ga ON ga.gene_id = i.gene_a_id
JOIN   gene gb ON gb.gene_id = i.gene_b_id
WHERE  g.symbol = 'BRCA1'
  AND  t.counts_as_sl = 'Y' AND (t.score_max IS NULL OR i.score <= t.score_max)
GROUP  BY CASE WHEN i.gene_a_id = g.gene_id THEN gb.symbol ELSE ga.symbol END, t.psi_mi_code
ORDER  BY n DESC;

-- Example 2: human pairs supported by E. coli. This uses SL pairs in E. coli (score ≤ −20) that map to humans through 1:1 orthologs, for example GALK1–SLC26A11 via galK–dauA:
SELECT h1.symbol a, h2.symbol b, e1.symbol ecoli_a, e2.symbol ecoli_b, MIN(i.score) best_score
FROM   interaction i
JOIN   interaction_type t ON t.type_id = i.type_id AND t.psi_mi_code = 'MI:2373'
JOIN   orthology o1 ON o1.gene_id_2 = i.gene_a_id
JOIN   orthology o2 ON o2.gene_id_2 = i.gene_b_id
JOIN   gene h1 ON h1.gene_id = o1.gene_id_1
JOIN   gene h2 ON h2.gene_id = o2.gene_id_1
JOIN   gene e1 ON e1.gene_id = i.gene_a_id
JOIN   gene e2 ON e2.gene_id = i.gene_b_id
WHERE  i.score <= t.score_max AND o1.ortholog_type = '1:1' AND o2.ortholog_type = '1:1'
GROUP  BY h1.symbol, h2.symbol, e1.symbol, e2.symbol
ORDER  BY best_score;