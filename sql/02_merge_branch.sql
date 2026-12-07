/* =====================================================================
   MERGE_branch : historisation de la table branch (Staging -> DWH)
   C'est le contenu de la tâche Execute SQL "MERGE_branch" du package.
   Les 4 autres tâches (product, retailer_contact, order_header,
   order_details) suivent le même modèle.

   Modèle SCD de type 2 :
     - WHEN NOT MATCHED BY TARGET : nouvelle clé  -> insertion (IsCurrent = 1)
     - WHEN MATCHED + RowHash différent : modification -> ancienne version fermée
     - WHEN NOT MATCHED BY SOURCE : clé disparue -> version fermée (suppression logique)
   Un MERGE ne fait qu'une action par ligne : les clés fermées sont notées via
   OUTPUT dans @Updates, puis un INSERT final crée la nouvelle version.

   Correction apportée : "AND Target.IsCurrent = 1" dans le ON, pour qu'une clé
   supprimée puis réapparue soit réactivée.
   ===================================================================== */
DECLARE @Updates TABLE ([BRANCH_CODE] [int] NOT NULL);

-- 1. MERGE
INSERT INTO @Updates
SELECT BRANCH_CODE
FROM (
    MERGE [GoVentes_DWH].[dbo].[branch] AS Target
    USING [GoVentes_STG].[dbo].[branch] AS Source
    ON (Target.BRANCH_CODE = Source.BRANCH_CODE AND Target.IsCurrent = 1)

    -- A) Nouvelle ligne
    WHEN NOT MATCHED BY Target THEN
        INSERT (
            BRANCH_CODE, ADDRESS1, ADDRESS1_MB, ADDRESS2, ADDRESS2_MB,
            CITY, CITY_MB, PROV_STATE, PROV_STATE_MB, POSTAL_ZONE,
            COUNTRY_CODE, ORGANIZATION_CODE, WAREHOUSE_BRANCH_CODE,
            Rowhash, IsCurrent, DateDebutValidite, DateFinValidite, DateChargementETL
        )
        VALUES (
            Source.BRANCH_CODE, Source.ADDRESS1, Source.ADDRESS1_MB,
            Source.ADDRESS2, Source.ADDRESS2_MB,
            Source.CITY, Source.CITY_MB, Source.PROV_STATE,
            Source.PROV_STATE_MB, Source.POSTAL_ZONE,
            Source.COUNTRY_CODE, Source.ORGANIZATION_CODE,
            Source.WAREHOUSE_BRANCH_CODE,
            Source.RowHash, 1, GETDATE(), NULL, GETDATE()
        )

    -- B) Ligne modifiée : on ferme l'ancienne version
    WHEN MATCHED AND
        (Target.Rowhash <> Source.RowHash OR Target.Rowhash IS NULL)
        AND Target.IsCurrent = 1
    THEN
        UPDATE SET
            Target.IsCurrent = 0,
            Target.DateFinValidite = GETDATE()

    -- C) Ligne supprimée à la source : suppression logique
    WHEN NOT MATCHED BY Source AND Target.IsCurrent = 1 THEN
        UPDATE SET
            Target.IsCurrent = 0,
            Target.DateFinValidite = GETDATE()

    OUTPUT $action, INSERTED.BRANCH_CODE
) AS AllUpdates (ActionType, BRANCH_CODE)
WHERE AllUpdates.ActionType = 'UPDATE';

-- 2. INSERT FINAL : nouvelle version courante des lignes modifiées
INSERT INTO [GoVentes_DWH].[dbo].[branch] (
    BRANCH_CODE, ADDRESS1, ADDRESS1_MB, ADDRESS2, ADDRESS2_MB,
    CITY, CITY_MB, PROV_STATE, PROV_STATE_MB, POSTAL_ZONE,
    COUNTRY_CODE, ORGANIZATION_CODE, WAREHOUSE_BRANCH_CODE,
    Rowhash, IsCurrent, DateDebutValidite, DateFinValidite, DateChargementETL
)
SELECT
    Source.BRANCH_CODE, Source.ADDRESS1, Source.ADDRESS1_MB,
    Source.ADDRESS2, Source.ADDRESS2_MB,
    Source.CITY, Source.CITY_MB, Source.PROV_STATE,
    Source.PROV_STATE_MB, Source.POSTAL_ZONE,
    Source.COUNTRY_CODE, Source.ORGANIZATION_CODE,
    Source.WAREHOUSE_BRANCH_CODE,
    Source.RowHash, 1, GETDATE(), NULL, GETDATE()
FROM [GoVentes_STG].[dbo].[branch] Source
WHERE EXISTS (
    SELECT *
    FROM @Updates Updates
    WHERE Updates.[BRANCH_CODE] = Source.[BRANCH_CODE]
);
