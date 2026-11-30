<###########################################################################################
Project		: GESTION DES GPAD CSP MICROSOFT APRES MIGRATION DE CSP
############################################################################################
Date			: 13/12/2024
By			    : Aurélien OLIVIER - SCC FRANCE
Version		    : 1.0
Nom ps1         : CSP_GDAP_Azure_v1.ps1
Description 	: 
Ce script permet de mettre en place les droits de SCC en tant que CSP Microsoft, sur le ou 
les abonnement(s) d'un client finale en fonction de groupe de sécurité de l'EntraID de CSP 
de SCC. 
Ce script doit être exécuté après toute migration de CSP Microsoft.     
                
Prérequis       : 
1 - Ce script doit être exécuté par le client finale.
2 - La personne exécutant le script doit disposer un compte Global Admin sur son EntraID. 
3 - La relation d'administration entre le fournisseur CSP et le client finale doit être active. 
4 - Définir le chemin du fichier de log ou laiser la valeur par défaut en ligne 41
5 - Le CSP Microsoft doit définir ces propres groupes de sécurité et les droits dont il a besoin
    en bloc lignes 127-140.

Références      : 
https://learn.microsoft.com/en-us/archive/blogs/hybridcloudbp/identity-and-rights-management-in-csp-model#managing-azure-subscriptions
https://learn.microsoft.com/en-us/answers/questions/481494/azure-csp-customer-downgrade-foreign-principal-csp
https://learn.microsoft.com/fr-fr/partner-center/customers/customers-revoke-admin-privileges#delegated-admin-privileges-in-azure-ad
https://learn.microsoft.com/en-us/partner-center/billing/partner-earned-credit-troubleshoot
https://learn.microsoft.com/en-us/partner-center/customers/reinstate-csp
https://learn.microsoft.com/en-us/partner-center/customers/customers-revoke-admin-privileges#delegated-admin-privileges-in-azure-ad 
                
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
###########################################################################################>

function ApplyRoles {
    param (
        [string]$fctsubscriptions,
        [string]$fctroles,
        [string]$fctGrpSec
    )
    # Corps de la fonction
    foreach ($subscription in $fctsubscriptions) {
        # Sélectionner l'abonnement courant
        Select-AzSubscription -SubscriptionId $subscription.Id
              
        # Ajouter le rôle au groupe
        New-AzRoleAssignment -ObjectId $fctGrpSec -RoleDefinitionName $fctroles -ObjectType "ForeignGroup" #-scope "/"

        Write-Host "Les droits " -ForegroundColor Cyan -NoNewline
        Write-Host $fctroles -ForegroundColor Red -NoNewline
        Write-Host " ont été ajoutés à l'abonnement " -ForegroundColor Cyan -NoNewline
        Write-Host $subscription.Id -ForegroundColor Red
    }
}

#La commande Clear-Host nettoie l'affichage de la console d'exécution
Clear-Host
#Purge toutes les variables de la console PowerShell sur la session actuelle 
Remove-Variable * -ErrorAction SilentlyContinue
# Définir le chemin du fichier de log 
$PathLogFile = "C:\"
# Obtenir la date et l'heure actuelles dans un format spécifique
$DateHeure = Get-Date -Format "yyyyMMdd_HHmmss"
# Créer un nom de fichier en utilisant la date et l'heure
$NameLogFile = "CSP_GDAP_Azure_v1_$dateHeure.txt"
$LogFile = $PathLogFile + $NameLogFile
# Afficher le nom du fichier
Write-Host "L'emplacement du fichier de log de ce script est : " -ForegroundColor Cyan -NoNewline 
Write-Host $LogFile -ForegroundColor Magenta 
write-host 
Write-Host "Lancement du script du CSP_GDAP_Azure_v1.ps1 le " -ForegroundColor Cyan  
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
    # Obtenir tous les abonnements
    $subscriptions = Get-AzSubscription

    <# Définir l'ID des groupes que tu veux ajouter et les rôles à appliquer
    ID CSP SCC GS - SCC CSP - FinOps : 6a588fa5-85b2-4fa3-846a-3ab3eed62019
    ID CSP SCC GS - SCC CSP - Support : a4665e8d-b47f-4065-ac84-5747e755cdd8
    ID CSP GS - SCC CSP - Reader : f7e766dc-f10b-44ae-a53e-ed57c85c203d
    #>
    $SCC_grp_FinOps = "6a588fa5-85b2-4fa3-846a-3ab3eed62019"
    $SCC_grp_Support = "a4665e8d-b47f-4065-ac84-5747e755cdd8"
    $SCC_grp_Reader = "f7e766dc-f10b-44ae-a53e-ed57c85c203d"
    $roles1 = "Reader"
    $roles2 = "Billing Reader"
    $roles3 = "Cost Management Contributor"
    $roles4 = "Monitoring Reader"
    $roles5 = "Quota Request Operator"
    $roles6 = "Support Request Contributor"

    # Application du roles en fonction du groupe de sécurité sur tous les abonnements 
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles1 -fctGrpSec $SCC_grp_Reader 
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles2 -fctGrpSec $SCC_grp_FinOps
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles3 -fctGrpSec $SCC_grp_FinOps
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles4 -fctGrpSec $SCC_grp_Support
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles5 -fctGrpSec $SCC_grp_Support
    ApplyRoles -fctsubscriptions $subscriptions -fctroles $roles6 -fctGrpSec $SCC_grp_Support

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
Write-Host "Fin du script du CSP_GDAP_Azure_v1.ps1 le " -ForegroundColor Cyan  
get-date 
#Purge toutes les variables de la console PowerShell sur la session actuelle 
Remove-Variable * -ErrorAction SilentlyContinue
