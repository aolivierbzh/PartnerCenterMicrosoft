# PartnerCenterMicrosoft – CSP / GDAP Azure

## CSP_GDAP_Azure_v6.ps1 (FR)

### Objectif
Applique des rôles Azure de moindre privilège au groupe **Foreign Principal** (groupe du tenant partenaire CSP)
sur chaque abonnement actif d'un tenant client, puis supprime son rôle **Owner**.
La suppression d'Owner n'a lieu que si tous les rôles cibles sont bien en place sur l'abonnement.

Rôles appliqués : Reader, Billing Reader, Monitoring Reader, Quota Request Operator,
Support Request Contributor, Reservation Purchaser, Cost Management Contributor.

### Fonctionnement
1. Connexion à Azure (device code) sur le tenant client passé en paramètre.
2. Liste des abonnements du tenant ; les abonnements non actifs sont ignorés et journalisés.
3. Pour chaque abonnement, une seule lecture des affectations directes du Foreign Principal
   (les rôles hérités d'un management group ne sont jamais modifiés).
4. Ajout des rôles manquants (`-ObjectType ForeignGroup`).
5. Suppression d'Owner au niveau de l'abonnement, seulement si aucun ajout n'a échoué.
6. Exports : log, rapport des actions (CSV) et inventaire des abonnements (CSV, type d'offre via QuotaId).

### Paramètres
| Paramètre | Obligatoire | Description |
|---|---|---|
| `-TenantId` | Oui | Tenant du client final |
| `-ForeignPrincipalObjectId` | Non | ObjectId du Foreign Principal (valeur par défaut dans le script) |
| `-DryRun` | Non | Simulation : aucune modification, actions prévues tracées (`WouldAdd`, `WouldRemove`) |
| `-OutputPath` | Non | Dossier des logs et rapports (`C:\AzureGDAPLogs` sous Windows, `~/AzureGDAPLogs` ailleurs) |

### Exemples
```powershell
# Simulation (à faire en premier)
.\CSP_GDAP_Azure_v6.ps1 -TenantId <tenant-client> -DryRun

# Application
.\CSP_GDAP_Azure_v6.ps1 -TenantId <tenant-client>
```

### Prérequis
- PowerShell 7+
- Modules `Az.Accounts` et `Az.Resources` (`Install-Module Az.Accounts, Az.Resources`)
- Compte Global Administrator, ou User Access Administrator / Owner sur les abonnements
- Relation GDAP active entre le partenaire CSP et le client

### Fichiers produits
- `GDAP_<date>.log` : journal d'exécution
- `GDAP_Report_<date>.csv` : actions par abonnement (Added, Removed, Kept, Error, WouldAdd, WouldRemove)
- `GDAP_Billing_<date>.csv` : inventaire des abonnements (QuotaId, catégorie, état)

Les CSV utilisent le séparateur `;` et l'encodage UTF-8 avec BOM pour s'ouvrir directement dans Excel FR.

### Risque
La suppression du rôle Owner peut impacter certains services. Toujours lancer `-DryRun` et relire le rapport avant.

## Historique des versions

Le script a été créé pour remettre en place les droits de SCC (CSP Microsoft) sur les abonnements Azure d'un client
après une migration de CSP, puis a évolué vers le modèle GDAP : rôles de moindre privilège pour le groupe
AdminAgents du partenaire (Foreign Principal) et retrait du rôle Owner.

| Version | Date | Principales évolutions |
|---|---|---|
| **v1** | 13/12/2024 | Première version. Trois groupes de sécurité SCC distincts (FinOps, Support, Reader), chacun avec ses rôles, appliqués abonnement par abonnement en `ForeignGroup`. Transcription PowerShell, passage de l'ExecutionPolicy en RemoteSigned et installation du module Az. |
| **v2 / v3** | 19/12/2024 – 19/02/2025 | Passage à un seul groupe : AdminAgents du CSP (Foreign Principal). Six rôles appliqués à la racine (`/`) pour couvrir tous les abonnements du client. Prérequis ajouté : User Access Administrator (élévation d'accès du Global Admin). La v3 reprend la v2 après tests chez un client. |
| **v4.1** | 25/07/2025 | Fonction `Write-Log`, logs dans `C:\AzureGDAPLogs`. Contrôle des droits administrateur, installation de PowerShell 7 via winget, installation/mise à jour d'Az. Rôles appliqués au management group racine, ou par abonnement s'il est inaccessible. Ajout de Reservation Purchaser. Cost Management Contributor appliqué par abonnement. Premier contrôle du rôle Owner. |
| **v4.2** | 26/08/2025 | Suppression du rôle Owner (management group racine et abonnements) et rapport CSV des Owner trouvés et supprimés. Copie du script dans `C:\AzureGDAPLogs`. Blocs PowerShell 7, Az et administrateur passés en option (commentés). |
| **v4.3** | 25/09/2025 | Liste des abonnements avec leur offre commerciale (table des offres MS-AZR). |
| **v4.4** | 21/05/2026 | Retrait d'Owner limité aux abonnements (le traitement du management group racine est désactivé). Suppression par `RoleAssignmentId`, arrêt en erreur explicite. Merci David T. |
| **v4.8** | 02/06/2026 | Réécriture simplifiée : tous les rôles appliqués par abonnement (plus de management group), mode simulation `$DryRun`, rapport CSV unique des actions (Added / Removed). Plus de modification de l'ExecutionPolicy ni d'installation automatique. |
| **v5** | 22/06/2026 | Vérification des modules Az.Accounts / Az.Resources au démarrage. Inventaire des abonnements (offre, catégorie de facturation) exporté en CSV. Fichier `archives/CSP_GDAP_Azure_v5.ps1`. |
| **v6** | 30/11/2026 | Paramètres en ligne de commande, `-TenantId` obligatoire. Owner conservé si un rôle n'a pas pu être ajouté. Rôles hérités ignorés. `ForeignGroup` sur l'ajout. Une lecture des affectations par abonnement. Abonnements désactivés ignorés. Inventaire corrigé (QuotaId). CSV compatibles Excel FR, bilan en fin d'exécution. Fichier `CSP_GDAP_Azure_v6.ps1`. |

### Points connus des anciennes versions
À garder en tête si une ancienne version doit être relancée :
- **v2 / v3** : la liste de contrôle en fin de script interroge `Get-AzRoleAssignment -ObjectId` avec l'ID du management group au lieu du scope, elle ne renvoie donc rien d'utile.
- **v4.1** : la liste des abonnements avec Owner n'est jamais alimentée, le CSV Owner reste vide.
- **v4.2 à v4.4** : `Get-AzADGroup -ObjectId $ForeignPrincipalObjectId.DisplayName` ne récupère pas le nom du groupe (le groupe est dans le tenant du partenaire), les messages affichent un nom vide. `New-AzRoleAssignment` sans `-ObjectType ForeignGroup` peut échouer sur un groupe externe.
- **v4.3 / v4.4 / v5** : `Get-AzSubscription` ne renvoie pas d'`OfferType`, l'offre commerciale ressort toujours « Unknown ». Plusieurs codes de la table d'offres sont mal libellés (0145P = Azure in CSP, 0017P = Enterprise Agreement, 0022P = Azure Dev Essentials).
- **v4.8 / v5** : le rôle Owner est retiré même si l'ajout des autres rôles a échoué, et les rôles hérités d'un management group sont pris en compte.
- **v5** : les appels `Write-Log` positionnels de l'inventaire font échouer l'export `GDAP_Billing`.

Ces points sont tous corrigés dans la v6.

### Archives
Les versions précédentes sont conservées dans le dossier [`archives/`](archives/) (v1, v2, v3, v4.1 à v4.4, v4.8, v5), pour référence uniquement. Utiliser la v6 pour toute nouvelle exécution.

## Guide client : accès conditionnel (FR)

[`CSP - Configuration Customers Conditionnal Access_v2.pdf`](CSP%20-%20Configuration%20Customers%20Conditionnal%20Access_v2.pdf) explique au client
comment exclure les utilisateurs de fournisseur de services du tenant SCC (`sccfrcsp.onmicrosoft.com`)
de ses stratégies d'accès conditionnel Entra ID, pour que les techniciens SCC puissent intervenir via GDAP.
Pourquoi, ce que l'exclusion autorise ou non, procédure pas à pas avec captures, vérification et retour arrière.

La fiche d'origine (v1, captures seules) est dans [`archives/`](archives/).

---

## CSP_GDAP_Azure_v6.ps1 (EN)

### Purpose
Applies least-privilege Azure roles to the **Foreign Principal** group (group from the CSP partner tenant)
on every enabled subscription of a customer tenant, then removes its **Owner** role.
Owner is only removed when all target roles are in place on the subscription.

Roles applied: Reader, Billing Reader, Monitoring Reader, Quota Request Operator,
Support Request Contributor, Reservation Purchaser, Cost Management Contributor.

### How it works
1. Connects to Azure (device code) on the customer tenant passed as a parameter.
2. Lists the tenant's subscriptions; disabled subscriptions are skipped and logged.
3. For each subscription, reads the Foreign Principal's direct assignments once
   (roles inherited from a management group are never modified).
4. Adds the missing roles (`-ObjectType ForeignGroup`).
5. Removes Owner at subscription level, only if no role assignment failed.
6. Exports: log, action report (CSV) and subscription inventory (CSV, offer type from QuotaId).

### Parameters
| Parameter | Required | Description |
|---|---|---|
| `-TenantId` | Yes | Customer tenant |
| `-ForeignPrincipalObjectId` | No | Foreign Principal ObjectId (default value set in the script) |
| `-DryRun` | No | Simulation: no change, planned actions are logged (`WouldAdd`, `WouldRemove`) |
| `-OutputPath` | No | Logs and reports folder (`C:\AzureGDAPLogs` on Windows, `~/AzureGDAPLogs` elsewhere) |

### Examples
```powershell
# Simulation (run this first)
.\CSP_GDAP_Azure_v6.ps1 -TenantId <customer-tenant> -DryRun

# Apply
.\CSP_GDAP_Azure_v6.ps1 -TenantId <customer-tenant>
```

### Prerequisites
- PowerShell 7+
- `Az.Accounts` and `Az.Resources` modules (`Install-Module Az.Accounts, Az.Resources`)
- Global Administrator account, or User Access Administrator / Owner on the subscriptions
- Active GDAP relationship between the CSP partner and the customer

### Output files
- `GDAP_<date>.log`: execution log
- `GDAP_Report_<date>.csv`: actions per subscription (Added, Removed, Kept, Error, WouldAdd, WouldRemove)
- `GDAP_Billing_<date>.csv`: subscription inventory (QuotaId, category, state)

CSV files use the `;` delimiter and UTF-8 with BOM so they open directly in a French-locale Excel.

### Risk
Removing the Owner role may impact some services. Always run `-DryRun` and review the report first.

## Version history

The script was created to restore SCC's rights (as Microsoft CSP) on a customer's Azure subscriptions after a
CSP migration, then evolved towards the GDAP model: least-privilege roles for the partner's AdminAgents group
(Foreign Principal) and removal of the Owner role.

| Version | Date | Main changes |
|---|---|---|
| **v1** | 13/12/2024 | First version. Three separate SCC security groups (FinOps, Support, Reader), each with its own roles, applied subscription by subscription as `ForeignGroup`. PowerShell transcript, ExecutionPolicy set to RemoteSigned and Az module installation. |
| **v2 / v3** | 19/12/2024 – 19/02/2025 | Switch to a single group: the CSP AdminAgents group (Foreign Principal). Six roles applied at root (`/`) to cover all customer subscriptions. New prerequisite: User Access Administrator (Global Admin access elevation). v3 is the same as v2, after customer testing. |
| **v4.1** | 25/07/2025 | `Write-Log` function, logs in `C:\AzureGDAPLogs`. Administrator rights check, PowerShell 7 install via winget, Az install/update. Roles applied at the root management group, or per subscription if it is not reachable. Reservation Purchaser added. Cost Management Contributor applied per subscription. First Owner role check. |
| **v4.2** | 26/08/2025 | Owner role removal (root management group and subscriptions) and CSV report of Owner assignments found and removed. Script copied to `C:\AzureGDAPLogs`. PowerShell 7, Az and administrator blocks made optional (commented out). |
| **v4.3** | 25/09/2025 | Subscription list with their commercial offer (MS-AZR offer table). |
| **v4.4** | 21/05/2026 | Owner removal limited to subscriptions (root management group processing disabled). Removal by `RoleAssignmentId`, explicit error stop. Thanks to David T. |
| **v4.8** | 02/06/2026 | Simplified rewrite: all roles applied per subscription (no management group), `$DryRun` simulation mode, single CSV action report (Added / Removed). No more ExecutionPolicy change or automatic installation. |
| **v5** | 22/06/2026 | Az.Accounts / Az.Resources module check at startup. Subscription inventory (offer, billing category) exported to CSV. File `archives/CSP_GDAP_Azure_v5.ps1`. |
| **v6** | 30/11/2026 | Command-line parameters, mandatory `-TenantId`. Owner kept if a role could not be added. Inherited roles ignored. `ForeignGroup` on assignment. One assignment read per subscription. Disabled subscriptions skipped. Fixed inventory (QuotaId). French-Excel-friendly CSV, summary at the end. File `CSP_GDAP_Azure_v6.ps1`. |

### Known issues in older versions
Keep these in mind if an older version has to be run again:
- **v2 / v3**: the final check calls `Get-AzRoleAssignment -ObjectId` with the management group ID instead of the scope, so it returns nothing useful.
- **v4.1**: the list of subscriptions with Owner is never populated, so the Owner CSV stays empty.
- **v4.2 to v4.4**: `Get-AzADGroup -ObjectId $ForeignPrincipalObjectId.DisplayName` does not retrieve the group name (the group lives in the partner tenant), so messages show an empty name. `New-AzRoleAssignment` without `-ObjectType ForeignGroup` may fail on an external group.
- **v4.3 / v4.4 / v5**: `Get-AzSubscription` does not return an `OfferType`, so the commercial offer always shows "Unknown". Several codes in the offer table are mislabelled (0145P = Azure in CSP, 0017P = Enterprise Agreement, 0022P = Azure Dev Essentials).
- **v4.8 / v5**: the Owner role is removed even if adding the other roles failed, and roles inherited from a management group are taken into account.
- **v5**: positional `Write-Log` calls in the inventory make the `GDAP_Billing` export fail.

All of these are fixed in v6.

### Archives
Previous versions are kept in the [`archives/`](archives/) folder (v1, v2, v3, v4.1 to v4.4, v4.8, v5), for reference only. Use v6 for any new run.

## Customer guide: Conditional Access (EN)

[`CSP - Configuration Customers Conditionnal Access_v2.pdf`](CSP%20-%20Configuration%20Customers%20Conditionnal%20Access_v2.pdf) (in French) shows customers
how to exclude service provider users from the SCC tenant (`sccfrcsp.onmicrosoft.com`) from their Entra ID
Conditional Access policies, so SCC technicians can work through GDAP.
The original sheet (v1, screenshots only) is in [`archives/`](archives/).
