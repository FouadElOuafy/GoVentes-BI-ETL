/* Exemple d'analyse sur l'étoile : ventes et marge par année */
SELECT d.ANNEE,
       COUNT(*)                       AS nb_lignes_commande,
       SUM(f.QUANTITY)                AS quantite_vendue,
       SUM(f.MONTANT_VENTE)           AS chiffre_affaires,
       SUM(f.MARGE)                   AS marge_totale
FROM GoVentes_DM.dbo.FaitVentes AS f
JOIN GoVentes_DM.dbo.DimDate    AS d ON d.DATE_KEY = f.ORDER_DATE_KEY
GROUP BY d.ANNEE
ORDER BY d.ANNEE;
