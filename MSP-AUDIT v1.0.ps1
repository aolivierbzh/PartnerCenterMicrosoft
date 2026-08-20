<#
Date        : 22/06/2026
Version     : AUDIT v2.1
Auteur      : Aurélien OLIVIER (adapté MSP)

.SYNOPSIS
    Audit complet Azure (RBAC + Sécurité + Facturation)

.DESCRIPTION
    - Inventaire des abonnements
    - Analyse des rôles RBAC
    - Détection des rôles critiques
    - Détection des comptes externes (CSP / GDAP)
    - Analyse de la facturation (OfferType)
    - Scoring de risque
    - Export CSV consolidé

.NOTES
    - Aucune modification (lecture seule)
    - Compatible multi-tenant CSP / GDAP
#>

# ==============================
# CONFIGURATION
# ==============================

$ErrorActionPreference = "Stop"

$PathFile = "C:\AzureGDAPLogs\"

if (-not (Test-Path $PathFile)) {
    New-Item -Path $PathFile -ItemType Directory | Out-Null
}

$CsvAudit = Join-Path $PathFile "Azure_Audit_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

# ==============================
# LOGGING
# ==============================

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [ConsoleColor]$Color = "White"
    )

    $msg = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Host $msg -ForegroundColor $Color
}

# ==============================
# ROLES CRITIQUES
# ==============================

$CriticalRoles = @(
    "Owner",
    "Contributor",
    "User Access Administrator"
)

# ==============================
# CONNEXION AZURE
# ==============================

try {
    Write-Log "Connexion à Azure..." "INFO" "Cyan"
    Connect-AzAccount -UseDeviceAuthentication
}
catch {
    Write-Log "Erreur de connexion : $($_.Exception.Message)" "ERROR" "Red"
    exit
}

# ==============================
# RECUPERATION SUBSCRIPTIONS
# ==============================

$Subscriptions = Get-AzSubscription

if (-not $Subscriptions) {
    Write-Log "Aucune subscription trouvée" "ERROR" "Red"
    exit
}

Write-Log "$($Subscriptions.Count) subscriptions détectées" "INFO" "Green"

# ==============================
# RESULTATS
# ==============================

$Result = @()

# ==============================
# TRAITEMENT
# ==============================

foreach ($sub in $Subscriptions) {

    $scope = "/subscriptions/$($sub.Id)"

    Write-Log "Analyse abonnement : $($sub.Name)" "INFO" "Yellow"

    # ---------- BILLING ----------
    $offer = $sub.OfferType

    $billingType = switch -Wildcard ($offer) {
        "MS-AZR-0025P" { "Partner / Legacy" }
        "MS-AZR-0017G" { "Azure Plan (MCA / CSP)" }
        "MS-AZR-0017P" { "Enterprise Agreement" }
        "MS-AZR-00*P"  { "PAYG / DevTest" }
        default        { "Other" }
    }

    # ---------- RBAC ----------
    try {
        $roles = Get-AzRoleAssignment -Scope $scope -ErrorAction SilentlyContinue
    }
    catch {
        Write-Log "Erreur RBAC : $($_.Exception.Message)" "ERROR"
        continue
    }

    foreach ($r in $roles) {

        $roleName = $r.RoleDefinitionName

        # 🔴 rôle critique
        $isCritical = if ($CriticalRoles -contains $roleName) { "YES" } else { "NO" }

        # 🌍 compte externe (CSP / B2B)
        $isExternal = if ($r.DisplayName -like "*#EXT#*") { "YES" } else { "NO" }

        # ⚠ scoring de risque
        $riskScore = switch ($roleName) {
            "Owner"                     { 5 }
            "User Access Administrator" { 5 }
            "Contributor"               { 4 }
            default                     { 1 }
        }

        if ($isExternal -eq "YES") {
            $riskScore += 2
        }

        # ---------- RESULT ----------
        $Result += [PSCustomObject]@{
            SubscriptionName = $sub.Name
            SubscriptionId   = $sub.Id
            TenantId         = $sub.TenantId

            ObjectId         = $r.ObjectId
            DisplayName      = $r.DisplayName
            SignInName       = $r.SignInName
            ObjectType       = $r.ObjectType

            Role             = $roleName
            Scope            = $r.Scope

            IsCritical       = $isCritical
            IsExternal       = $isExternal
            RiskScore        = $riskScore

            OfferType        = $offer
            BillingCategory  = $billingType

            CreatedOn        = $r.CreatedOn
        }
    }
}

# ==============================
# EXPORT CSV
# ==============================

try {
    $Result | Export-Csv -Path $CsvAudit -NoTypeInformation -Encoding UTF8
    Write-Log "Export terminé : $CsvAudit" "INFO" "Green"
}
catch {
    Write-Log "Erreur export : $($_.Exception.Message)" "ERROR" "Red"
}

# ==============================
# FIN
# ==============================

Write-Log "Audit terminé (lecture seule)" "INFO" "Green"

Disconnect-AzAccount