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

---

## CSP_GDAP_Azure_v6.ps1 (EN)

Applies least-privilege Azure roles to the CSP **Foreign Principal** group on every enabled subscription of a
customer tenant, then removes its **Owner** role, only when all target roles are in place on that subscription.

```powershell
.\CSP_GDAP_Azure_v6.ps1 -TenantId <customer-tenant> -DryRun   # simulation first
.\CSP_GDAP_Azure_v6.ps1 -TenantId <customer-tenant>
```

Requirements: PowerShell 7+, `Az.Accounts` and `Az.Resources`, Global Administrator or User Access Administrator / Owner
on the subscriptions, active GDAP relationship. Inherited (management group) assignments are never modified.
Outputs: a log file, an action report CSV and a subscription inventory CSV.

Version history (v1 to v6) and known issues of older versions: see *Historique des versions* above (French). Previous versions are kept in [`archives/`](archives/), for reference only.
