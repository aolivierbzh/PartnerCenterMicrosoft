#Requires -Version 7.0
#Requires -Modules Az.Accounts, Az.Resources
<#
.SYNOPSIS
    Gestion des rôles Azure pour le groupe Foreign Principal (CSP / GDAP).

.DESCRIPTION
    - Applique des rôles de moindre privilège sur chaque abonnement actif
    - Supprime le rôle Owner du Foreign Principal, uniquement si tous les rôles cibles sont en place
    - Génère un log, un rapport CSV des actions et un inventaire des abonnements

    Prérequis :
    - Compte Global Administrator, ou User Access Administrator / Owner sur les abonnements
    - Relation GDAP active
    - Modules Az.Accounts et Az.Resources

    Risque : la suppression du rôle Owner peut impacter certains services.
    Lancer d'abord avec -DryRun.

.PARAMETER TenantId
    Tenant du client final. Évite de traiter les abonnements d'autres tenants visibles par le compte.

.PARAMETER ForeignPrincipalObjectId
    ObjectId du Foreign Principal (groupe du tenant partenaire CSP).

.PARAMETER DryRun
    Simulation : aucune modification n'est appliquée, les actions prévues sont journalisées.

.PARAMETER OutputPath
    Répertoire des logs et rapports.

.EXAMPLE
    .\CSP_GDAP_Azure_v6.ps1 -TenantId 00000000-0000-0000-0000-000000000000 -DryRun

.NOTES
    Date        : 19/12/2024
    Last Update : 30/11/2026
    By          : Aurélien OLIVIER - SCC FRANCE
    Version     : 6
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$TenantId,

    [string]$ForeignPrincipalObjectId = "84df79be-5eb5-4a05-b9d4-72951df23ee2",

    [switch]$DryRun,

    [string]$OutputPath = $(if ($IsWindows) { "C:\AzureGDAPLogs" } else { Join-Path $HOME "AzureGDAPLogs" })
)

$ErrorActionPreference = "Stop"

# ==============================
# CONFIGURATION
# ==============================

$Roles = @(
    "Reader",
    "Billing Reader",
    "Monitoring Reader",
    "Quota Request Operator",
    "Support Request Contributor",
    "Reservation Purchaser",
    "Cost Management Contributor"
)

New-Item -Path $OutputPath -ItemType Directory -Force | Out-Null

$Stamp      = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile    = Join-Path $OutputPath "GDAP_$Stamp.log"
$CsvFile    = Join-Path $OutputPath "GDAP_Report_$Stamp.csv"
$CsvBilling = Join-Path $OutputPath "GDAP_Billing_$Stamp.csv"

# Paramètres CSV lisibles directement dans Excel FR
$CsvParams = @{ NoTypeInformation = $true; Delimiter = ";"; Encoding = "utf8BOM" }

# ==============================
# LOGGING
# ==============================

function Write-Log {
    param(
        [Parameter(Mandatory, Position = 0)][string]$Message,
        [Parameter(Position = 1)][ValidateSet("INFO", "SUCCESS", "WARNING", "ERROR", "DRYRUN")][string]$Level = "INFO",
        [ConsoleColor]$ForegroundColor
    )
    if (-not $PSBoundParameters.ContainsKey("ForegroundColor")) {
        $ForegroundColor = switch ($Level) {
            "SUCCESS" { "Green" }
            "WARNING" { "Yellow" }
            "ERROR"   { "Red" }
            "DRYRUN"  { "Magenta" }
            default   { "White" }
        }
    }
    $entry = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Add-Content -Path $LogFile -Value $entry -Encoding utf8
    Write-Host $entry -ForegroundColor $ForegroundColor
}

$Export = [System.Collections.Generic.List[object]]::new()

function Add-ReportLine {
    param($Sub, [string]$Role, [string]$Action, [string]$Detail = "")
    $Export.Add([PSCustomObject]@{
        SubscriptionName = $Sub.Name
        SubscriptionId   = $Sub.Id
        Role             = $Role
        Action           = $Action
        DryRun           = [bool]$DryRun
        Detail           = $Detail
        Timestamp        = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    })
}

# ==============================
# INVENTAIRE ABONNEMENTS
# ==============================

function Get-AzureSubscriptionsBillingInfo {
    param([Parameter(Mandatory)]$Subscriptions)

    Write-Log "Démarrage inventaire des abonnements Azure..."

    # Get-AzSubscription ne renvoie pas l'OfferId (MS-AZR-xxxxP).
    # Le QuotaId (SubscriptionPolicies) est le meilleur indicateur disponible côté ARM.
    $result = foreach ($sub in $Subscriptions) {
        $quotaId = $sub.SubscriptionPolicies.QuotaId

        $category = switch -Wildcard ($quotaId) {
            "CSP_*"                 { "CSP"; break }
            "EnterpriseAgreement_*" { "EA"; break }
            "PayAsYouGo_*"          { "PAYG / Azure Plan (MCA)"; break }
            "MSDN_*"                { "Visual Studio / Dev-Test"; break }
            "MPN_*"                 { "Partner (MPN / Action Pack)"; break }
            "FreeTrial_*"           { "Free Trial"; break }
            "AzureForStudents*"     { "Students"; break }
            "Sponsored_*"           { "Sponsorship"; break }
            default                 { "Autre / à vérifier" }
        }

        Write-Log "Sub: $($sub.Name) | QuotaId: $quotaId | Type: $category"

        [PSCustomObject]@{
            SubscriptionName = $sub.Name
            SubscriptionId   = $sub.Id
            TenantId         = $sub.TenantId
            QuotaId          = $quotaId
            BillingCategory  = $category
            SpendingLimit    = $sub.SubscriptionPolicies.SpendingLimit
            State            = $sub.State
        }
    }

    Write-Log "Inventaire terminé - $(@($result).Count) abonnements traités" -Level SUCCESS
    return $result
}

# ==============================
# CONNEXION AZURE
# ==============================

if ($DryRun) { Write-Log "MODE DRYRUN ACTIF - AUCUNE MODIFICATION" -Level WARNING }

try {
    Write-Log "Connexion à Azure (tenant $TenantId)..."
    Connect-AzAccount -TenantId $TenantId -UseDeviceAuthentication | Out-Null
}
catch {
    Write-Log "Erreur connexion Azure : $($_.Exception.Message)" -Level ERROR
    exit 1
}

try {
    $Subscriptions = @(Get-AzSubscription -TenantId $TenantId)
    if ($Subscriptions.Count -eq 0) {
        Write-Log "Aucune subscription trouvée" -Level ERROR
        exit 1
    }

    $Active = @($Subscriptions | Where-Object State -eq "Enabled")
    Write-Log "Subscriptions : $($Subscriptions.Count) dont $($Active.Count) actives"
    $Subscriptions | Where-Object State -ne "Enabled" | ForEach-Object {
        Write-Log "Ignorée (état $($_.State)) : $($_.Name)" -Level WARNING
    }

    # ==============================
    # TRAITEMENT
    # ==============================

    foreach ($sub in $Active) {

        Write-Log "===== $($sub.Name) =====" -Level SUCCESS
        $scope = "/subscriptions/$($sub.Id)"

        try {
            Set-AzContext -SubscriptionId $sub.Id -TenantId $TenantId | Out-Null

            # Un seul appel par abonnement, filtré sur les affectations DIRECTES à ce scope
            # (on exclut l'héritage des management groups pour ne jamais toucher un scope parent)
            $assignments = @(Get-AzRoleAssignment -Scope $scope |
                Where-Object { $_.ObjectId -eq $ForeignPrincipalObjectId -and $_.Scope -eq $scope })
        }
        catch {
            Write-Log "Lecture impossible sur $($sub.Name) : $($_.Exception.Message)" -Level ERROR
            Add-ReportLine $sub "-" "Error" $_.Exception.Message
            continue
        }

        $present = @($assignments.RoleDefinitionName)
        $missingAfterRun = @()

        # -------- AJOUT ROLES --------
        foreach ($role in $Roles) {
            if ($present -contains $role) {
                Write-Log "Rôle $role déjà présent" -ForegroundColor DarkYellow
                continue
            }
            if ($DryRun) {
                Write-Log "[DryRun] Ajout rôle $role" -Level DRYRUN
                Add-ReportLine $sub $role "WouldAdd"
                continue
            }
            try {
                # -ObjectType ForeignGroup : évite la résolution Graph du principal,
                # qui échoue pour un groupe d'un tenant externe
                New-AzRoleAssignment -ObjectId $ForeignPrincipalObjectId `
                    -ObjectType "ForeignGroup" `
                    -RoleDefinitionName $role `
                    -Scope $scope | Out-Null
                Write-Log "Rôle $role ajouté" -Level SUCCESS
                Add-ReportLine $sub $role "Added"
            }
            catch {
                Write-Log "Erreur rôle $role : $($_.Exception.Message)" -Level ERROR
                Add-ReportLine $sub $role "Error" $_.Exception.Message
                $missingAfterRun += $role
            }
        }

        # -------- SUPPRESSION OWNER --------
        if ($present -notcontains "Owner") { continue }

        if ($missingAfterRun.Count -gt 0) {
            Write-Log "Owner CONSERVÉ : rôles manquants ($($missingAfterRun -join ', '))" -Level WARNING
            Add-ReportLine $sub "Owner" "Kept" "Rôles manquants : $($missingAfterRun -join ', ')"
            continue
        }

        if ($DryRun) {
            Write-Log "[DryRun] Suppression Owner" -Level DRYRUN
            Add-ReportLine $sub "Owner" "WouldRemove"
            continue
        }

        try {
            Remove-AzRoleAssignment -ObjectId $ForeignPrincipalObjectId `
                -RoleDefinitionName "Owner" `
                -Scope $scope | Out-Null
            Write-Log "Owner supprimé" -Level WARNING
            Add-ReportLine $sub "Owner" "Removed"
        }
        catch {
            Write-Log "Erreur suppression Owner : $($_.Exception.Message)" -Level ERROR
            Add-ReportLine $sub "Owner" "Error" $_.Exception.Message
        }
    }

    # ==============================
    # EXPORTS (séparés : un échec n'empêche pas l'autre)
    # ==============================

    try {
        $Export | Export-Csv -Path $CsvFile @CsvParams
        Write-Log "Rapport actions : $CsvFile" -Level SUCCESS
    }
    catch { Write-Log "Erreur export rapport : $($_.Exception.Message)" -Level ERROR }

    try {
        Get-AzureSubscriptionsBillingInfo -Subscriptions $Subscriptions |
            Export-Csv -Path $CsvBilling @CsvParams
        Write-Log "Inventaire abonnements : $CsvBilling" -Level SUCCESS
    }
    catch { Write-Log "Erreur export inventaire : $($_.Exception.Message)" -Level ERROR }

    $errors = @($Export | Where-Object Action -eq "Error").Count
    Write-Log ("Bilan : {0} ajout(s), {1} Owner supprimé(s), {2} erreur(s)" -f `
        @($Export | Where-Object Action -in "Added", "WouldAdd").Count,
        @($Export | Where-Object Action -in "Removed", "WouldRemove").Count,
        $errors) -Level $(if ($errors) { "WARNING" } else { "SUCCESS" })
}
finally {
    Disconnect-AzAccount -ErrorAction SilentlyContinue | Out-Null
    Write-Log "Script terminé"
}
