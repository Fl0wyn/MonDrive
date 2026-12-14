#Requires -Version 5.1
<#
.SYNOPSIS
    MonDrive : état de remplissage des disques d'une liste de serveurs Windows et Linux.

.DESCRIPTION
    Interroge en parallèle les serveurs de la liste (par défaut %ProgramData%\MonDrive\ListMonDrive.txt) :
      - Windows : CIM par WinRM, puis DCOM à défaut, avec le compte qui lance MonDrive ;
      - Linux   : ssh.exe (OpenSSH), par clé uniquement, empreinte d'hôte vérifiée.
    Produit un rapport HTML autonome, ouvert dans le navigateur par défaut.
    Aucun serveur web n'est démarré ; seule la vérification de version contacte GitHub
    (désactivable avec -NoUpdateCheck).

.PARAMETER ConfigPath
    Liste des serveurs. Par défaut : %ProgramData%\MonDrive\ListMonDrive.txt.

.PARAMETER IdentityFile
    Clé privée SSH à utiliser. Par défaut : %USERPROFILE%\.ssh\mondrive_ed25519 si elle existe,
    sinon les clés et l'agent SSH habituels.

.PARAMETER WarningPercent
    Seuil d'alerte de remplissage d'un volume (80 % par défaut).

.PARAMETER CriticalPercent
    Seuil critique de remplissage d'un volume (90 % par défaut).

.PARAMETER TimeoutSec
    Délai maximal d'une interrogation (20 s par défaut).

.PARAMETER ThrottleLimit
    Nombre de serveurs interrogés simultanément (16 par défaut).

.PARAMETER OutputDirectory
    Dossier des rapports. Par défaut : %LOCALAPPDATA%\MonDrive\Rapports (privé à l'utilisateur).

.PARAMETER Pdf
    Produit aussi un PDF à côté du rapport HTML (nécessite Edge ou Chrome).

.PARAMETER NoOpen
    N'ouvre pas le rapport à la fin (exécution planifiée).

.PARAMETER NoUpdateCheck
    Ne contacte pas GitHub pour vérifier la présence d'une nouvelle version.

.PARAMETER Update
    Installe la dernière version publiée (téléchargement vérifié par SHA-256, élévation UAC).

.PARAMETER EditConfig
    Ouvre la liste des serveurs dans le Bloc-notes (avec élévation : la liste est protégée).

.PARAMETER KeepReports
    Nombre de rapports conservés dans le dossier de sortie (30 par défaut).

.PARAMETER PassThru
    Renvoie l'objet du rapport (pour l'automatisation).

.EXAMPLE
    .\MonDrive.ps1

.EXAMPLE
    .\MonDrive.ps1 -Pdf -NoOpen -OutputDirectory D:\Rapports
#>
[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $env:ProgramData 'MonDrive\ListMonDrive.txt'),
    [string]$IdentityFile,
    [ValidateRange(1, 99)][int]$WarningPercent = 80,
    [ValidateRange(1, 100)][int]$CriticalPercent = 90,
    [ValidateRange(5, 300)][int]$TimeoutSec = 20,
    [ValidateRange(1, 64)][int]$ThrottleLimit = 16,
    [string]$OutputDirectory = (Join-Path $env:LOCALAPPDATA 'MonDrive\Rapports'),
    [switch]$Pdf,
    [switch]$NoOpen,
    [switch]$NoUpdateCheck,
    [switch]$Update,
    [switch]$EditConfig,
    [ValidateRange(1, 1000)][int]$KeepReports = 30,
    [switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$AppName = 'MonDrive'
$Repository = 'Fl0wyn/MonDrive'

. (Join-Path $PSScriptRoot 'lib\Common.ps1')
. (Join-Path $PSScriptRoot 'lib\Collectors.ps1')

$Version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'VERSION') -TotalCount 1).Trim()
$TemplatePath = Join-Path $PSScriptRoot 'report.template.html'

if ($Update) {
    Start-AppUpdate -InstallerPath (Join-Path $PSScriptRoot 'install.ps1')
    return
}

if ($WarningPercent -ge $CriticalPercent) {
    throw "Le seuil d'alerte ($WarningPercent %) doit être inférieur au seuil critique ($CriticalPercent %)."
}

if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    throw "Liste des serveurs introuvable : $ConfigPath. Réinstallez $AppName (install.ps1) ou indiquez -ConfigPath."
}
$ConfigPath = (Resolve-Path -LiteralPath $ConfigPath).ProviderPath

if ($EditConfig) {
    $notepad = Join-Path $env:SystemRoot 'System32\notepad.exe'
    $arguments = '"{0}"' -f $ConfigPath
    if (Test-IsAdministrator) { Start-Process -FilePath $notepad -ArgumentList $arguments }
    else { Start-Process -FilePath $notepad -ArgumentList $arguments -Verb RunAs }
    return
}

Write-AppBanner -Name $AppName -Version $Version -Subtitle 'État des disques des serveurs'

$updateJob = if ($NoUpdateCheck) { $null } else { Start-UpdateCheck -Repository $Repository }

# Avertissements affichés en tête du rapport
$warnings = New-Object Collections.Generic.List[string]
$aclWarning = Get-InstallationWarning -Root $PSScriptRoot -AppName $AppName
if ($aclWarning) { $warnings.Add($aclWarning) }
$configFindings = @(Get-InsecureAclFinding -Path @($ConfigPath, (Split-Path -Parent $ConfigPath)))
if ($configFindings.Count -gt 0) {
    $warnings.Add(("La liste des serveurs {0} est modifiable par « {1} » : un utilisateur pourrait y ajouter un serveur " +
            "piège pour capter vos identifiants. Réinstallez {2} (install.ps1) ou restreignez ses droits aux Administrateurs.") -f
        $ConfigPath, (($configFindings | ForEach-Object Account | Sort-Object -Unique) -join ' », « '), $AppName)
}

$list = Read-ServerList -Path $ConfigPath
$servers = @($list.Servers)
foreach ($problem in $list.Problems) {
    Write-Warning ("{0}, ligne {1} : {2}" -f (Split-Path -Leaf $ConfigPath), $problem.line, $problem.message)
}

if (-not $IdentityFile) {
    $defaultKey = Join-Path $env:USERPROFILE '.ssh\mondrive_ed25519'
    if (Test-Path -LiteralPath $defaultKey) { $IdentityFile = $defaultKey }
}
elseif (-not (Test-Path -LiteralPath $IdentityFile -PathType Leaf)) {
    throw "Clé SSH introuvable : $IdentityFile"
}
$sshPath = $null
if (@($servers | Where-Object { $_.os -eq 'linux' }).Count -gt 0) {
    $sshPath = Find-SshClient
    if (-not $sshPath) {
        $warnings.Add('Client OpenSSH introuvable : les serveurs Linux ne peuvent pas être interrogés. Installez-le avec : Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0')
    }
}
foreach ($warning in $warnings) { Write-Warning $warning }

$context = [pscustomobject]@{ TimeoutSec = $TimeoutSec; SshPath = $sshPath; IdentityFile = $IdentityFile }
$state = @{ Done = 0; Results = @{} }
$collect = {
    param($Item, $Context)
    Get-MonDriveServer -Server $Item -TimeoutSec $Context.TimeoutSec -SshPath $Context.SshPath -IdentityFile $Context.IdentityFile
}
$onResult = {
    param($Item, $Result)
    if (@($Result.PSObject.TypeNames) -contains 'Mon.ParallelError') {
        $Result = [pscustomobject]@{
            name = $Item.name; host = $Item.host; os = $Item.os; user = $Item.user; port = $Item.port
            status = 'error'; message = $Result.Message; osCaption = $null; protocol = $null; durationMs = 0; volumes = @()
        }
    }
    $state.Done++
    $state.Results[$Item.id] = $Result
    Write-StepStart -Index $state.Done -Total $servers.Count -Label $Item.name
    switch ($Result.status) {
        'ok' { Write-Host ('OK ({0} volume{1})' -f @($Result.volumes).Count, $(if (@($Result.volumes).Count -gt 1) { 's' } else { '' })) -ForegroundColor Green }
        'unreachable' { Write-Host "injoignable  $($Result.message)" -ForegroundColor DarkGray }
        default { Write-Host "erreur  $($Result.message)" -ForegroundColor Yellow }
    }
}

$watch = [Diagnostics.Stopwatch]::StartNew()
if ($servers.Count -eq 0) {
    Write-Warning "Aucun serveur dans $ConfigPath. Pour la modifier : $AppName.ps1 -EditConfig"
}
else {
    Invoke-Parallel -InputObject $servers -ScriptBlock $collect -Context $context -ThrottleLimit $ThrottleLimit -OnResult $onResult `
        -ImportScript @((Join-Path $PSScriptRoot 'lib\Common.ps1'), (Join-Path $PSScriptRoot 'lib\Collectors.ps1'))
}
Write-Host (' Collecte terminée en {0:N1} s' -f $watch.Elapsed.TotalSeconds) -ForegroundColor DarkGray

$report = [ordered]@{
    schema       = 2
    app          = [ordered]@{ name = $AppName; version = $Version; repository = "https://github.com/$Repository" }
    generatedAt  = ConvertTo-IsoDate (Get-Date)
    computer     = $env:COMPUTERNAME
    account      = "$env:USERDOMAIN\$env:USERNAME"
    configPath   = $ConfigPath
    thresholds   = [ordered]@{ warning = $WarningPercent / 100; critical = $CriticalPercent / 100 }
    durationMs   = [int]$watch.ElapsedMilliseconds
    warnings     = @($warnings.ToArray())
    configErrors = @($list.Problems)
    update       = Receive-UpdateCheck -Job $updateJob -CurrentVersion $Version
    # Ordre de la liste conservé
    servers      = @(foreach ($server in $servers) { $state.Results[$server.id] })
}

$stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$htmlPath = Join-Path $OutputDirectory ("{0}_{1}.html" -f $AppName, $stamp)
Write-HtmlReport -TemplatePath $TemplatePath -Data $report -Path $htmlPath
Write-Host ''
Write-Host ' Rapport : ' -NoNewline
Write-Host $htmlPath -ForegroundColor Green

if ($Pdf) {
    $pdfPath = [IO.Path]::ChangeExtension($htmlPath, '.pdf')
    try {
        Export-PdfReport -HtmlPath $htmlPath -PdfPath $pdfPath
        Write-Host ' PDF     : ' -NoNewline
        Write-Host $pdfPath -ForegroundColor Green
    }
    catch {
        Write-Warning $_.Exception.Message
    }
}

if ($report.update -and $report.update.available) {
    Write-Host ''
    Write-Host (" Nouvelle version disponible : v{0} (installée : v{1})." -f $report.update.latest, $Version) -ForegroundColor Yellow
    Write-Host " Pour mettre à jour : $AppName.ps1 -Update" -ForegroundColor Yellow
}

Remove-OldReport -Directory $OutputDirectory -Prefix "${AppName}_" -Keep $KeepReports

if (-not $NoOpen) { Invoke-Item -LiteralPath $htmlPath }
if ($PassThru) { [pscustomobject]$report }
