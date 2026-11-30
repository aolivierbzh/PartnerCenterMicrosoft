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

### Historique
- **v6** : paramètres en ligne de commande, `-TenantId` obligatoire, Owner conservé si un rôle n'a pas pu être ajouté,
  filtrage des rôles hérités, `ForeignGroup` sur l'ajout, une lecture par abonnement, abonnements désactivés ignorés,
  inventaire corrigé (QuotaId), CSV compatibles Excel FR, bilan en fin d'exécution.
- **v5** : conservée dans le dépôt (`CSP_GDAP_Azure_v5.ps1`).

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
