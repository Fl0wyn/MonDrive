#Requires -Version 5.1
<#
    Collecteurs MonDrive : lecture de la liste des serveurs et interrogation des volumes
    (Windows par CIM, Linux par OpenSSH). Chargé dans chaque runspace de collecte.
#>

Set-StrictMode -Version Latest

#region Liste des serveurs ------------------------------------------------------

# Nom d'hôte (RFC 1123) ou adresse IPv4 ; les adresses IPv6 sont validées par [IPAddress].
$script:HostNamePattern = '^(?=.{1,253}$)[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
# Utilisateur Linux : pas de tiret initial (ce serait une option de ssh), ni espace, ni caractère spécial.
$script:UserNamePattern = '^[A-Za-z_][A-Za-z0-9_.-]{0,31}$'

function Test-ServerHostName {
    param([string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return $false }
    if ($Value -match $script:HostNamePattern) { return $true }
    $address = $null
    [Net.IPAddress]::TryParse($Value, [ref]$address) -and $Value.Contains(':')
}

function Read-ServerList {
    <#
        Lit la liste des serveurs. Formats acceptés :
          SERVEUR                      -> Windows
          utilisateur@serveur [port]   -> Linux (SSH par clé)
        Toute valeur est validée strictement avant d'être transmise à ssh.exe ou à CIM.
        Le contenu d'une ligne invalide n'est jamais recopié dans le rapport (il peut contenir un mot de passe).
    #>
    param([Parameter(Mandatory)][string]$Path)
    $servers = New-Object Collections.Generic.List[object]
    $problems = New-Object Collections.Generic.List[object]
    $seen = @{}
    $number = 0
    foreach ($raw in [IO.File]::ReadAllLines($Path)) {
        $number++
        $line = ($raw -replace '(^|\s)#.*$', '').Trim()
        if (-not $line) { continue }
        $tokens = @($line -split '\s+')
        $first = $tokens[0]

        if ($first.Contains('@')) {
            $at = $first.LastIndexOf('@')
            $user = $first.Substring(0, $at)
            $hostName = $first.Substring($at + 1)
            if ($user -notmatch $script:UserNamePattern -or -not (Test-ServerHostName $hostName)) {
                $problems.Add([pscustomobject]@{ line = $number; message = 'Utilisateur ou nom de serveur invalide : ligne ignorée.' })
                continue
            }
            $port = 22
            $extra = @($tokens | Select-Object -Skip 1)
            if ($extra.Count -ge 1 -and $extra[0] -match '^\d+$') {
                $value = [int64]$extra[0]
                if ($value -lt 1 -or $value -gt 65535) {
                    $problems.Add([pscustomobject]@{ line = $number; message = "$hostName : port invalide, ligne ignorée." })
                    continue
                }
                $port = [int]$value
                $extra = @($extra | Select-Object -Skip 1)
            }
            if ($extra.Count -gt 0) {
                # Ancien format « utilisateur@serveur port motDePasse » : le mot de passe est ignoré, jamais affiché.
                $problems.Add([pscustomobject]@{
                        line    = $number
                        message = "$hostName : élément supplémentaire ignoré (mot de passe ?). MonDrive utilise uniquement une clé SSH : retirez-le du fichier et changez ce mot de passe."
                    })
            }
            $server = [pscustomobject]@{ name = $hostName; host = $hostName; os = 'linux'; user = $user; port = $port }
        }
        else {
            if ($tokens.Count -gt 1 -or -not (Test-ServerHostName $first)) {
                $problems.Add([pscustomobject]@{ line = $number; message = 'Nom de serveur Windows invalide : ligne ignorée.' })
                continue
            }
            $server = [pscustomobject]@{ name = $first; host = $first; os = 'windows'; user = $null; port = $null }
        }

        $key = '{0}|{1}|{2}' -f $server.os, $server.host.ToLowerInvariant(), $server.port
        if ($seen.ContainsKey($key)) {
            $problems.Add([pscustomobject]@{ line = $number; message = "$($server.host) : doublon ignoré (déjà déclaré ligne $($seen[$key]))." })
            continue
        }
        $seen[$key] = $number
        $server | Add-Member -NotePropertyName id -NotePropertyValue $key
        $servers.Add($server)
    }
    [pscustomobject]@{ Servers = $servers.ToArray(); Problems = $problems.ToArray() }
}

#endregion

#region Joignabilité -------------------------------------------------------------

function Test-TcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 2000)
    $client = New-Object Net.Sockets.TcpClient
    try {
        $async = $client.BeginConnect($HostName, $Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne($TimeoutMs)) { return $false }
        $client.EndConnect($async)
        $true
    }
    catch { $false }
    finally { $client.Close() }
}

function Test-IcmpEcho {
    param([string]$HostName, [int]$TimeoutMs = 1500)
    $ping = New-Object Net.NetworkInformation.Ping
    try { $ping.Send($HostName, $TimeoutMs).Status -eq [Net.NetworkInformation.IPStatus]::Success }
    catch { $false }
    finally { $ping.Dispose() }
}

function Get-ReachabilityProblem {
    <# $null si le serveur semble joignable, sinon la raison (nom inconnu, aucune réponse). #>
    param([Parameter(Mandatory)]$Server)
    try { [void][Net.Dns]::GetHostAddresses($Server.host) }
    catch { return 'Nom introuvable (DNS).' }

    $ports = if ($Server.os -eq 'windows') { @(5985, 135) } else { @($Server.port) }
    foreach ($port in $ports) {
        if (Test-TcpPort -HostName $Server.host -Port $port) { return $null }
    }
    if (Test-IcmpEcho -HostName $Server.host) {
        return $null   # répond au ping : l'erreur de connexion sera plus explicite
    }
    'Aucune réponse (ping, port{0} {1}).' -f $(if ($ports.Count -gt 1) { 's' } else { '' }), ($ports -join ', ')
}

#endregion

#region Windows -----------------------------------------------------------------

function Get-FirstLine {
    param([string]$Text, [int]$MaxLength = 300)
    $line = @(($Text -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ }) | Select-Object -First 1
    if (-not $line) { return '' }
    if ($line.Length -gt $MaxLength) { $line = $line.Substring(0, $MaxLength) + '…' }
    $line
}

function Get-WindowsServerVolume {
    <# Volumes locaux d'un serveur Windows : WinRM (WSMan) puis DCOM, avec le compte courant. #>
    param(
        [Parameter(Mandatory)]$Server,
        [int]$TimeoutSec = 20
    )
    $failures = New-Object Collections.Generic.List[string]
    foreach ($protocol in 'Wsman', 'Dcom') {
        $session = $null
        try {
            $option = New-CimSessionOption -Protocol $protocol
            $session = New-CimSession -ComputerName $Server.host -SessionOption $option -OperationTimeoutSec $TimeoutSec -ErrorAction Stop
            $os = Get-CimInstance -CimSession $session -ClassName Win32_OperatingSystem -Property Caption, Version -OperationTimeoutSec $TimeoutSec -ErrorAction Stop
            $disks = @(Get-CimInstance -CimSession $session -ClassName Win32_LogicalDisk -Filter 'DriveType = 3' `
                    -Property DeviceID, VolumeName, FileSystem, Size, FreeSpace -OperationTimeoutSec $TimeoutSec -ErrorAction Stop)
            $volumes = foreach ($disk in ($disks | Sort-Object DeviceID)) {
                if (-not $disk.Size) { continue }
                [pscustomobject]@{
                    name       = [string]$disk.DeviceID
                    label      = [string]$disk.VolumeName
                    fileSystem = [string]$disk.FileSystem
                    sizeBytes  = [int64]$disk.Size
                    freeBytes  = [int64]$disk.FreeSpace
                    usedBytes  = [int64]$disk.Size - [int64]$disk.FreeSpace
                }
            }
            return [pscustomobject]@{
                osCaption = ([string]$os.Caption).Replace('Microsoft ', '').Trim()
                protocol  = if ($protocol -eq 'Wsman') { 'WinRM' } else { 'DCOM' }
                volumes   = @($volumes)
            }
        }
        catch {
            $failures.Add(('{0} : {1}' -f $(if ($protocol -eq 'Wsman') { 'WinRM' } else { 'DCOM' }), (Get-FirstLine $_.Exception.Message 200)))
        }
        finally {
            if ($session) { Remove-CimSession -CimSession $session -ErrorAction SilentlyContinue }
        }
    }
    throw ($failures -join ' | ')
}

#endregion

#region Linux -------------------------------------------------------------------

# Commande distante. À reprendre telle quelle dans authorized_keys (command="...") : voir le README.
$script:LinuxDfCommand = 'LC_ALL=C df -Pk'

function Find-SshClient {
    <#
        Client OpenSSH de Windows en priorité (Sysnative : vrai System32 depuis un PowerShell 32 bits),
        puis le PATH.
    #>
    $candidates = @()
    if (-not [Environment]::Is64BitProcess -and [Environment]::Is64BitOperatingSystem) {
        $candidates += Join-Path $env:SystemRoot 'Sysnative\OpenSSH\ssh.exe'
    }
    $candidates += Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    $command = Get-Command -Name ssh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    $null
}

function ConvertFrom-DfOutput {
    <#
        Analyse « df -Pk » (format POSIX, blocs de 1 Kio). Conserve les périphériques /dev/*
        (hors /dev/loop*), une seule fois chacun (les montages « bind » sont ignorés).
    #>
    param([string]$Text)
    $seen = @{}
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line -notmatch '^(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)%\s+(/.*)$') { continue }
        # Copie immédiate : tout -match / -notmatch suivant remplace $Matches.
        $device = $Matches[1]
        $size = [int64]$Matches[2] * 1024
        $available = [int64]$Matches[4] * 1024
        $mount = $Matches[6].TrimEnd()
        if (-not $device.StartsWith('/dev/') -or $device.StartsWith('/dev/loop')) { continue }
        if ($seen.ContainsKey($device)) { continue }
        $seen[$device] = $true
        if ($size -le 0) { continue }
        [pscustomobject]@{
            name       = $mount
            label      = $device
            fileSystem = $null
            sizeBytes  = $size
            freeBytes  = $available
            usedBytes  = $size - $available   # inclut l'espace réservé à root (ext4)
        }
    }
}

function Get-SshFailureMessage {
    param([string]$StdErr, $Server)
    $text = [string]$StdErr
    if ($text -match 'Host key verification failed|REMOTE HOST IDENTIFICATION HAS CHANGED|No .* host key is known') {
        return "Clé d'hôte inconnue ou modifiée : vérifiez l'empreinte du serveur lors d'une première connexion manuelle (voir README)."
    }
    if ($text -match 'Permission denied') {
        return "Authentification refusée : la clé publique MonDrive n'est pas autorisée pour $($Server.user)."
    }
    if ($text -match 'Connection refused|Connection reset|Connection closed by') { return "Connexion refusée ou fermée sur le port $($Server.port)." }
    if ($text -match 'timed out') { return 'Délai de connexion dépassé.' }
    if ($text -match 'Could not resolve hostname') { return 'Nom introuvable (DNS).' }
    if ($text -match "Load key .*(bad permissions|UNPROTECTED PRIVATE KEY)") {
        return 'Clé privée refusée par ssh : ses droits sont trop ouverts (voir README).'
    }
    $first = Get-FirstLine $text
    if ($first) { $first } else { 'Échec de la connexion SSH.' }
}

function Get-LinuxServerVolume {
    <# Volumes d'un serveur Linux par ssh.exe : clé uniquement, empreinte d'hôte obligatoire. #>
    param(
        [Parameter(Mandatory)]$Server,
        [int]$TimeoutSec = 20,
        [string]$SshPath,
        [string]$IdentityFile
    )
    if (-not $SshPath) {
        throw 'Client OpenSSH introuvable. Installez-le : Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0'
    }
    # Défense en profondeur : valeurs déjà validées par Read-ServerList.
    if ($Server.user -notmatch $script:UserNamePattern -or -not (Test-ServerHostName $Server.host)) {
        throw 'Serveur ou utilisateur invalide.'
    }
    $arguments = @(
        '-n', '-T',
        '-o', 'BatchMode=yes',                 # jamais d'invite (mot de passe, empreinte)
        '-o', 'StrictHostKeyChecking=yes',     # empreinte d'hôte connue obligatoire
        '-o', 'PasswordAuthentication=no',
        '-o', "ConnectTimeout=$TimeoutSec",
        '-o', 'ServerAliveInterval=5',
        '-o', 'ServerAliveCountMax=2',
        # Pas de LogLevel=ERROR : ssh.exe n'afficherait plus la cause d'un échec de connexion.
        '-p', [string]$Server.port,
        '-l', $Server.user
    )
    if ($IdentityFile) { $arguments += @('-i', $IdentityFile, '-o', 'IdentitiesOnly=yes') }
    $arguments += @($Server.host, $script:LinuxDfCommand)

    $result = Invoke-NativeCommand -FilePath $SshPath -ArgumentList $arguments -TimeoutSec ($TimeoutSec + 15)
    if ($result.ExitCode -ne 0) {
        if ($result.ExitCode -eq 255) { throw (Get-SshFailureMessage -StdErr $result.StdErr -Server $Server) }
        $detail = Get-FirstLine $result.StdErr
        throw ("La commande df a échoué (code {0}){1}" -f $result.ExitCode, $(if ($detail) { " : $detail" } else { '.' }))
    }
    $volumes = @(ConvertFrom-DfOutput -Text $result.StdOut)
    if ($volumes.Count -eq 0) { throw 'Réponse inattendue : aucun volume /dev/* dans la sortie de df.' }
    [pscustomobject]@{ osCaption = $null; protocol = 'SSH'; volumes = $volumes }
}

#endregion

function Get-MonDriveServer {
    <# Interroge un serveur ; ne lève jamais d'exception (le statut et le message décrivent l'échec). #>
    param(
        [Parameter(Mandatory)]$Server,
        [int]$TimeoutSec = 20,
        [string]$SshPath,
        [string]$IdentityFile
    )
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $result = [ordered]@{
        name       = $Server.name
        host       = $Server.host
        os         = $Server.os
        user       = $Server.user
        port       = $Server.port
        status     = 'ok'
        message    = $null
        osCaption  = $null
        protocol   = $null
        durationMs = 0
        volumes    = @()
    }
    try {
        $problem = Get-ReachabilityProblem -Server $Server
        if ($problem) {
            $result.status = 'unreachable'
            $result.message = $problem
        }
        else {
            $data = if ($Server.os -eq 'windows') {
                Get-WindowsServerVolume -Server $Server -TimeoutSec $TimeoutSec
            }
            else {
                Get-LinuxServerVolume -Server $Server -TimeoutSec $TimeoutSec -SshPath $SshPath -IdentityFile $IdentityFile
            }
            $result.osCaption = $data.osCaption
            $result.protocol = $data.protocol
            $result.volumes = @($data.volumes)
        }
    }
    catch {
        $result.status = 'error'
        $result.message = Get-FirstLine $_.Exception.Message 400
    }
    $result.durationMs = [int]$watch.ElapsedMilliseconds
    [pscustomobject]$result
}
