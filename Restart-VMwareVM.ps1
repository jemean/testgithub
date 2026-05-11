<#
.SYNOPSIS
    Redémarre une machine virtuelle VMware avec vérification de l'état.

.DESCRIPTION
    Ce script redémarre une machine virtuelle VMware en utilisant l'API PowerCLI.
    Il vérifie l'état de la VM avant et après le redémarrage et s'assure que
    le redémarrage s'est effectué correctement avec un système de timeout.

.PARAMETER vCenterServer
    Nom ou adresse IP du serveur vCenter.

.PARAMETER VMName
    Nom de la machine virtuelle à redémarrer.

.PARAMETER Credential
    Identifiants pour se connecter au vCenter (optionnel, prompt si non fourni).

.PARAMETER TimeoutMinutes
    Délai d'attente maximum en minutes pour le redémarrage (défaut: 10).

.PARAMETER VerifyTools
    Vérifie également l'état des VMware Tools après le redémarrage.

.EXAMPLE
    .\Restart-VMwareVM.ps1 -vCenterServer "vcenter.domain.com" -VMName "VM-PROD-01"

.EXAMPLE
    $cred = Get-Credential
    .\Restart-VMwareVM.ps1 -vCenterServer "vcenter.domain.com" -VMName "VM-PROD-01" -Credential $cred -TimeoutMinutes 15 -VerifyTools

.NOTES
    Auteur: Script Professionnel VMware
    Version: 1.0
    Prérequis: Module VMware.PowerCLI doit être installé
    Installation: Install-Module -Name VMware.PowerCLI -Scope CurrentUser
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, HelpMessage = "Serveur vCenter")]
    [string]$vCenterServer,

    [Parameter(Mandatory = $true, HelpMessage = "Nom de la VM à redémarrer")]
    [string]$VMName,

    [Parameter(Mandatory = $false)]
    [PSCredential]$Credential,

    [Parameter(Mandatory = $false)]
    [ValidateRange(1, 60)]
    [int]$TimeoutMinutes = 10,

    [Parameter(Mandatory = $false)]
    [switch]$VerifyTools
)

#Requires -Version 5.1

# Configuration du logging
$ErrorActionPreference = "Stop"
$LogFile = "VMRestart_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

#region Fonctions

function Write-Log {
    <#
    .SYNOPSIS
        Écrit un message dans le log et la console.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [Parameter(Mandatory = $false)]
        [ValidateSet("INFO", "WARNING", "ERROR", "SUCCESS")]
        [string]$Level = "INFO"
    )

    $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $LogMessage = "[$Timestamp] [$Level] $Message"

    # Écriture dans le fichier log
    Add-Content -Path $LogFile -Value $LogMessage

    # Affichage console avec couleurs
    switch ($Level) {
        "INFO"    { Write-Host $LogMessage -ForegroundColor Cyan }
        "WARNING" { Write-Host $LogMessage -ForegroundColor Yellow }
        "ERROR"   { Write-Host $LogMessage -ForegroundColor Red }
        "SUCCESS" { Write-Host $LogMessage -ForegroundColor Green }
    }
}

function Test-PowerCLIModule {
    <#
    .SYNOPSIS
        Vérifie que le module PowerCLI est installé.
    #>
    Write-Log "Vérification du module VMware.PowerCLI..."

    $module = Get-Module -Name VMware.PowerCLI -ListAvailable

    if (-not $module) {
        Write-Log "Le module VMware.PowerCLI n'est pas installé." -Level ERROR
        Write-Log "Installez-le avec: Install-Module -Name VMware.PowerCLI -Scope CurrentUser" -Level ERROR
        return $false
    }

    Write-Log "Module VMware.PowerCLI trouvé (Version: $($module.Version))" -Level SUCCESS
    return $true
}

function Connect-VCenter {
    <#
    .SYNOPSIS
        Établit la connexion au serveur vCenter.
    #>
    param(
        [string]$Server,
        [PSCredential]$Cred
    )

    try {
        Write-Log "Connexion au serveur vCenter: $Server..."

        # Désactiver les avertissements de certificat (à adapter selon politique de sécurité)
        Set-PowerCLIConfiguration -InvalidCertificateAction Ignore -Confirm:$false -Scope Session | Out-Null

        if ($Cred) {
            $connection = Connect-VIServer -Server $Server -Credential $Cred -ErrorAction Stop
        } else {
            $connection = Connect-VIServer -Server $Server -ErrorAction Stop
        }

        Write-Log "Connecté avec succès à $Server" -Level SUCCESS
        return $connection
    }
    catch {
        Write-Log "Erreur lors de la connexion au vCenter: $($_.Exception.Message)" -Level ERROR
        throw
    }
}

function Get-VMStatus {
    <#
    .SYNOPSIS
        Récupère l'état détaillé d'une VM.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    try {
        $vm = Get-VM -Name $Name -ErrorAction Stop

        $status = [PSCustomObject]@{
            Name           = $vm.Name
            PowerState     = $vm.PowerState
            GuestState     = $vm.Guest.State
            ToolsStatus    = $vm.Guest.ExtensionData.ToolsStatus
            ToolsVersion   = $vm.Guest.ToolsVersion
            OSFullName     = $vm.Guest.OSFullName
            IPAddress      = $vm.Guest.IPAddress -join ", "
            UptimeSeconds  = if ($vm.PowerState -eq "PoweredOn") {
                (Get-Stat -Entity $vm -Stat "sys.uptime.latest" -Realtime -MaxSamples 1 -ErrorAction SilentlyContinue).Value
            } else {
                0
            }
        }

        return $status
    }
    catch {
        Write-Log "Erreur lors de la récupération de l'état de la VM: $($_.Exception.Message)" -Level ERROR
        throw
    }
}

function Restart-VMWithVerification {
    <#
    .SYNOPSIS
        Redémarre la VM et vérifie le redémarrage.
    #>
    param(
        [string]$Name,
        [int]$Timeout,
        [bool]$CheckTools
    )

    try {
        # Récupération de l'état initial
        Write-Log "Récupération de l'état initial de la VM '$Name'..."
        $initialStatus = Get-VMStatus -Name $Name

        Write-Log "État initial:"
        Write-Log "  - PowerState: $($initialStatus.PowerState)"
        Write-Log "  - GuestState: $($initialStatus.GuestState)"
        Write-Log "  - ToolsStatus: $($initialStatus.ToolsStatus)"
        Write-Log "  - IP Address: $($initialStatus.IPAddress)"

        if ($initialStatus.PowerState -ne "PoweredOn") {
            Write-Log "La VM n'est pas dans l'état PoweredOn. État actuel: $($initialStatus.PowerState)" -Level WARNING
            Write-Log "Impossible de redémarrer une VM qui n'est pas démarrée." -Level ERROR
            return $false
        }

        # Sauvegarde de l'uptime initial
        $initialUptime = $initialStatus.UptimeSeconds
        Write-Log "  - Uptime initial: $([math]::Round($initialUptime/60, 2)) minutes"

        # Redémarrage de la VM
        Write-Log "Démarrage du redémarrage de la VM '$Name'..." -Level WARNING
        $vm = Get-VM -Name $Name

        # Utilisation de Restart-VMGuest pour un redémarrage gracieux
        Restart-VMGuest -VM $vm -Confirm:$false | Out-Null
        Write-Log "Commande de redémarrage envoyée avec succès."

        # Attente et vérification
        $timeoutSeconds = $Timeout * 60
        $elapsedSeconds = 0
        $checkIntervalSeconds = 10
        $restartDetected = $false

        Write-Log "Surveillance du redémarrage (timeout: $Timeout minutes)..."

        while ($elapsedSeconds -lt $timeoutSeconds) {
            Start-Sleep -Seconds $checkIntervalSeconds
            $elapsedSeconds += $checkIntervalSeconds

            try {
                $currentStatus = Get-VMStatus -Name $Name
                $currentUptime = $currentStatus.UptimeSeconds

                # Détection du redémarrage (uptime diminué)
                if (-not $restartDetected -and $currentUptime -lt $initialUptime) {
                    Write-Log "Redémarrage détecté! (Uptime: $([math]::Round($currentUptime/60, 2)) minutes)" -Level SUCCESS
                    $restartDetected = $true
                }

                # Vérification que la VM est bien revenue en ligne
                if ($restartDetected) {
                    $progressPercent = [math]::Round(($elapsedSeconds / $timeoutSeconds) * 100)
                    Write-Log "[$progressPercent%] État: $($currentStatus.PowerState) | Guest: $($currentStatus.GuestState) | Tools: $($currentStatus.ToolsStatus)"

                    # Conditions de succès
                    $isRunning = $currentStatus.PowerState -eq "PoweredOn"
                    $guestReady = $currentStatus.GuestState -eq "Running"
                    $toolsOk = if ($CheckTools) {
                        $currentStatus.ToolsStatus -in @("toolsOk", "toolsOld")
                    } else {
                        $true
                    }
                    $hasIP = -not [string]::IsNullOrWhiteSpace($currentStatus.IPAddress)

                    if ($isRunning -and $guestReady -and $toolsOk -and $hasIP) {
                        Write-Log ""
                        Write-Log "========================================" -Level SUCCESS
                        Write-Log "Redémarrage terminé avec succès!" -Level SUCCESS
                        Write-Log "========================================" -Level SUCCESS
                        Write-Log "État final de la VM '$Name':"
                        Write-Log "  - PowerState: $($currentStatus.PowerState)" -Level SUCCESS
                        Write-Log "  - GuestState: $($currentStatus.GuestState)" -Level SUCCESS
                        Write-Log "  - ToolsStatus: $($currentStatus.ToolsStatus)" -Level SUCCESS
                        Write-Log "  - IP Address: $($currentStatus.IPAddress)" -Level SUCCESS
                        Write-Log "  - Temps total: $([math]::Round($elapsedSeconds/60, 2)) minutes" -Level SUCCESS

                        return $true
                    }
                }
            }
            catch {
                Write-Log "Erreur lors de la vérification: $($_.Exception.Message)" -Level WARNING
            }
        }

        # Timeout atteint
        Write-Log "TIMEOUT: Le redémarrage n'a pas été complété dans le délai imparti ($Timeout minutes)." -Level ERROR
        return $false
    }
    catch {
        Write-Log "Erreur lors du redémarrage de la VM: $($_.Exception.Message)" -Level ERROR
        return $false
    }
}

#endregion

#region Script Principal

try {
    Write-Log "========================================" -Level INFO
    Write-Log "Démarrage du script de redémarrage VM" -Level INFO
    Write-Log "========================================" -Level INFO
    Write-Log "Paramètres:"
    Write-Log "  - vCenter: $vCenterServer"
    Write-Log "  - VM: $VMName"
    Write-Log "  - Timeout: $TimeoutMinutes minutes"
    Write-Log "  - Vérifier Tools: $VerifyTools"
    Write-Log ""

    # Vérification du module PowerCLI
    if (-not (Test-PowerCLIModule)) {
        exit 1
    }

    # Import du module
    Write-Log "Importation du module VMware.PowerCLI..."
    Import-Module VMware.PowerCLI -ErrorAction Stop

    # Connexion au vCenter
    $vCenterConnection = Connect-VCenter -Server $vCenterServer -Cred $Credential

    # Redémarrage de la VM avec vérification
    $result = Restart-VMWithVerification -Name $VMName -Timeout $TimeoutMinutes -CheckTools $VerifyTools

    # Déconnexion
    Write-Log "Déconnexion du vCenter..."
    Disconnect-VIServer -Server $vCenterServer -Confirm:$false

    if ($result) {
        Write-Log ""
        Write-Log "Script terminé avec succès!" -Level SUCCESS
        Write-Log "Log complet disponible dans: $LogFile"
        exit 0
    } else {
        Write-Log ""
        Write-Log "Script terminé avec des erreurs." -Level ERROR
        Write-Log "Log complet disponible dans: $LogFile"
        exit 1
    }
}
catch {
    Write-Log "Erreur fatale: $($_.Exception.Message)" -Level ERROR
    Write-Log "Stack Trace: $($_.ScriptStackTrace)" -Level ERROR

    # Tentative de déconnexion en cas d'erreur
    try {
        if ($vCenterConnection) {
            Disconnect-VIServer -Server $vCenterServer -Confirm:$false -ErrorAction SilentlyContinue
        }
    }
    catch {
        # Ignorer les erreurs de déconnexion
    }

    Write-Log "Log complet disponible dans: $LogFile"
    exit 1
}

#endregion
