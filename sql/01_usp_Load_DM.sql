/* =====================================================================
   usp_Load_DM : alimente le Data Mart (étoile) à partir du DWH
   Base : GoVentes_DM  |  Instance : .\SQLEXPRESS
   Incrémentale : relancée sans changement à la source, elle n'ajoute rien.
   Version corrigée : bloc DimBranch_maj (UPDATE de type 1) ajouté.
   ===================================================================== */
USE [GoVentes_DM]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO

CREATE OR ALTER PROCEDURE [dbo].[usp_Load_DM]
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @n int;

    -- DimBranch : nouvelles succursales
    INSERT INTO dbo.DimBranch (BRANCH_CODE, CITY, PROV_STATE, COUNTRY_CODE)
    SELECT S.BRANCH_CODE, S.CITY, S.PROV_STATE, S.COUNTRY_CODE
    FROM GoVentes_DWH.dbo.branch AS S
    WHERE S.IsCurrent = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.DimBranch AS T WHERE T.BRANCH_CODE = S.BRANCH_CODE);
    SET @n = @@ROWCOUNT;
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'DimBranch', @n);

    -- DimBranch : mise à jour de type 1 (écrasement) des succursales modifiées.
    -- EXCEPT traite deux NULL comme égaux, ce qu'un simple <> ne fait pas.
    UPDATE T
    SET T.CITY = S.CITY, T.PROV_STATE = S.PROV_STATE, T.COUNTRY_CODE = S.COUNTRY_CODE
    FROM dbo.DimBranch AS T
    JOIN GoVentes_DWH.dbo.branch AS S
      ON S.BRANCH_CODE = T.BRANCH_CODE AND S.IsCurrent = 1
    WHERE EXISTS (
        SELECT S.CITY, S.PROV_STATE, S.COUNTRY_CODE
        EXCEPT
        SELECT T.CITY, T.PROV_STATE, T.COUNTRY_CODE
    );
    SET @n = @@ROWCOUNT;
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'DimBranch_maj', @n);

    -- DimProduit
    INSERT INTO dbo.DimProduit (PRODUCT_NUMBER, BASE_PRODUCT_NUMBER, INTRODUCTION_DATE, DISCONTINUED_DATE,
                                PRODUCT_TYPE_CODE, PRODUCT_COLOR_CODE, PRODUCT_SIZE_CODE, PRODUCT_BRAND_CODE,
                                PRODUCTION_COST, GROSS_MARGIN)
    SELECT S.PRODUCT_NUMBER, S.BASE_PRODUCT_NUMBER, S.INTRODUCTION_DATE, S.DISCONTINUED_DATE,
           S.PRODUCT_TYPE_CODE, S.PRODUCT_COLOR_CODE, S.PRODUCT_SIZE_CODE, S.PRODUCT_BRAND_CODE,
           S.PRODUCTION_COST, S.GROSS_MARGIN
    FROM GoVentes_DWH.dbo.product AS S
    WHERE S.IsCurrent = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.DimProduit AS T WHERE T.PRODUCT_NUMBER = S.PRODUCT_NUMBER);
    SET @n = @@ROWCOUNT;
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'DimProduit', @n);

    -- DimClient (le nom du détaillant vient de order_header)
    INSERT INTO dbo.DimClient (RETAILER_CONTACT_CODE, RETAILER_SITE_CODE, RETAILER_NAME, FIRST_NAME, LAST_NAME,
                               GENDER_CODE, JOB_POSITION_EN, JOB_POSITION_FR, PHONE_NUMBER, EMAIL)
    SELECT S.RETAILER_CONTACT_CODE, S.RETAILER_SITE_CODE, H.RETAILER_NAME, S.FIRST_NAME, S.LAST_NAME,
           S.GENDER_CODE, S.JOB_POSITION_EN, S.JOB_POSITION_FR, S.PHONE_NUMBER, S.EMAIL
    FROM GoVentes_DWH.dbo.retailer_contact AS S
    LEFT JOIN (SELECT RETAILER_CONTACT_CODE, MAX(RETAILER_NAME) AS RETAILER_NAME
               FROM GoVentes_DWH.dbo.order_header
               WHERE IsCurrent = 1
               GROUP BY RETAILER_CONTACT_CODE) AS H
           ON H.RETAILER_CONTACT_CODE = S.RETAILER_CONTACT_CODE
    WHERE S.IsCurrent = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.DimClient AS T WHERE T.RETAILER_CONTACT_CODE = S.RETAILER_CONTACT_CODE);
    SET @n = @@ROWCOUNT;
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'DimClient', @n);

    -- DimDate : toutes les dates entre la plus ancienne et la plus récente
    DECLARE @d1 date, @d2 date;
    SELECT @d1 = MIN(x.d), @d2 = MAX(x.d)
    FROM (SELECT CAST(ORDER_DATE AS date) AS d FROM GoVentes_DWH.dbo.order_header WHERE IsCurrent = 1
          UNION ALL
          SELECT CAST(ORDER_CLOSE_DATE AS date) FROM GoVentes_DWH.dbo.order_header WHERE IsCurrent = 1
          UNION ALL
          SELECT CAST(SHIP_DATE AS date) FROM GoVentes_DWH.dbo.order_details WHERE IsCurrent = 1) AS x
    WHERE x.d IS NOT NULL;

    SET @n = 0;
    IF @d1 IS NOT NULL
    BEGIN
        ;WITH dates AS (
            SELECT @d1 AS d
            UNION ALL
            SELECT DATEADD(DAY, 1, d) FROM dates WHERE d < @d2
        )
        INSERT INTO dbo.DimDate (DATE_KEY, FULL_DATE, JOUR, MOIS, TRIMESTRE, ANNEE, JOUR_SEMAINE)
        SELECT CONVERT(int, CONVERT(char(8), d, 112)), d, DAY(d), MONTH(d),
               DATEPART(QUARTER, d), YEAR(d), DATEPART(WEEKDAY, d)
        FROM dates
        WHERE NOT EXISTS (SELECT 1 FROM dbo.DimDate AS T
                          WHERE T.DATE_KEY = CONVERT(int, CONVERT(char(8), dates.d, 112)))
        OPTION (MAXRECURSION 0);
        SET @n = @@ROWCOUNT;
    END
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'DimDate', @n);

    -- FaitVentes : une ligne par ligne de commande ; clé -1 si la dimension est inconnue
    INSERT INTO dbo.FaitVentes (ORDER_DETAIL_CODE, ORDER_NUMBER, PRODUCT_KEY, BRANCH_KEY, CLIENT_KEY,
                                ORDER_DATE_KEY, SHIP_DATE_KEY, CLOSE_DATE_KEY,
                                SALES_STAFF_CODE, ORDER_METHOD_CODE, PROMOTION_CODE,
                                QUANTITY, UNIT_COST, UNIT_PRICE, UNIT_SALE_PRICE,
                                MONTANT_VENTE, COUT_TOTAL, MARGE)
    SELECT D.ORDER_DETAIL_CODE, D.ORDER_NUMBER,
           ISNULL(P.PRODUCT_KEY, -1),
           ISNULL(B.BRANCH_KEY, -1),
           ISNULL(C.CLIENT_KEY, -1),
           ISNULL(CONVERT(int, CONVERT(char(8), H.ORDER_DATE, 112)), -1),
           ISNULL(CONVERT(int, CONVERT(char(8), D.SHIP_DATE, 112)), -1),
           ISNULL(CONVERT(int, CONVERT(char(8), H.ORDER_CLOSE_DATE, 112)), -1),
           H.SALES_STAFF_CODE, H.ORDER_METHOD_CODE, D.PROMOTION_CODE,
           D.QUANTITY, D.UNIT_COST, D.UNIT_PRICE, D.UNIT_SALE_PRICE,
           D.QUANTITY * D.UNIT_SALE_PRICE,
           D.QUANTITY * D.UNIT_COST,
           D.QUANTITY * D.UNIT_SALE_PRICE - D.QUANTITY * D.UNIT_COST
    FROM GoVentes_DWH.dbo.order_details AS D
    LEFT JOIN GoVentes_DWH.dbo.order_header AS H
           ON H.ORDER_NUMBER = D.ORDER_NUMBER AND H.IsCurrent = 1
    LEFT JOIN dbo.DimProduit AS P ON P.PRODUCT_NUMBER = D.PRODUCT_NUMBER
    LEFT JOIN dbo.DimBranch  AS B ON B.BRANCH_CODE = H.SALES_BRANCH_CODE
    LEFT JOIN dbo.DimClient  AS C ON C.RETAILER_CONTACT_CODE = H.RETAILER_CONTACT_CODE
    WHERE D.IsCurrent = 1
      AND NOT EXISTS (SELECT 1 FROM dbo.FaitVentes AS F WHERE F.ORDER_DETAIL_CODE = D.ORDER_DETAIL_CODE);
    SET @n = @@ROWCOUNT;
    INSERT INTO dbo.etl_log (etape, nb_lignes) VALUES (N'FaitVentes', @n);
END
GO
