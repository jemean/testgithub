# Script de Redémarrage de VM VMware

Script PowerShell professionnel pour redémarrer des machines virtuelles VMware avec vérification complète de l'état.

## Prérequis

- PowerShell 5.1 ou supérieur
- Module VMware.PowerCLI installé
- Accès à un serveur vCenter
- Droits suffisants pour redémarrer des VMs

### Installation de PowerCLI

```powershell
Install-Module -Name VMware.PowerCLI -Scope CurrentUser
```

## Fonctionnalités

- ✅ Connexion sécurisée au vCenter
- ✅ Vérification de l'état initial de la VM
- ✅ Redémarrage gracieux (via Guest OS)
- ✅ Détection automatique du redémarrage (basée sur l'uptime)
- ✅ Vérification de l'état post-redémarrage
- ✅ Système de timeout configurable
- ✅ Vérification optionnelle des VMware Tools
- ✅ Logging complet avec horodatage
- ✅ Gestion d'erreurs robuste
- ✅ Code retour approprié (exit 0/1)

## Utilisation

### Syntaxe de base

```powershell
.\Restart-VMwareVM.ps1 -vCenterServer <serveur> -VMName <nom_vm>
```

### Exemples

#### Exemple 1 : Redémarrage simple
```powershell
.\Restart-VMwareVM.ps1 -vCenterServer "vcenter.domain.com" -VMName "VM-PROD-01"
```

#### Exemple 2 : Avec identifiants et timeout personnalisé
```powershell
$cred = Get-Credential
.\Restart-VMwareVM.ps1 -vCenterServer "vcenter.domain.com" -VMName "VM-PROD-01" -Credential $cred -TimeoutMinutes 15
```

#### Exemple 3 : Avec vérification des VMware Tools
```powershell
.\Restart-VMwareVM.ps1 -vCenterServer "vcenter.domain.com" -VMName "VM-PROD-01" -VerifyTools
```

## Paramètres

| Paramètre | Type | Obligatoire | Description | Défaut |
|-----------|------|-------------|-------------|--------|
| `vCenterServer` | String | Oui | Nom ou IP du serveur vCenter | - |
| `VMName` | String | Oui | Nom de la VM à redémarrer | - |
| `Credential` | PSCredential | Non | Identifiants pour vCenter | Prompt |
| `TimeoutMinutes` | Int | Non | Délai max d'attente (1-60 min) | 10 |
| `VerifyTools` | Switch | Non | Vérifie l'état des VMware Tools | False |

## Processus de Vérification

Le script effectue les vérifications suivantes :

1. **Avant le redémarrage :**
   - État de la VM (PowerState)
   - État du système invité (GuestState)
   - Statut des VMware Tools
   - Adresse IP
   - Uptime actuel

2. **Pendant le redémarrage :**
   - Détection du redémarrage via la diminution de l'uptime
   - Surveillance continue de l'état toutes les 10 secondes
   - Affichage de la progression

3. **Après le redémarrage :**
   - PowerState = PoweredOn
   - GuestState = Running
   - VMware Tools opérationnels (si -VerifyTools activé)
   - Adresse IP assignée

## Fichiers de Log

Le script génère un fichier de log avec horodatage :
```
VMRestart_YYYYMMDD_HHmmss.log
```

Exemple :
```
[2025-01-15 14:32:10] [INFO] Démarrage du script de redémarrage VM
[2025-01-15 14:32:11] [SUCCESS] Connecté avec succès à vcenter.domain.com
[2025-01-15 14:32:15] [SUCCESS] Redémarrage détecté! (Uptime: 0.5 minutes)
[2025-01-15 14:35:20] [SUCCESS] Redémarrage terminé avec succès!
```

## Codes de Retour

- `0` : Succès - VM redémarrée correctement
- `1` : Échec - Erreur ou timeout

## Gestion des Erreurs

Le script gère les situations suivantes :

- Module PowerCLI non installé
- Échec de connexion au vCenter
- VM introuvable
- VM non démarrée (impossible de redémarrer)
- Timeout dépassé
- Problèmes réseau/API

## Sécurité

- Utilisation de `PSCredential` pour les identifiants
- Validation des paramètres d'entrée
- Gestion sécurisée des certificats (configurable)
- Déconnexion automatique même en cas d'erreur

## Bonnes Pratiques

1. **Testez d'abord en environnement de test**
2. **Ajustez le timeout** selon la complexité de vos VMs
3. **Vérifiez les logs** pour le troubleshooting
4. **Utilisez des comptes de service** avec droits minimums
5. **Planifiez les redémarrages** en dehors des heures de production

## Dépannage

### Le module PowerCLI n'est pas trouvé
```powershell
Install-Module -Name VMware.PowerCLI -Scope CurrentUser -Force
Import-Module VMware.PowerCLI
```

### Erreur de certificat SSL
Le script ignore les erreurs de certificat par défaut. Pour modifier ce comportement, éditez la ligne :
```powershell
Set-PowerCLIConfiguration -InvalidCertificateAction Ignore -Confirm:$false
```

### Timeout trop court
Augmentez le paramètre `-TimeoutMinutes` :
```powershell
.\Restart-VMwareVM.ps1 ... -TimeoutMinutes 20
```

## Intégration

### Avec un système de monitoring
```powershell
$exitCode = & .\Restart-VMwareVM.ps1 -vCenterServer "vcenter" -VMName "VM01"
if ($LASTEXITCODE -eq 0) {
    Send-Notification "VM redémarrée avec succès"
} else {
    Send-Alert "Échec du redémarrage de la VM"
}
```

### Avec planificateur de tâches
```powershell
# Créer une tâche planifiée
$action = New-ScheduledTaskAction -Execute "PowerShell.exe" -Argument "-File C:\Scripts\Restart-VMwareVM.ps1 -vCenterServer vcenter -VMName VM01"
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 2am
Register-ScheduledTask -Action $action -Trigger $trigger -TaskName "VM Restart Weekly"
```

## Licence

Ce script est fourni "tel quel" sans garantie.

## Support

Pour toute question ou amélioration, consultez la documentation VMware PowerCLI :
- [VMware PowerCLI Documentation](https://developer.vmware.com/powercli)
- [VMware PowerCLI Community](https://communities.vmware.com/t5/VMware-PowerCLI/ct-p/2006)
