<div align="center">

# 🏬 GoVentes : Entrepôt de données & ETL de bout en bout

**De la base de commandes brute à un modèle en étoile prêt pour l'analyse, avec SQL Server et SSIS**

![SQL Server](https://img.shields.io/badge/SQL%20Server-CC2927?style=for-the-badge&logo=microsoftsqlserver&logoColor=white)
![SSIS](https://img.shields.io/badge/SSIS-ETL-0078D4?style=for-the-badge)
![T-SQL](https://img.shields.io/badge/T--SQL-MERGE%20%C2%B7%20CTE-5C2D91?style=for-the-badge)
![Visual Studio](https://img.shields.io/badge/Visual%20Studio-5C2D91?style=for-the-badge&logo=visualstudio&logoColor=white)
![Data Warehouse](https://img.shields.io/badge/Data%20Warehouse-Star%20Schema-2E8B57?style=for-the-badge)

</div>

---

## ✨ En bref

| | |
|---|---|
| 🎯 **Objectif** | Construire une chaîne **ETL** qui alimente un **Data Warehouse historisé** puis un **Data Mart en étoile** pour analyser les ventes et les marges |
| 📦 **Volume traité** | **446 024** lignes de commande, de la source jusqu'à l'étoile, **sans perte** |
| ⏱️ **Exécution** | Package complet en **≈ 27 secondes** |
| 🧱 **Architecture** | Source → Staging → Data Warehouse (historique) → Data Mart (étoile) |
| 🔄 **Historisation** | Gestion des versions par `MERGE` (SCD type 2) avec `RowHash` et `IsCurrent` |
| 🚀 **Déploiement** | Projet déployé dans le catalogue **SSISDB** et exécuté sur le serveur |
| 🧪 **Tests** | Les 3 clauses du `MERGE` testées en modifiant la source, **2 défauts détectés et corrigés** |

> Projet académique réalisé dans le cadre de la formation *Big Data et Systèmes Intelligents*.
> Les données sources ne sont pas incluses dans ce dépôt.

---

## 🗺️ Architecture

```mermaid
flowchart LR
    A[(goventes<br/>Source)] -->|1. Purge_STG<br/>2. Load_Staging| B[(GoVentes_STG<br/>Staging)]
    B -->|3. Load_DataWarehouse<br/>5 MERGE| C[(GoVentes_DWH<br/>Entrepôt historisé)]
    C -->|4. Load_DM_Star<br/>usp_Load_DM| D[(GoVentes_DM<br/>Data Mart en étoile)]
    D --> E[Analyse<br/>ventes · marge]
```

| Couche | Base | Rôle |
|---|---|---|
| **Source** | `goventes` | Base de commandes opérationnelle, jamais modifiée par l'ETL |
| **Staging** | `GoVentes_STG` | Copie brute, **vidée puis rechargée** à chaque exécution, avec un `RowHash` par ligne |
| **Data Warehouse** | `GoVentes_DWH` | Même structure + colonnes de suivi (`IsCurrent`, `DateDebutValidite`, `DateFinValidite`) pour **conserver l'historique** |
| **Data Mart** | `GoVentes_DM` | Modèle en étoile : 1 table de faits, 4 dimensions, 1 journal |

Deux instances SQL Server sont utilisées : **`.\SQLEXPRESS`** héberge les 4 bases, **`localhost`** héberge le catalogue **SSISDB** qui exécute le package.

![Les deux instances dans SSMS](docs/images/02-ssms-deux-instances.png)

---

## 🤖 Le package SSIS

Quatre conteneurs s'enchaînent en *On Success* : si l'un échoue, les suivants ne démarrent pas.

![Package SSIS](docs/images/01-package-ssis-4-conteneurs.png)

| Conteneur | Contenu | Rôle |
|---|---|---|
| `Purge_STG` | 1 Execute SQL Task | `TRUNCATE` des 5 tables du Staging |
| `Load_Staging` | 5 Data Flow Tasks | Lecture de la source, calcul du `RowHash`, écriture dans le Staging |
| `Load_DataWarehouse` | 5 tâches `MERGE` | Historisation dans le DWH |
| `Load_DM_Star` | 1 Execute SQL Task | Exécute la procédure `usp_Load_DM` |

Les 5 tables transportées : `branch`, `product`, `retailer_contact`, `order_header`, `order_details`.

---

## 🔄 Historisation avec `MERGE` (SCD type 2)

Le `MERGE` compare le Staging (nouveau) et le DWH (existant) sur la clé métier et le `RowHash` :

| Clause | Situation | Action |
|---|---|---|
| `WHEN MATCHED` | La clé existe des deux côtés et le contenu a changé | Ferme l'ancienne version (`IsCurrent = 0`) |
| `WHEN NOT MATCHED BY TARGET` | Nouvelle clé dans la source | Insère une ligne courante |
| `WHEN NOT MATCHED BY SOURCE` | Clé disparue de la source | Ferme la ligne (**suppression logique**, rien n'est effacé) |

> 💡 Un `MERGE` ne fait qu'**une action par ligne**. Pour une modification, il faut fermer l'ancienne version **et** créer la nouvelle : les clés fermées sont donc notées dans une variable table via `OUTPUT`, puis un `INSERT` final crée la nouvelle version. Voir [`sql/02_merge_branch.sql`](sql/02_merge_branch.sql).

**Exemple réel** : l'historique de Paris après deux changements à la source.

| BRANCH_CODE | CITY | IsCurrent | DateDebutValidite | DateFinValidite |
|---|---|---|---|---|
| 6 | Paris | 0 | 2026-11-03 12:59:03 | 2026-11-21 13:27:17 |
| 6 | Paris-TEST | 0 | 2026-11-21 13:27:17 | 2026-11-21 13:56:34 |
| 6 | Paris | **1** | 2026-11-21 13:56:34 | NULL |

---

## ⭐ Le Data Mart en étoile

```mermaid
erDiagram
    FaitVentes }o--|| DimProduit : PRODUCT_KEY
    FaitVentes }o--|| DimBranch  : BRANCH_KEY
    FaitVentes }o--|| DimClient  : CLIENT_KEY
    FaitVentes }o--|| DimDate    : "ORDER / SHIP / CLOSE_DATE_KEY"
    FaitVentes {
        int ORDER_DETAIL_CODE
        int QUANTITY
        decimal MONTANT_VENTE
        decimal COUT_TOTAL
        decimal MARGE
    }
```

- **Table de faits** `FaitVentes` : une ligne par ligne de commande.
- **Mesures calculées** : `MONTANT_VENTE = QUANTITY × UNIT_SALE_PRICE` · `COUT_TOTAL = QUANTITY × UNIT_COST` · `MARGE = MONTANT_VENTE − COUT_TOTAL`.
- **`DimDate`** générée par une **CTE récursive** : un jour par ligne, de la date la plus ancienne à la plus récente (clé au format `aaaammjj`).
- **Clé `-1`** : une vente dont la dimension est inconnue (par exemple un produit absent de `DimProduit`) est **conservée** et rattachée à « inconnu », au lieu d'être rejetée (`LEFT JOIN` + `ISNULL`).
- **Chargement incrémental** : `NOT EXISTS` évite les doublons, relancer la procédure sans changement n'ajoute rien.
- **Journal `etl_log`** : une ligne par étape et par exécution, avec le nombre de lignes ajoutées.

Code complet : [`sql/01_usp_Load_DM.sql`](sql/01_usp_Load_DM.sql). Exemple d'analyse : [`sql/05_exemple_analyse_ventes.sql`](sql/05_exemple_analyse_ventes.sql).

### Résultat du premier chargement

| Table | Lignes |
|---|---|
| `FaitVentes` | **446 024** |
| `DimDate` | 5 097 |
| `DimClient` | 848 |
| `DimProduit` | 275 |
| `DimBranch` | 30 |
| `etl_log` | 10 |

---

## 🚀 Déploiement et exécution

Le projet est généré dans Visual Studio puis déployé dans le catalogue **SSISDB** (`/SSISDB/GoVentes/GoVentes_Staging_ETL`).

![Déploiement réussi](docs/images/05-deploiement-reussi.png)

Exécution depuis SSMS : statut **Succeeded**, toutes les tâches en succès.

![Rapport d'exécution](docs/images/07-rapport-execution-succeeded.png)

![Tâches en succès](docs/images/08-taches-en-succes.png)

### 🐞 Incident rencontré : erreur 6522, LCID 14348

Le premier déploiement a échoué : *« L'identificateur de paramètres régionaux (LCID) 14348 n'est pas pris en charge par SQL Server »*.

![Erreur de déploiement](docs/images/03-erreur-deploiement-lcid-14348.png)

**Démarche de diagnostic :**
1. Langue d'affichage et format régional de Windows : `Français (France)`, corrects.
2. Langue des programmes non Unicode : correcte.
3. Registre `HKEY_USERS\.DEFAULT\Control Panel\International` : `fr-FR` / `0000040C`, correct.

![Registre](docs/images/04-registre-locale-fr-FR.png)

4. Conclusion : le problème venait du **compte qui exécute le service SQL Server (MSSQLSERVER)**, qui avait gardé l'ancien paramètre régional.
5. **Solution** : service reconfiguré avec le compte « Système local » (`services.msc`) puis redémarré. `SERVERPROPERTY('LCID')` renvoie alors **1036**, et le déploiement réussit.

![LCID 1036 et exécution](docs/images/06-lcid-1036-ssisdb-execution.png)

---

## 🧪 Tests : prouver que le `MERGE` fonctionne

Méthode : **modifier la source, relancer le package, vérifier le DWH et le Data Mart**. Les tests portent sur la table `branch` (29 succursales courantes au départ), avec sauvegarde préalable des lignes touchées.

![État initial](docs/images/09-etat-initial-dwh-branch.png)

| Scénario | Action à la source | Clause testée | Résultat dans le DWH |
|---|---|---|---|
| **A. Modification** | Paris devient Paris-TEST | `WHEN MATCHED` | Ancienne version fermée, nouvelle version courante |
| **B. Suppression** | Lyon supprimée | `NOT MATCHED BY SOURCE` | Ligne fermée, non effacée |
| **C. Ajout** | Nouvelle succursale 99 | `NOT MATCHED BY TARGET` | Nouvelle ligne courante |
| **D. Restauration** | Source remise à l'état initial | Les trois | Révèle le défaut n°2 |

### 🔧 Deux défauts détectés, puis corrigés

**Défaut n°1 : le Data Mart ne suivait pas les modifications.**
Après le passage de Paris à Paris-TEST, le DWH était correct mais `DimBranch` affichait encore Paris. La procédure n'avait qu'un `INSERT … NOT EXISTS` : un code déjà présent n'était plus examiné.
**Correction** : ajout d'un `UPDATE` de type 1 dans `usp_Load_DM`, qui compare chaque succursale à sa version courante du DWH. `EXCEPT` est utilisé car il traite deux `NULL` comme égaux. Le `BRANCH_KEY` ne change pas, donc `FaitVentes` reste valide. Une ligne `DimBranch_maj` est ajoutée au journal.

**Défaut n°2 : une clé supprimée puis réapparue n'était pas réactivée.**
Lyon, remise dans la source, restait fermée dans le DWH : le `MERGE` la voyait comme *matchée*, mais la clause de mise à jour exige `IsCurrent = 1`, donc aucune clause ne s'appliquait.

![Lyon restée fermée](docs/images/10-lyon-restee-fermee-avant-correction.png)

**Correction** dans la jointure du `MERGE`, puis regénération et redéploiement :

```diff
- ON (Target.BRANCH_CODE = Source.BRANCH_CODE)
+ ON (Target.BRANCH_CODE = Source.BRANCH_CODE AND Target.IsCurrent = 1)
```

**Résultat final** : Lyon a deux lignes (l'ancienne fermée, la nouvelle courante) et le DWH compte **29 versions courantes pour 29 codes**, sans doublon.

Scripts de test : [`sql/03_tests_merge_branch.sql`](sql/03_tests_merge_branch.sql) · requêtes de contrôle : [`sql/04_requetes_verification.sql`](sql/04_requetes_verification.sql).

---

## 📁 Structure du dépôt

```
GoVentes-BI-ETL/
├── README.md
├── sql/
│   ├── 01_usp_Load_DM.sql              Procédure de chargement du Data Mart
│   ├── 02_merge_branch.sql             MERGE d'historisation (SCD type 2)
│   ├── 03_tests_merge_branch.sql       Scénarios de test A, B, C, D
│   ├── 04_requetes_verification.sql    Requêtes de contrôle
│   └── 05_exemple_analyse_ventes.sql   Exemple d'analyse sur l'étoile
├── ssis/                               Projet Visual Studio (package SSIS)
└── docs/
    ├── Document_technique_GoVentes_ETL.docx
    ├── guide-interactif-test-merge.html
    └── images/                         Captures d'écran
```

---

## 🔭 Limites et pistes d'amélioration

- [ ] Appliquer la correction du `MERGE` (`IsCurrent = 1` dans le `ON`) aux 4 autres tables : le défaut y est identique.
- [ ] Mettre à jour `DimProduit` et `DimClient` comme `DimBranch`, et répercuter les modifications de lignes de commande dans `FaitVentes`.
- [ ] Passer le Data Mart en **SCD type 2** pour conserver l'historique aussi côté analyse (actuellement type 1 : il écrase).
- [ ] Ajouter une **table de rejets** pour les lignes orphelines (aujourd'hui rattachées à la clé `-1`).
- [ ] **Planifier** l'exécution avec SQL Server Agent.
- [ ] Brancher un outil de visualisation (Power BI, SSRS) ou un cube SSAS sur le Data Mart.

---

## 🛠️ Compétences mises en œuvre

`SQL Server` · `T-SQL` · `SSIS` · `Data Warehousing` · `Modélisation dimensionnelle (étoile)` · `SCD type 2` · `MERGE` · `CTE récursive` · `ETL incrémental` · `Déploiement SSISDB` · `Diagnostic d'incident` · `Tests et validation`

---

<details>
<summary>🇬🇧 English summary</summary>

End-to-end **ETL / data warehouse project** on SQL Server and SSIS. An SSIS package truncates and reloads a **staging** area from an operational orders database, historizes the data into a **data warehouse** with `MERGE` statements (SCD type 2, `RowHash` change detection, `IsCurrent` flag), then loads a **star-schema data mart** through a T-SQL stored procedure (recursive-CTE date dimension, surrogate keys, `-1` unknown member, incremental load, ETL log). The project is deployed to the **SSISDB catalog**. The three `MERGE` clauses were tested by modifying the source; two defects were found and fixed (data mart not following updates, and a deleted-then-reappearing key not being reactivated). A deployment error (LCID 14348) was diagnosed and resolved. **446,024 fact rows** are loaded end to end without loss in about 27 seconds.

</details>

<div align="center">

**Réalisé par Fouad EL OUAFY** · Big Data et Systèmes Intelligents

</div>
