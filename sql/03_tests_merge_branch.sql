/* =====================================================================
   Tests des trois clauses du MERGE sur la table branch
   Instance : .\SQLEXPRESS
   Après chaque modification de la source : exécuter le package depuis
   SSISDB (Execute), puis lancer la requête de vérification.
   ===================================================================== */

-- 0. Sauvegarde des lignes qu'on va toucher
SELECT * INTO GoVentes_STG.dbo.test_backup_branch
FROM goventes.dbo.branch
WHERE BRANCH_CODE IN (6, 23);

-------------------------------------------------------------------------
-- Scénario A : MODIFICATION (WHEN MATCHED)
-------------------------------------------------------------------------
UPDATE goventes.dbo.branch
SET CITY = N'Paris-TEST', CITY_MB = N'Paris-TEST'
WHERE BRANCH_CODE = 6;
-- >>> exécuter le package <<<
SELECT BRANCH_CODE, CITY, IsCurrent, DateDebutValidite, DateFinValidite
FROM GoVentes_DWH.dbo.branch WHERE BRANCH_CODE = 6 ORDER BY DateDebutValidite;
-- Attendu : Paris (fermée) + Paris-TEST (courante)

-------------------------------------------------------------------------
-- Scénario B : SUPPRESSION (NOT MATCHED BY SOURCE)
-------------------------------------------------------------------------
DELETE FROM goventes.dbo.branch WHERE BRANCH_CODE = 23;
-- >>> exécuter le package <<<
SELECT BRANCH_CODE, CITY, IsCurrent, DateDebutValidite, DateFinValidite
FROM GoVentes_DWH.dbo.branch WHERE BRANCH_CODE = 23;
-- Attendu : Lyon, IsCurrent = 0, DateFinValidite remplie (ligne conservée)

-------------------------------------------------------------------------
-- Scénario C : AJOUT (NOT MATCHED BY TARGET)
-------------------------------------------------------------------------
INSERT INTO goventes.dbo.branch
(BRANCH_CODE, ADDRESS1, CITY, CITY_MB, POSTAL_ZONE, COUNTRY_CODE, ORGANIZATION_CODE, WAREHOUSE_BRANCH_CODE)
VALUES (99, N'1 rue du Test', N'Rabat-TEST', N'Rabat-TEST', N'TEST-001', 6001, N'099', 38);
-- >>> exécuter le package <<<
SELECT BRANCH_CODE, CITY, IsCurrent, DateDebutValidite, DateFinValidite
FROM GoVentes_DWH.dbo.branch WHERE BRANCH_CODE = 99;
SELECT * FROM GoVentes_DM.dbo.DimBranch WHERE BRANCH_CODE = 99;
-- Attendu : ligne courante dans le DWH, puis ajoutée dans DimBranch

-------------------------------------------------------------------------
-- Scénario D : RESTAURATION de la source
-------------------------------------------------------------------------
DELETE FROM goventes.dbo.branch WHERE BRANCH_CODE = 99;

UPDATE goventes.dbo.branch
SET CITY = N'Paris', CITY_MB = N'Paris'
WHERE BRANCH_CODE = 6;

INSERT INTO goventes.dbo.branch
SELECT * FROM GoVentes_STG.dbo.test_backup_branch WHERE BRANCH_CODE = 23;
-- >>> exécuter le package <<<
-- Avant la correction du ON (IsCurrent = 1), Lyon restait fermée.
-- Après correction : 2 lignes pour Lyon (une fermée, une courante).

-- Nettoyage final (facultatif)
-- DROP TABLE GoVentes_STG.dbo.test_backup_branch;
