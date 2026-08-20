<#
Date        : 22/06/2026
Last Update : 
By          : Aurélien OLIVIER - SCC FRANCE
Version     : 1

.SYNOPSIS
    Audit complet Azure (RBAC + Sécurité + Facturation + CSP/GDAP)

.DESCRIPTION
    - Inventaire complet des abonnements
    - Audit RBAC (tous les rôles)
    - Détection rôles critiques
    - Détection comptes externes (CSP / GDAP)
    - Classification facturation (CSP / EA / PAYG)
    - Scoring de risque sécurité
    - Export CSV prêt analyse / Power BI

.NOTES
    - Lecture seule (aucune modification)
    - Compatible CSP / GDAP
#>

# ==============================
# CONFIGURATION
# ==============================

$ErrorActionPreference = "Stop"

$PathFile = "C:\AzureGDAPLogs\"

if (-not (Test-Path $PathFile)) {
    New-Item -Path $PathFile -ItemType Directory | Out-Null
}

$CsvAudit = Join-Path $PathFile "GDAP_Audit_ADV_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

# ==============================
# LOGGING
# ==============================

function Write-Log {
    param($Message, $Level = "INFO", $Color = "White")
    $entry = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
    Write-Host $entry -ForegroundColor $Color
}

# ==============================
# CONNEXION AZURE
# ==============================

try {
    Write-Log "Connexion Azure..." "INFO" "Cyan"
    Connect-AzAccount -UseDeviceAuthentication
}
catch {
    Write-Log "Erreur connexion : $($_.Exception.Message)" "ERROR" "Red"
    exit
}

# ==============================
# SUBSCRIPTIONS
# ==============================

$Subscriptions = Get-AzSubscription

if (-not $Subscriptions) {
    Write-Log "Aucune subscription trouvée" "ERROR" "Red"
    exit
}

Write-Log "$($Subscriptions.Count) subscriptions détectées" "INFO" "Green"

# ==============================
# VARIABLES
# ==============================

$Result = @()

# ==============================
# ROLES CRITIQUES
# ==============================

$CriticalRoles = @(
    "Owner",
    "Contributor",
    "User Access Administrator"
)

# ==============================
# TRAITEMENT PRINCIPAL
# ==============================

foreach ($sub in $Subscriptions) {

    $scope = "/subscriptions/$($sub.Id)"
    Write-Log "Analyse : $($sub.Name)" "INFO" "Yellow"

    # -------- BILLING --------
    $offer = $sub.OfferType

    $billingType = switch -Wildcard ($offer) {
        "MS-AZR-0025P" { "CSP" }
        "MS-AZR-00*P"  { "PAYG / DevTest" }
        "MS-AZR-00*G"  { "EA / Azure Plan" }
        default        { "Other" }
    }

    # -------- RBAC --------
    try {
        $roles = Get-AzRoleAssignment -Scope $scope -ErrorAction SilentlyContinue
    }
    catch {
        Write-Log "Erreur RBAC : $($_.Exception.Message)" "ERROR"
        continue
    }

    foreach ($r in $roles) {

        $roleName = $r.RoleDefinitionName

        # 🔴 Détection rôle critique
        $isCritical = if ($CriticalRoles -contains $roleName) { "YES" } else { "NO" }

        # 🌍 Détection principal externe (CSP/GDAP)
        $isExternal = if ($r.DisplayName -like "*#EXT#*") { "YES" } else { "NO" }

        # ⚠ Score de risque
        $riskScore = switch ($roleName) {
            "Owner"                     { 5 }
            "User Access Administrator" { 5 }
            "Contributor"               { 4 }
            default                     { 1 }
        }

        # Ajustement risque si externe
        if ($isExternal -eq "YES") {
            $riskScore += 2
        }

        $Result += [PSCustomObject]@{
            SubscriptionName  = $sub.Name
            SubscriptionId    = $sub.Id
            TenantId          = $sub.TenantId
            ObjectId          = $r.ObjectId
            DisplayName       = $r.DisplayName
            SignInName        = $r.SignInName

            Role              = $roleName
            Scope             = $r.Scope

            IsCriticalRole    = $isCritical
            IsExternal        = $isExternal
            RiskScore         = $riskScore

            OfferType         = $offer
            BillingCategory   = $billingType

            AssignmentType    = $r.ObjectType
            CreatedOn         = $r.CreatedOn
        }
    }
}

# ==============================
# EXPORT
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

Write-Log "Audit terminé (mode lecture seule)" "INFO" "Green"

Disconnect-AzAccount