<#
Date        : 19/12/2024
Last Update : 02/06/2026
By          : Aurélien OLIVIER - SCC FRANCE
Version     : 5 

.SYNOPSIS
    Gestion des rôles Azure pour un groupe Foreign Principal (CSP / GDAP)

.DESCRIPTION
    - Applique les rôles de moindre privilège
    - Supprime le rôle Owner
    - Génère logs + CSV

.PARAMETER DryRun
    Si activé, aucune modification n'est appliquée

.RISKS
    La suppression du rôle Owner peut impacter certains services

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

# Demander à l'utilisateur l'ID de l'objet du groupe de sécurité "Foreign Principal" 
# le GUID du "Foreign Principal" provient de l'EntraID du CSP et n'est pas visible dans l'EntraID Client
# $SCC_CSP_AdminAgents = "84df79be-5eb5-4a05-b9d4-72951df23ee2"
$ForeignPrincipalObjectId = "84df79be-5eb5-4a05-b9d4-72951df23ee2"

# Rôles
$RolesGlobal = @(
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
    Write-Log "MODE DRYRUN ACTIF - AUCUNE MODIFICATION NE SERA APPLIQUÉE" -ForegroundColor Yellow -Level "WARNING"
}

# ==============================
# CONNEXION AZURE
# ==============================

try {
    Write-Log "Connexion à Azure..."
    Connect-AzAccount -UseDeviceAuthentication
}
catch {
    Write-Log -Message "Erreur connexion Azure : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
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

$RemovedOwners = @()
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
    foreach ($role in $RolesGlobal) {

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
            Write-Log -Message "Erreur rôle $role : $($_.Exception.Message)" -Level "ERROR" -ForegroundColor Red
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

                $RemovedOwners += $assignment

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