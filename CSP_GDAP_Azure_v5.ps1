<#
Date        : 19/12/2024
Last Update : 22/06/2026
By          : Aurélien OLIVIER - SCC FRANCE
Version     : 5

.SYNOPSIS
    Gestion des rôles Azure pour un groupe Foreign Principal (CSP / GDAP)

.DESCRIPTION
    - Applique des rôles de moindre privilège
    - Supprime le rôle Owner
    - Génère logs et rapport CSV

.PREREQUIS
    - Le script doit être exécuté avec un compte disposant des droits :
        * Global Administrator OU
        * User Access Administrator / Owner sur les subscriptions
    - Relation GDAP active
    - Modules PowerShell Az installés
    - Connexion Internet requise

.NOTES
    - L'ObjectId peut provenir d’un tenant externe (CSP partner).
      => Aucune validation GUID stricte n’est effectuée volontairement.
    - Compatible PowerShell 7+

.PARAMETER DryRun
    Exécution en mode simulation (aucune modification appliquée)

.RISKS
    - Suppression du rôle Owner = impact potentiel sur certains services

.OUTPUTS
    - Fichier log
    - Fichier CSV
#>

# ==============================
# CONFIGURATION
# ==============================

$ErrorActionPreference = "Stop"

# Définition du chemin du répertoire cible pour le script et les logs
$PathFile = "C:\AzureGDAPLogs\"

if (-not (Test-Path $PathFile)) {
    New-Item -Path $PathFile -ItemType Directory | Out-Null
}

$LogFile = Join-Path $PathFile "GDAP_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$CsvFile = Join-Path $PathFile "GDAP_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
$CsvBilling = Join-Path $PathFile "GDAP_Billing_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

# Foreign Principal (proveint d'un tenant externe CSP)
$ForeignPrincipalObjectId = "84df79be-5eb5-4a05-b9d4-72951df23ee2"

# Rôles
$Roles = @(
    "Reader",
    "Billing Reader",
    "Monitoring Reader",
    "Quota Request Operator",
    "Support Request Contributor",
    "Reservation Purchaser",
    "Cost Management Contributor"
)

# Mode simulation (true = aucun changement)
$DryRun = $false

# ==============================
# VERIFICATION MODULES
# ==============================

$RequiredModules = @("Az.Accounts", "Az.Resources")

foreach ($module in $RequiredModules) {

    if (-not (Get-Module -ListAvailable -Name $module)) {

        Write-Host "Module $module manquant" -ForegroundColor Red
        Write-Host "Installation recommandée : Install-Module $module" -ForegroundColor Yellow
        exit
    }
}

# Import modules
Import-Module Az.Accounts
Import-Module Az.Resources

# ==============================
# LOGGING
# ==============================

function Write-Log {
    param(
        [string]$Message,
        [ConsoleColor]$ForegroundColor = "White",
        [string]$Level = "INFO"
    )

    $entry = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    $entry | Out-File -FilePath $LogFile -Append
    Write-Host $entry -ForegroundColor $ForegroundColor
}

if ($DryRun) {
    Write-Log "MODE DRYRUN ACTIF - AUCUNE MODIFICATION" -Level "WARNING" -ForegroundColor Yellow
}

# ==============================
# FONCTION INVENTAIRE SUBSCRIPTIONS
# ==============================

function Get-AzureSubscriptionsBillingInfo {

    Write-Log "Démarrage inventaire des abonnements Azure..." "INFO" "Cyan"

    $result = @()

    # Mapping Offer → Nom commercial
    $OfferMap = @{
        'MS-AZR-0003P' = 'Pay-As-You-Go'
        'MS-AZR-0025P' = 'Partner / Action Pack'
        'MS-AZR-0023P' = 'Pay-As-You-Go Dev/Test'
        'MS-AZR-0044P' = 'Free Trial'
        'MS-AZR-0017G' = 'Azure Plan (CSP)'
        'MS-AZR-0022P' = 'Enterprise Agreement'
        'MS-AZR-0029P' = 'Enterprise Dev/Test'
        'MS-AZR-0030P' = 'Enterprise Dev/Test'
        'MS-AZR-0145P' = 'Azure for Students'
    }

    $subscriptions = Get-AzSubscription

    foreach ($sub in $subscriptions) {

        $offer = $sub.OfferType

        # Traduction nom commercial
        $offerName = $OfferMap[$offer]

        if (-not $offerName) {
            $offerName = "Unknown"
        }

        # Détermination type simplifié (CSP / EA / PAYG)
        $billingType = switch -Wildcard ($offer) {
            "MS-AZR-0025P" { "CSP" }
            "MS-AZR-0017G" { "CSP" }
            "MS-AZR-00*P"  { "PAYG / DevTest" }
            "MS-AZR-00*G"  { "Azure Plan / EA" }
            default        { "Autre" }
        }

        $obj = [PSCustomObject]@{
            SubscriptionName = $sub.Name
            SubscriptionId   = $sub.Id
            TenantId         = $sub.TenantId
            OfferType        = $offer
            OfferName        = $offerName
            BillingCategory  = $billingType
            State            = $sub.State
        }

        $result += $obj

        Write-Log "Sub: $($sub.Name) | Offer: $offerName | Type: $billingType" "INFO"
    }

    Write-Log "Inventaire terminé - $($result.Count) abonnements traités" "INFO" "Green"

    return $result
}

# ==============================
# CONNEXION AZURE
# ==============================

try {
    Write-Log "Connexion à Azure..."
    Connect-AzAccount -UseDeviceAuthentication
}
catch {
    Write-Log "Erreur connexion Azure : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
    exit
}

# ==============================
# SUBSCRIPTIONS
# ==============================

$Subscriptions = Get-AzSubscription

if (-not $Subscriptions) {
    Write-Log "Aucune subscription trouvée" -Level "ERROR" -ForegroundColor Red
    exit
}

Write-Log "Nombre de subscriptions : $($Subscriptions.Count)"

# ==============================
# VARIABLES
# ==============================

$Export = @()

# ==============================
# TRAITEMENT
# ==============================

foreach ($sub in $Subscriptions) {

    Write-Log "===== $($sub.Name) =====" -ForegroundColor Green

    try {
        Set-AzContext -SubscriptionId $sub.Id
    }
    catch {
        Write-Log "Erreur Set-AzContext : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
        continue
    }

    # -------- AJOUT ROLES --------
    foreach ($role in $Roles) {

        try {
            $exists = Get-AzRoleAssignment `
                -ObjectId $ForeignPrincipalObjectId `
                -RoleDefinitionName $role `
                -Scope "/subscriptions/$($sub.Id)" `
                -ErrorAction SilentlyContinue

            if (-not $exists) {

                Write-Log "Ajout rôle $role" -ForegroundColor Blue

                if (-not $DryRun) {
                    New-AzRoleAssignment `
                        -ObjectId $ForeignPrincipalObjectId `
                        -RoleDefinitionName $role `
                        -Scope "/subscriptions/$($sub.Id)"
                }

                $Export += [PSCustomObject]@{
                    SubscriptionName = $sub.Name
                    SubscriptionId   = $sub.Id
                    Role             = $role
                    Action           = "Added"
                    Timestamp        = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
                }
            }
            else {
                Write-Log "Rôle $role déjà présent" -ForegroundColor DarkYellow
            }
        }
        catch {
            Write-Log "Erreur rôle $role : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
        }
    }

    # -------- SUPPRESSION OWNER --------
    try {
        $owners = Get-AzRoleAssignment `
            -ObjectId $ForeignPrincipalObjectId `
            -RoleDefinitionName "Owner" `
            -Scope "/subscriptions/$($sub.Id)" `
            -ErrorAction SilentlyContinue

        if ($owners) {

            Write-Log "Owner détecté -> suppression" -Level "WARNING" -ForegroundColor Yellow

            foreach ($assignment in $owners) {

                if (-not $DryRun) {
                    Remove-AzRoleAssignment -RoleAssignmentId $assignment.RoleAssignmentId
                }

                $Export += [PSCustomObject]@{
                    SubscriptionName = $sub.Name
                    SubscriptionId   = $sub.Id
                    Role             = "Owner"
                    Action           = "Removed"
                    Timestamp        = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
                }
            }
        }
    }
    catch {
        Write-Log "Erreur suppression Owner : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
    }
}

# ==============================
# EXPORT CSV
# ==============================

try {
    $Export | Export-Csv -Path $CsvFile -NoTypeInformation -Encoding UTF8
    Write-Log "Export CSV réussi : $CsvFile" -ForegroundColor Green
    
    $Billing = Get-AzureSubscriptionsBillingInfo
    $Billing | Export-Csv $CsvBilling -NoTypeInformation

}
catch {
    Write-Log "Erreur export CSV : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
}

# ==============================
# FIN
# ==============================

Write-Log "Script terminé" -ForegroundColor Green

try {
    Disconnect-AzAccount
}
catch {
    Write-Log "Erreur déconnexion Azure" -Level "WARNING"
}