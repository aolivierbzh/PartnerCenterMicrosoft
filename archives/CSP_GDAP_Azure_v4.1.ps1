<#
    Date		: 25/07/2025
    By			: Aurélien OLIVIER - SCC FRANCE
    Version		: 4.1
    Nom ps1     : CSP_GDAP_Azure_v4.1.ps1

.SYNOPSIS
    Ce script PowerShell applique des rôles Azure spécifiques au groupe de sécurité "Foreign Principal"
    pour l'ensemble des abonnements Azure présents dans un Azure plan.
    Le rôle "Cost Management Contributor" est appliqué spécifiquement à chaque abonnement.
    Le script vérifie également si le groupe "Foreign Principal" dispose du rôle "Owner"
    sur l'ensemble des abonnements et enregistre toutes les actions dans un fichier de log.

.DESCRIPTION
    Ce script effectue les actions suivantes :
    1. Configure le chemin du fichier de log et du fichier csv de controle.
    2. Vérification des droits administrateur et relance
    3. Détection de la version de PowerShell 7+ + MAJ si nécessaire
    4. Vérifie et définit la politique d'exécution PowerShell.
    5. Installe et importe le module Az si nécessaire.
    6. Demande une connexion à Azure via l'authentification de l'appareil.
    7. Récupère tous les abonnements Azure associés au compte connecté.
    8. Définit l'ID de l'objet du groupe de sécurité "Foreign Principal".
    9. Applique les rôles spécifiés (Reader, Billing Reader, Monitoring Reader, Quota Request Operator,
       Support Request Contributor, Reservation Purchaser) au niveau du groupe de management racine.
    10. Applique le rôle "Cost Management Contributor" spécifiquement à chaque abonnement.
    11. Vérifie si le groupe "Foreign Principal" a le rôle "Owner" sur chaque abonnement.
    12. Déconnecte le compte Azure.

.NOTES
    Prérequis :
    - Le script doit être exécuté par un utilisateur disposant des droits suffisants (ex: Global Admin ou User Access Administrator)
      pour attribuer des rôles au niveau du groupe de management racine et des abonnements.
    - La relation d'administration entre le fournisseur CSP et le client final doit être active.
    - L'ID de l'objet du groupe de sécurité "Foreign Principal" doit être défini dans la variable `$ForeignPrincipalObjectId`.
    - Nécessite la connectivité Internet.
    - winget doit être installé.
    - L'UAC peut demander une confirmation.
#>


# --- Configuration des fonctions ---

# Fonction pour écrire dans le log et la console
function Write-Log {
    param(
        [string]$Message,
        [ConsoleColor]$ForegroundColor = "white",
        [string]$LogLevel = "INFO" # INFO, WARNING, ERROR
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$LogLevel] $Message"
    Add-Content -Path $LogFile -Value $logEntry
    Write-Host $logEntry -ForegroundColor $ForegroundColor
}

# --- Configuration du Log ---
Clear-Host
Remove-Variable * -ErrorAction SilentlyContinue

# Définition du chemin du fichier de log
$logFileDirectory = "C:\AzureGDAPLogs\"
# Crée le répertoire de log si il n'existe pas
If (-not (Test-Path $logFileDirectory)) {
    New-Item -Path $logFileDirectory -ItemType Directory | Out-Null
}
# Définition du chemin du fichier de log
$NameLogFile = "CSP_GDAP_Azure_v4.1_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$LogFile = $logFileDirectory + $NameLogFile

# Définition du chemin du fichier CSV pour les résultats de vérification Owner
$csvFilePath = Join-Path -Path $logFileDirectory -ChildPath "OwnerRoleVerification_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"

# Définition de l'emplacement d'exécution du script 
Set-Location -Path $logFileDirectory

Write-Log -Message "Le répertoire de travail actuel est : $(Get-Location)" -LogLevel "INFO"
Write-Log -Message "Début du script d'attribution et de vérification des rôles Azure Foreign Principal (Version 4)." -LogLevel "INFO"
Write-Log -Message "Fichier de log : $LogFile" -LogLevel "INFO"
Write-Log -Message "Les résultats de la vérification 'Owner' seront exportés vers : $csvFilePath" -LogLevel "INFO"

# Vérification des droits administrateur et relance 
if (-not ([System.Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Log -Message "Le script n'est pas exécuté en tant qu'administrateur. Tentative de relancement avec des privilèges élevés..." -ForegroundColor Yellow -LogLevel "WARNING"
    Start-Process PowerShell -Verb RunAs -ArgumentList "-File `"$($MyInvocation.MyCommand.Path)`""
    Exit # Quitte l'instance actuelle, le script redémarrera avec des privilèges élevés
}

Write-Log -Message "Vérification de la version de PowerShell (pwsh.exe)..." -LogLevel "INFO"

# Détection de la version de PowerShell 7+ 
$pwshPath = (Get-Command pwsh.exe -ErrorAction SilentlyContinue).Source
$currentPwshVersion = if ($pwshPath) { (Get-Item $pwshPath).VersionInfo.Major } else { 0 } # Définit 0 si pwsh.exe n'est pas trouvé

# Logique de mise à jour/installation 
if ($currentPwshVersion -ge 7) {
    Write-Log -Message "PowerShell (pwsh.exe) version $currentPwshVersion est déjà 7.0 ou plus. Aucune mise à jour nécessaire." -ForegroundColor Green -LogLevel "INFO"
} else {
    Write-Log -Message  "PowerShell (pwsh.exe) version $currentPwshVersion est inférieure à 7.0 ou non trouvée." -ForegroundColor Yellow -LogLevel "WARNING"
    Write-Log -Message  "Tentative de mise à jour ou d'installation de PowerShell 7 en utilisant winget..." -LogLevel "INFO"

    # Vérification de winget
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
        Write-Log -Message "winget est détecté. Lancement de l'installation/mise à jour..." -LogLevel "INFO"
        try {
            winget install --id Microsoft.PowerShell --source winget --accept-package-agreements
            if ($LASTEXITCODE -eq 0) {
                Write-Log -Message  "Installation/Mise à jour de PowerShell 7 terminée avec succès via winget." -ForegroundColor Green -LogLevel "INFO"
                Write-Log -Message  "Ouvrez une nouvelle console ou un nouveau terminal pour utiliser la nouvelle version (tapez 'pwsh')." -LogLevel "INFO"
            } else {
                Write-Log -Message  "La commande winget s'est terminée avec un code de sortie $LASTEXITCODE. L'opération a pu échouer." -ForegroundColor Yellow -LogLevel "WARNING"
                Write-Log -Message  "Vérifiez les logs de winget ou exécutez 'winget install --id Microsoft.PowerShell' manuellement." -ForegroundColor Red -LogLevel "ERROR"
            }
        } catch {
            Write-Log -Message "Une erreur est survenue lors de l'exécution de winget : $($_.Exception.Message)" -ForegroundColor Red -LogLevel "ERROR"
            Write-Log -Message "Essayez d'exécuter 'winget install --id Microsoft.PowerShell' manuellement." -ForegroundColor Red -LogLevel "ERROR"
        }
    } else {
        Write-Log -Message "winget n'est pas détecté sur ce système." -ForegroundColor Red -LogLevel "ERROR"
        Write-Log -Message "Veuillez installer winget depuis le Microsoft Store ou télécharger le MSI depuis : https://github.com/PowerShell/PowerShell/releases" -ForegroundColor Red -LogLevel "ERROR"
    }
}

# Vérifier la politique d'exécution
$executionPolicy = Get-ExecutionPolicy -ErrorAction SilentlyContinue
if ($executionPolicy -ne 'RemoteSigned') {
    Write-Log -Message "La politique d'exécution actuelle est '$executionPolicy'. Définition sur 'RemoteSigned'." -ForegroundColor Yellow -LogLevel "WARNING"
    try {
        Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force -ErrorAction Stop
        Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process -Force -ErrorAction Stop
        Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force -ErrorAction Stop
        #$newExecutionPolicy = Get-ExecutionPolicy -List
        Write-Log -Message "La politique d'exécution a été définie sur RemoteSigned." -ForegroundColor Green -LogLevel "INFO"
    } catch {
        Write-Log -Message "Erreur lors de la définition de la politique d'exécution : $($_.Exception.Message)" -ForegroundColor Red -LogLevel "ERROR"
        Exit 1
    }
} else {
    Write-Log -Message "La politique d'exécution est déjà définie sur 'RemoteSigned'." -ForegroundColor Green -LogLevel "INFO"
}

# Vérifier si les modules Az sont installés, sinon les installer
Write-Log -Message "Vérification et installation des modules Az..." -LogLevel "INFO"
try {
    if (-not (Get-Module -ListAvailable -Name Az)) {
        Write-Log -Message "Le module Az n'est pas trouvé. Installation en cours..." -LogLevel "INFO"
        Install-Module -Name Az -Force -Scope CurrentUser -ErrorAction Stop
    }
    else{
        Write-Log -Message "Mise à jour si nécessaire vers la dernière version du module Az PowerShell..." -LogLevel "INFO"
        Update-Module -Name Az -Force
    }
    Write-Log -Message "Modules Az chargés avec succès." -ForegroundColor Green -LogLevel "INFO"
} catch {
    Write-Log -Message "Erreur lors de l'installation ou du chargement des modules Az : $($_.Exception.Message)" -ForegroundColor Red -LogLevel "ERROR"
    Write-Log -Message "Fin du script en raison d'une erreur de module." -LogLevel "ERROR"
    exit 1
}

# Connexion à Azure avec le MFA
Write-Log -Message "Tentative de connexion à Azure avec le MFA ..." -LogLevel "INFO"
Write-Log -Message "Ouvrez un navigateur web et accédez à : https://microsoft.com/devicelogin  " -LogLevel "INFO"
Write-Log -Message "Copiez le code de session affiché ci-dessous pour vous connecter." -LogLevel "INFO"
try {
    Connect-AzAccount -UseDeviceAuthentication -ErrorAction Stop
    Write-Log -Message "Connexion à Azure réussie." -ForegroundColor Green -LogLevel "INFO"
} catch {
    Write-Log -Message "Échec de la connexion à Azure. Veuillez vous assurer que vous êtes connecté ou que vos informations d'identification sont valides. Erreur : $($_.Exception.Message)" -ForegroundColor Red -LogLevel "ERROR"
    Write-Log -Message "Fin du script en raison de l'échec de la connexion." -ForegroundColor Red -LogLevel "ERROR"
    exit 1
}

# Demander à l'utilisateur l'ID de l'objet du groupe de sécurité "Foreign Principal"
# $SCC_CSP_AdminAgents = "84df79be-5eb5-4a05-b9d4-72951df23ee2"
$ForeignPrincipalObjectId = "84df79be-5eb5-4a05-b9d4-72951df23ee2"
#$ForeignPrincipalObjectId = Read-Host "Veuillez entrer l'ID de l'objet (Object ID) du groupe de sécurité 'Foreign Principal'"
if ([string]::IsNullOrWhiteSpace($ForeignPrincipalObjectId)) {
    Write-Log -Message "L'ID de l'objet du groupe 'Foreign Principal' ne peut pas être vide. Script annulé." -ForegroundColor Red -LogLevel "ERROR"
    Exit 1
}
Write-Log -Message  "ID de l'objet du groupe 'Foreign Principal' : $ForeignPrincipalObjectId" -ForegroundColor Green -LogLevel "INFO"

# Liste des rôles à attribuer
$rolesToAssignGlobal = @(
    "Reader",
    "Billing Reader",
    "Monitoring Reader",
    "Quota Request Operator",
    "Support Request Contributor",
    "Reservation purchaser"
)
$roleToAssignPerSubscriptionOnly = "Cost Management Contributor"

# Récupérer tous les abonnements
Write-Log -Message "Récupération de tous les abonnements Azure..." -LogLevel "INFO"
$subscriptions = Get-AzSubscription -ErrorAction SilentlyContinue
if (-not $subscriptions) {
    Write-Log -Message "Aucun abonnement Azure trouvé. Veuillez vérifier votre connexion ou les permissions." -LogLevel "WARNING"
    Write-Log -Message "Fin du script." -LogLevel "INFO"
    exit 0
} else {
    Write-Log -Message "Nombre d'abonnements trouvés : $($subscriptions.Count)" -LogLevel "INFO"
}

# Tenter de récupérer le groupe de management racine
Write-Log -Message "Tentative de récupération du groupe de management racine..." -LogLevel "INFO"
$rootManagementGroup = $null
try {
    $rootManagementGroup = Get-AzManagementGroup -GroupName "root" -ErrorAction SilentlyContinue
    if ($rootManagementGroup) {
        Write-Log -Message "Groupe de management racine trouvé : $($rootManagementGroup.DisplayName) (ID: $($rootManagementGroup.Id))" -LogLevel "INFO"
    } else {
        Write-Log -Message "Le groupe de management racine n'a pas été trouvé. Les rôles globaux seront appliqués à chaque abonnement individuellement." -LogLevel "WARNING"
    }
} catch {
    Write-Log -Message "Erreur lors de la récupération du groupe de management racine : $($_.Exception.Message). Les rôles globaux seront appliqués à chaque abonnement." -LogLevel "WARNING"
}
# Rôles globaux (appliqués au Management Group ou à chaque abonnement si MG non trouvé)
if ($rootManagementGroup) {
    Write-Log -Message "Application des rôles globaux au groupe de management racine : $($rootManagementGroup.DisplayName)." -LogLevel "INFO"
    foreach ($role in $rolesToAssignGlobal) {
        Write-Log -Message "Attribution du rôle '$role' à '$foreignPrincipalGroupName' sur le groupe de management racine..." -LogLevel "INFO"
        try {
            $existingAssignment = Get-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $role -Scope $rootManagementGroup.Id -ErrorAction SilentlyContinue
            if ($existingAssignment) {
                Write-Log -Message "L'attribution du rôle '$role' existe déjà pour '$foreignPrincipalGroupName' sur le groupe de management racine. Ignoré." -LogLevel "INFO"
            } else {
                New-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $role -Scope $rootManagementGroup.Id -ErrorAction Stop
                Write-Log -Message "Rôle '$role' attribué avec succès à '$foreignPrincipalGroupName' sur le groupe de management racine." -LogLevel "INFO"
            }
        } catch {
            Write-Log -Message "Erreur lors de l'attribution du rôle '$role' sur le groupe de management racine : $($_.Exception.Message)" -LogLevel "ERROR"
        }
    }
} else {
    Write-Log -Message "Le groupe de management racine n'est pas disponible. Application des rôles globaux à chaque abonnement individuellement." -LogLevel "WARNING"
    foreach ($sub in $subscriptions) {
        Write-Log -Message "Traitement de l'abonnement : $($sub.Name) (ID: $($sub.Id)) pour les rôles globaux." -LogLevel "INFO"
        try {
            Set-AzContext -SubscriptionId $sub.Id -ErrorAction Stop
            foreach ($role in $rolesToAssignGlobal) {
                Write-Log -Message "Attribution du rôle '$role' à '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name)..." -LogLevel "INFO"
                try {
                    $existingAssignment = Get-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $role -Scope "/subscriptions/$($sub.Id)" -ErrorAction SilentlyContinue
                    if ($existingAssignment) {
                        Write-Log -Message "L'attribution du rôle '$role' existe déjà pour '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name). Ignoré." -LogLevel "INFO"
                    } else {
                        New-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $role -Scope "/subscriptions/$($sub.Id)" -ErrorAction Stop
                        Write-Log -Message "Rôle '$role' attribué avec succès à '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name)." -LogLevel "INFO"
                    }
                } catch {
                    Write-Log -Message "Erreur lors de l'attribution du rôle '$role' sur l'abonnement $($sub.Name) : $($_.Exception.Message)" -LogLevel "ERROR"
                }
            }
        } catch {
            Write-Log -Message "Erreur lors de la définition du contexte ou du traitement de l'abonnement $($sub.Name) pour les rôles globaux : $($_.Exception.Message)" -LogLevel "ERROR"
        }
    }
}

# Rôle "Cost Management Contributor" (toujours appliqué spécifiquement à chaque abonnement)
Write-Log -Message "Application du rôle '$roleToAssignPerSubscriptionOnly' à chaque abonnement." -LogLevel "INFO"
foreach ($sub in $subscriptions) {
    Write-Log -Message "Traitement de l'abonnement : $($sub.Name) (ID: $($sub.Id)) pour le rôle '$roleToAssignPerSubscriptionOnly'." -LogLevel "INFO"
    try {
        Set-AzContext -SubscriptionId $sub.Id -ErrorAction Stop
        Write-Log -Message "Attribution du rôle '$roleToAssignPerSubscriptionOnly' à '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name)..." -LogLevel "INFO"
        try {
            $existingAssignment = Get-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $roleToAssignPerSubscriptionOnly -Scope "/subscriptions/$($sub.Id)" -ErrorAction SilentlyContinue
            if ($existingAssignment) {
                Write-Log -Message "L'attribution du rôle '$roleToAssignPerSubscriptionOnly' existe déjà pour '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name). Ignoré." -LogLevel "INFO"
            } else {
                New-AzRoleAssignment -ObjectId $foreignPrincipalObjectId -RoleDefinitionName $roleToAssignPerSubscriptionOnly -Scope "/subscriptions/$($sub.Id)" -ErrorAction Stop
                Write-Log -Message "Rôle '$roleToAssignPerSubscriptionOnly' attribué avec succès à '$foreignPrincipalGroupName' sur l'abonnement $($sub.Name)." -LogLevel "INFO"
            }
        } catch {
            Write-Log -Message "Erreur lors de l'attribution du rôle '$roleToAssignPerSubscriptionOnly' sur l'abonnement $($sub.Name) : $($_.Exception.Message)" -LogLevel "ERROR"
        }
    } catch {
        Write-Log -Message "Erreur lors de la définition du contexte ou du traitement de l'abonnement $($sub.Name) pour le rôle '$roleToAssignPerSubscriptionOnly' : $($_.Exception.Message)" -LogLevel "ERROR"
    }
}
Write-Log -Message "Fin de l'attribution des rôles pour tous les abonnements." -LogLevel "INFO"

Write-Log -Message "--- Résumé de la vérification du rôle 'Owner' ---" -LogLevel "INFO"
if ($ownerSubscriptions.Count -gt 0) {
    Write-Log -Message "Le groupe 'Foreign Principal' dispose du rôle 'Owner' sur les abonnements suivants :" -LogLevel "INFO"
    $ownerSubscriptions | Format-Table -AutoSize | Out-String | ForEach-Object { Write-Log -Message $_ -LogLevel "INFO" }

    # Exportation vers CSV
    Write-Log -Message "Exportation des abonnements 'Owner' vers le fichier CSV : $csvFilePath" -LogLevel "INFO"
    try {
        $ownerSubscriptions | Export-Csv -Path $csvFilePath -NoTypeInformation -Encoding UTF8 -Force
        Write-Log -Message "Exportation CSV réussie." -LogLevel "INFO"
    } catch {
        Write-Log -Message "Erreur lors de l'exportation CSV : $($_.Exception.Message)" -LogLevel "ERROR"
    }
} else {
    Write-Log -Message "Le groupe 'Foreign Principal' NE dispose PAS du rôle 'Owner' sur aucun des abonnements vérifiés." -LogLevel "INFO"
}

Write-Log -Message "Fin du script d'attribution et de vérification des rôles Azure." -LogLevel "INFO"

# Déconnexion d'Azure
Write-Log -Message "Déconnexion d'Azure..." -LogLevel "INFO"
try {
    Disconnect-AzAccount -ErrorAction SilentlyContinue
    Write-Log -Message "Déconnexion d'Azure réussie." -LogLevel "INFO"
} catch {
    Write-Log -Message "Erreur lors de la déconnexion d'Azure : $($_.Exception.Message)" -LogLevel "ERROR"
}

Write-Log -Message "Script terminé." -LogLevel "INFO"
