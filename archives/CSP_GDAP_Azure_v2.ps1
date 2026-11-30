<###########################################################################################
Project		: GESTION DES GPAD CSP MICROSOFT APRES MIGRATION DE CSP
############################################################################################
Date			: 13/12/2024
By			    : Aurélien OLIVIER - SCC FRANCE
Version		    : 2.0
Nom ps1         : CSP_GDAP_Azure_v3.ps1
Description 	: 
Ce script permet de mettre en place les droits de SCC en tant que CSP Microsoft, sur le ou 
les abonnement(s) d'un client finale en fonction de groupe de sécurité de l'EntraID de CSP de SCC. 
Ce script doit être exécuté après toute migration de CSP Microsoft.     
                
Prérequis       : 
1 - Ce script doit être exécuté par le client finale.
2 - La personne exécutant le script doit disposer un compte Global Admin sur son EntraID. 
3 - La personne exécutant le script doit disposer au minimum du droit User Access Administrator dans Azure.
4 - La relation d'administration entre le fournisseur CSP et le client finale doit être active. 
5 - Définir le chemin du fichier de log ou laiser la valeur par défaut en ligne 52
6 - Le CSP Microsoft doit définir ces propres groupes de sécurité et les droits dont il a besoin
    en bloc lignes 117-118

Références      : 
https://learn.microsoft.com/en-us/archive/blogs/hybridcloudbp/identity-and-rights-management-in-csp-model#managing-azure-subscriptions
https://learn.microsoft.com/en-us/answers/questions/481494/azure-csp-customer-downgrade-foreign-principal-csp
https://learn.microsoft.com/fr-fr/partner-center/customers/customers-revoke-admin-privileges#delegated-admin-privileges-in-azure-ad
https://learn.microsoft.com/en-us/partner-center/billing/partner-earned-credit-troubleshoot
https://learn.microsoft.com/en-us/partner-center/customers/reinstate-csp
https://learn.microsoft.com/en-us/partner-center/customers/customers-revoke-admin-privileges#delegated-admin-privileges-in-azure-ad 
https://learn.microsoft.com/fr-fr/azure/role-based-access-control/elevate-access-global-admin?tabs=azure-portal                

############################################################################################
Command         : .\CSP_GDAP_Azure_v1.ps1
############################################################################################
Update 		    : Suivi des mise à jour du script.
############################################################################################
Date            : 13/12/2024
Version         : V1
Description     : Initialisation
By              : Aurélien OLIVIER
------------------------------------------------------------------------------------------- 
Date            : 19/12/2024
Version         : V2
Description     : correction and update after test with a client
By              : Aurélien OLIVIER
------------------------------------------------------------------------------------------- 
Date            : 19/02/2025
Version         : V2
Description     : correction and update after test with a client
By              : Aurélien OLIVIER
###########################################################################################>

#La commande Clear-Host nettoie l'affichage de la console d'exécution
Clear-Host
#Purge toutes les variables de la console PowerShell sur la session actuelle 
Remove-Variable * -ErrorAction SilentlyContinue
# Définir le chemin du fichier de log 
$PathLogFile = "C:\"
# Obtenir la date et l'heure actuelles dans un format spécifique
$DateHeure = Get-Date -Format "yyyyMMdd_HHmmss"
# Créer un nom de fichier en utilisant la date et l'heure
$NameLogFile = "CSP_GDAP_Azure_v2_$dateHeure.txt"
$LogFile = $PathLogFile + $NameLogFile
# Afficher le nom du fichier
Write-Host "L'emplacement du fichier de log de ce script est : " -ForegroundColor Cyan -NoNewline 
Write-Host $LogFile -ForegroundColor Magenta 
write-host 
Write-Host "Lancement du script du CSP_GDAP_Azure_v2.ps1 le " -ForegroundColor Cyan  
get-date 
write-host 

# Démarrer la transcription
Start-Transcript -Path $LogFile
try {
    # Test l'exécution de scripts PowerShell et installation module AZ pour la suite du script
    $executionPolicy = Get-ExecutionPolicy -ErrorAction Stop
    if ($executionPolicy -eq 'RemoteSigned') {
            Write-Host "La politique d'exécution est déjà définie sur "-ForegroundColor Cyan -NoNewline 
            Write-Host "RemoteSigned." -ForegroundColor Green
    } else {
            Write-Host "La politique d'exécution actuelle est " -ForegroundColor Cyan -NoNewline 
            Write-Host "$executionPolicy" -ForegroundColor Yellow
            try {
                Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -ErrorAction Stop
                Write-Host "La politique d'exécution a été définie sur " -ForegroundColor Cyan -NoNewline 
                Write-Host "RemoteSigned." -ForegroundColor Green
            } catch {
                Write-Host "Erreur lors de la définition de la politique d'exécution : $_" -ForegroundColor Red
            }
            # Installer le module Az
            try {
                Install-Module -Name Az -AllowClobber -Force -ErrorAction Stop
                Write-Host "Le module Az a été installé avec succès." -ForegroundColor Green
            } catch {
                Write-Host "Erreur lors de l'installation du module Az : $_" -ForegroundColor Red
            }
            # Importer le module Az
            try {
                Import-Module -Name Az -ErrorAction Stop
                Write-Host "Le module Az a été importé avec succès." -ForegroundColor Green
            } catch {
                Write-Host "Erreur lors de l'importation du module Az : $_" -ForegroundColor Red
            }
    }
    Write-Host
    Write-Host "Connexion à Azure" -ForegroundColor Yellow
    Write-Host
    Write-Host "Ouvrir un navigateur web et copier l'adresse suivante : " -ForegroundColor Cyan -NoNewline
    write-host "https://microsoft.com/devicelogin" -ForegroundColor Magenta
    Write-Host "Le Code de session est indiqué ci-dessous "-ForegroundColor Cyan
    Write-Host
    # Se connecter à Azure avec le MFA
    Connect-AzAccount -UseDeviceAuthentication

    # Obtenir le groupe de management racine 
    $racine = Get-AzManagementGroup -GroupName "root" 
    
    <# Définir l'ID AdminAgents du CSP PARTNER et les rôles à appliquer
    ID CSP SCC AdminAgents : 84df79be-5eb5-4a05-b9d4-72951df23ee2
    #>
    $SCC_CSP_AdminAgents = "84df79be-5eb5-4a05-b9d4-72951df23ee2"
    $Roles = @("Reader", "Billing Reader", "Cost Management Contributor", "Monitoring Reader", "Quota Request Operator", "Support Request Contributor") 

    # Application des roles en fonction du groupe à la racine du groupe de management pour l'application sur les tous les abonnements d'un client 
    foreach ($role in $Roles) {
        # Ajouter le rôle au groupe à la racine du groupe de management
        New-AzRoleAssignment -ObjectId $SCC_CSP_AdminAgents -RoleDefinitionName $role -scope "/" -ObjectType "ForeignGroup"

        Write-Host "Les droits " -ForegroundColor Cyan -NoNewline
        Write-Host $role -ForegroundColor Red -NoNewline
        Write-Host " ont été ajoutés à la racine " -ForegroundColor Cyan -NoNewline
        Write-Host $racine.Id -ForegroundColor Red

    }
    
    Write-Host "Liste des rôles attribués au groupe de management racine avec le nom d'affichage Foreign Principal" -ForegroundColor Cyan 
    # Obtenir les rôles attribués au groupe de management racine avec le nom d'affichage "Foreign Principal" 
    Get-AzRoleAssignment -ObjectId $racine.Id | Where-Object {$_.DisplayName -match "Foreign Principal"} | Select-Object Scope, DisplayName, RoleDefinitionName, RoleDefinitionId, ObjectId

    $context = Get-AzContext
    Write-Host " " 
    Write-Host "Déconnexion du contexte azure : "$context -ForegroundColor Yellow
    # Déconnexion à l'aide des informations contextuelles
    Disconnect-AzAccount -AzureContext $context 
} catch {
    Write-Host "Erreur capturée : $_" -ForegroundColor Red
} finally {
    # Arrêter la transcription
    Stop-Transcript
}

Write-Host "" 
Write-Host "Le script a terminé son exécution. Les actions et erreurs ont été enregistrées dans " -ForegroundColor Green -NoNewline
Write-Host $LogFile -ForegroundColor Magenta 
write-host 
Write-Host "Fin du script du CSP_GDAP_Azure_v2.ps1 le " -ForegroundColor Cyan  
get-date 
#Purge toutes les variables de la console PowerShell sur la session actuelle 
Remove-Variable * -ErrorAction SilentlyContinue
