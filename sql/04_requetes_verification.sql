/* Requêtes de contrôle (instance .\SQLEXPRESS) */

-- Historique des succursales testées
SELECT BRANCH_CODE, CITY, IsCurrent, DateDebutValidite, DateFinValidite
FROM GoVentes_DWH.dbo.branch
WHERE BRANCH_CODE IN (6, 23, 99)
ORDER BY BRANCH_CODE, DateDebutValidite;

-- Une seule version courante par succursale (les deux nombres doivent être égaux)
SELECT COUNT(*) AS nb_courantes,
       COUNT(DISTINCT BRANCH_CODE) AS nb_codes_courants
FROM GoVentes_DWH.dbo.branch
WHERE IsCurrent = 1;

-- Data Mart : suivi des modifications
SELECT * FROM GoVentes_DM.dbo.DimBranch WHERE BRANCH_CODE IN (6, 23, 99);
SELECT * FROM GoVentes_DM.dbo.etl_log WHERE etape = N'DimBranch_maj' ORDER BY log_id DESC;

-- Nombre de lignes par table du Data Mart
SELECT t.name AS table_name, SUM(p.rows) AS nb_lignes
FROM GoVentes_DM.sys.tables t
JOIN GoVentes_DM.sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0,1)
GROUP BY t.name
ORDER BY t.name;

-- Journal des dernières exécutions
SELECT TOP 10 * FROM GoVentes_DM.dbo.etl_log ORDER BY log_id DESC;

-- Paramètre régional vu par SQL Server (doit être 1036)
SELECT SERVERPROPERTY('LCID') AS LCID, SERVERPROPERTY('Collation') AS Collation;
