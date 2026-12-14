#Requires -Version 5.1
<#
.SYNOPSIS
    Installe, met a jour ou desinstalle MonDrive a partir d'une release GitHub verifiee.

.DESCRIPTION
    - Telecharge MonDrive.zip depuis une release GitHub (la derniere, ou celle de -Version).
    - Verifie son empreinte SHA-256 : empreinte calculee par GitHub (champ "digest" de l'API)
      et fichier MonDrive.zip.sha256 publie avec la release. Sans empreinte, l'installation est refusee.
    - Si les scripts sont signes (Authenticode), toutes les signatures doivent etre valides.
    - Installe dans %ProgramFiles%\MonDrive : ecriture reservee aux Administrateurs et a SYSTEM.
    - Cree le raccourci "MonDrive" sur le Bureau public (sans elevation : les serveurs distants
      sont interroges avec le compte de l'utilisateur).
    - Liste des serveurs : %ProgramData%\MonDrive\ListMonDrive.txt, modifiable uniquement par
      les Administrateurs (sinon un utilisateur pourrait y ajouter un serveur piege).
      L'ancienne liste C:\Exploitation\ListMonDrive.txt est reprise SANS les mots de passe,
      puis supprimee : elle contenait des mots de passe en clair, lisibles par tous.
    - Supprime la version 1.x (C:\Exploitation\MonDrive, MonDrive.exe, serveur web tiny.exe, plink.exe).

    IMPORTANT : ce fichier doit rester en ASCII pur (sans BOM). Les versions 1.x l'executent via
    "Invoke-WebRequest | Invoke-Expression" pour migrer, et un BOM ou un caractere accentue y
    provoque une erreur. Les accents des messages sont produits avec [char].

.PARAMETER Version
    Version a installer (ex. 2.0.0) ou "latest" (par defaut).

.PARAMETER PackagePath
    Installe depuis un MonDrive.zip local (serveur sans acces Internet). Exige -Sha256.

.PARAMETER Sha256
    Empreinte SHA-256 attendue du paquet local (publiee dans MonDrive.zip.sha256).

.PARAMETER InstallDir
    Dossier d'installation (par defaut : %ProgramFiles%\MonDrive).

.PARAMETER Uninstall
    Desinstalle MonDrive (la liste des serveurs et les rapports deja generes sont conserves).

.PARAMETER NoShortcut
    Ne cree pas de raccourci sur le Bureau.

.EXAMPLE
    .\install.ps1

.EXAMPLE
    .\install.ps1 -PackagePath D:\MonDrive.zip -Sha256 3f2a...
#>
[CmdletBinding()]
param(
    [string]$Version = 'latest',
    [string]$PackagePath,
    [string]$Sha256,
    [string]$InstallDir,
    [switch]$Uninstall,
    [switch]$NoShortcut,
    # Interne : garde la fenetre ouverte a la fin (relance avec elevation UAC)
    [switch]$PauseAtEnd
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$AppName = 'MonDrive'
$Repository = 'Fl0wyn/MonDrive'
$LegacyDir = 'C:\Exploitation\MonDrive'
$LegacyConfig = 'C:\Exploitation\ListMonDrive.txt'
$ConfigDir = Join-Path $env:ProgramData 'MonDrive'
$ConfigFile = Join-Path $ConfigDir 'ListMonDrive.txt'
$ShortcutRunsElevated = $false
$RequiredFiles = @('MonDrive.ps1', 'lib\Common.ps1', 'lib\Collectors.ps1', 'report.template.html', 'VERSION', 'install.ps1',
    'ListMonDrive.example.txt')

# Execute via Invoke-Expression par l'ancien programme de mise a jour 1.x (pas de fichier)
$FromLegacyUpdater = -not $PSCommandPath

# Caracteres accentues (fichier ASCII, voir la description)
$e1 = [char]0xE9; $e2 = [char]0xE8; $o3 = [char]0xF4

function Write-LegacyNotice {
    if (-not $FromLegacyUpdater) { return }
    Write-Host ''
    Write-Host " Migration termin${e1}e : lancez d${e1}sormais $AppName avec le raccourci $AppName du Bureau." -ForegroundColor Yellow
    Write-Host " Un message d'erreur concernant $AppName.exe peut suivre : il est sans cons${e1}quence." -ForegroundColor Yellow
}

function Write-Step([string]$Message) {
    Write-Host ' > ' -ForegroundColor DarkCyan -NoNewline
    Write-Host $Message
}

function Test-IsAdministrator {
    $principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-ProgramFilesDir {
    if ($env:ProgramW6432) { return $env:ProgramW6432 }
    $env:ProgramFiles
}

function New-TempDirectory {
    $path = Join-Path ([IO.Path]::GetTempPath()) ("$AppName-install-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $path | Out-Null
    $path
}

function Get-PropValue($InputObject, [string]$Name) {
    if ($null -eq $InputObject) { return $null }
    $prop = $InputObject.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    $null
}

function Get-Release {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $base = "https://api.github.com/repos/$Repository/releases"
    $uri = if ($Version -eq 'latest') { "$base/latest" } else { "$base/tags/v$($Version.TrimStart('vV'))" }
    Invoke-RestMethod -Uri $uri -UseBasicParsing -TimeoutSec 30 -Headers @{ Accept = 'application/vnd.github+json' }
}

function Get-ReleaseAsset($Release, [string]$Name) {
    @($Release.assets | Where-Object { $_.name -eq $Name }) | Select-Object -First 1
}

function Save-VerifiedAsset {
    <# Telecharge un fichier de la release et refuse tout fichier dont l'empreinte SHA-256 differe. #>
    param($Release, [string]$Name, [string]$Path)
    $asset = Get-ReleaseAsset $Release $Name
    if (-not $asset) { throw "Fichier $Name absent de la release $($Release.tag_name)." }
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $Path -UseBasicParsing -TimeoutSec 600

    $expected = New-Object Collections.Generic.List[string]
    $digest = [string](Get-PropValue $asset 'digest')
    if ($digest -match '^sha256:([0-9a-fA-F]{64})$') { $expected.Add($Matches[1].ToLowerInvariant()) }
    $sumAsset = Get-ReleaseAsset $Release "$Name.sha256"
    if ($sumAsset) {
        $sumFile = "$Path.sha256"
        Invoke-WebRequest -Uri $sumAsset.browser_download_url -OutFile $sumFile -UseBasicParsing -TimeoutSec 60
        $sumText = [IO.File]::ReadAllText($sumFile)
        if ($sumText -match '([0-9a-fA-F]{64})') { $expected.Add($Matches[1].ToLowerInvariant()) }
    }
    Assert-FileHash -Path $Path -Expected $expected.ToArray() -Name $Name
}

function Assert-FileHash {
    param([string]$Path, [string[]]$Expected, [string]$Name)
    if (-not $Expected -or $Expected.Count -eq 0) {
        Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
        throw "Aucune empreinte SHA-256 publi${e1}e pour $Name : installation refus${e1}e."
    }
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach ($hash in $Expected) {
        if ($hash.Trim().ToLowerInvariant() -ne $actual) {
            Remove-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
            throw "Empreinte SHA-256 invalide pour $Name (attendue $hash, obtenue $actual) : fichier supprim${e1}, installation annul${e1}e."
        }
    }
    Write-Step "Empreinte SHA-256 v${e1}rifi${e1}e : $actual"
}

function Resolve-PackageRoot([string]$Staging) {
    if (Test-Path -LiteralPath (Join-Path $Staging "$AppName.ps1")) { return $Staging }
    $sub = Join-Path $Staging $AppName
    if (Test-Path -LiteralPath (Join-Path $sub "$AppName.ps1")) { return $sub }
    throw "Paquet invalide : $AppName.ps1 introuvable."
}

function Test-PackageContent([string]$Root) {
    foreach ($file in $RequiredFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $Root $file))) { throw "Paquet incomplet : $file manquant." }
    }
    # Si un script est signe, tous doivent l'etre avec une signature valide.
    $signatures = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Filter *.ps1 | Get-AuthenticodeSignature)
    $signed = @($signatures | Where-Object { $_.Status -ne 'NotSigned' })
    if ($signed.Count -gt 0) {
        $invalid = @($signatures | Where-Object { $_.Status -ne 'Valid' })
        if ($invalid.Count -gt 0) {
            throw ("Signature Authenticode invalide : " + (($invalid | ForEach-Object { "$([IO.Path]::GetFileName($_.Path)) ($($_.Status))" }) -join ', '))
        }
        Write-Step "Signatures Authenticode valides ($($signed[0].SignerCertificate.Subject))."
    }
}

function Invoke-Icacls {
    & icacls.exe @args | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls a ${e1}chou${e1} ($($args -join ' ')) : code $LASTEXITCODE." }
}

function Protect-Directory([string]$Path) {
    <#
        Droits remplaces entierement, sur le dossier et tout son contenu :
          1. /reset : supprime toute entree explicite existante (dossier pre-cree par un autre compte...) ;
          2. heritage coupe, controle total : Administrateurs et SYSTEM ; lecture et execution : Utilisateurs ;
          3. proprietaire : Administrateurs.
        Aucun autre compte ne peut alors modifier les fichiers ni leurs droits.
    #>
    Invoke-Icacls $Path /reset /T /C /Q
    Invoke-Icacls $Path /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' /Q
    Invoke-Icacls $Path /setowner '*S-1-5-32-544' /T /C /Q
}

function Test-TrustedOwner([string]$Path) {
    <# Vrai si le proprietaire est Administrateurs, SYSTEM, TrustedInstaller ou l'utilisateur qui installe. #>
    $trusted = @('S-1-5-32-544', 'S-1-5-18', 'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464',
        [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    $owner = (Get-Acl -LiteralPath $Path).GetOwner([Security.Principal.SecurityIdentifier]).Value
    $trusted -contains $owner
}

function Assert-AppDirectory([string]$Path) {
    <# Refuse de remplacer ou supprimer un dossier existant qui n'est pas une installation de l'application. #>
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $isRoot = $full.Length -le 3
    $looksInstalled = (Test-Path -LiteralPath (Join-Path $Path "$AppName.ps1")) -and (Test-Path -LiteralPath (Join-Path $Path 'VERSION'))
    if ($isRoot -or -not $looksInstalled) {
        throw "$Path existe et ne contient pas d'installation de $AppName : op${e1}ration refus${e1}e."
    }
}

function Install-Directory([string]$Source, [string]$Target) {
    $backup = $null
    Assert-AppDirectory $Target
    if (Test-Path -LiteralPath $Target) {
        $backup = "$Target.old-" + (Get-Date -Format 'yyyyMMddHHmmss')
        Rename-Item -LiteralPath $Target -NewName (Split-Path -Leaf $backup)
    }
    try {
        New-Item -ItemType Directory -Path $Target -Force | Out-Null
        Protect-Directory $Target
        Copy-Item -Path (Join-Path $Source '*') -Destination $Target -Recurse -Force
        Get-ChildItem -LiteralPath $Target -Recurse -File | Unblock-File
    }
    catch {
        Remove-Item -LiteralPath $Target -Recurse -Force -ErrorAction SilentlyContinue
        if ($backup) { Rename-Item -LiteralPath $backup -NewName (Split-Path -Leaf $Target) }
        throw
    }
    if ($backup) { Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue }
}

function Get-ShortcutPath { Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) "$AppName.lnk" }

function New-AppShortcut([string]$Target) {
    $path = Get-ShortcutPath
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($path)
    $shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    # -ExecutionPolicy Bypass ne concerne que ce processus : la strategie du serveur n'est pas modifiee.
    $shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Target "$AppName.ps1")`""
    $shortcut.WorkingDirectory = $env:SystemRoot
    $shortcut.IconLocation = (Join-Path $Target "$AppName.ico") + ',0'
    $shortcut.Description = "$AppName - rapport d'${e1}tat"
    $shortcut.Save()
    if ($ShortcutRunsElevated) {
        # Indicateur "Executer en tant qu'administrateur" (octet 0x15, bit 0x20 du fichier .lnk)
        $bytes = [IO.File]::ReadAllBytes($path)
        $bytes[0x15] = $bytes[0x15] -bor 0x20
        [IO.File]::WriteAllBytes($path, $bytes)
    }
    Write-Step "Raccourci cr${e1}${e1} : $path"
}

function ConvertTo-SafeServerList([string[]]$Lines) {
    <#
        Ancien format Linux : "utilisateur@serveur port motDePasse". Seuls "utilisateur@serveur" et le
        port (numerique) sont conserves ; tout autre element (mot de passe) est retire et compte.
    #>
    $removed = 0
    $result = foreach ($line in $Lines) {
        $trim = $line.Trim()
        if (-not $trim -or $trim.StartsWith('#') -or -not $trim.Contains('@')) { $line; continue }
        $tokens = @($trim -split '\s+')
        $kept = @($tokens[0])
        if ($tokens.Count -ge 2 -and $tokens[1] -match '^\d{1,5}$') { $kept += $tokens[1] }
        if ($tokens.Count -gt $kept.Count) { $removed++ }
        $kept -join ' '
    }
    [pscustomobject]@{ Lines = @($result); Removed = $removed }
}

function Initialize-Config([string]$ExampleDir) {
    <# Dossier de la liste protege (Administrateurs : modification ; Utilisateurs : lecture). #>
    $untrusted = $false
    if (Test-Path -LiteralPath $ConfigDir) {
        # Dossier deja present mais cree par un autre compte : sa liste n'est pas reprise telle quelle.
        $untrusted = -not ((Test-TrustedOwner $ConfigDir) -and (-not (Test-Path -LiteralPath $ConfigFile) -or (Test-TrustedOwner $ConfigFile)))
    }
    else {
        New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null
    }
    Protect-Directory $ConfigDir

    if ($untrusted -and (Test-Path -LiteralPath $ConfigFile)) {
        $aside = "$ConfigFile.a-verifier-" + (Get-Date -Format 'yyyyMMddHHmmss')
        Move-Item -LiteralPath $ConfigFile -Destination $aside
        Write-Host "   $ConfigDir existait sans appartenir aux Administrateurs : sa liste a ${e1}t${e1} mise de c${o3}t${e1}" -ForegroundColor Yellow
        Write-Host "   ($aside). V${e1}rifiez-la avant de la r${e1}utiliser." -ForegroundColor Yellow
    }

    if (Test-Path -LiteralPath $ConfigFile) {
        Write-Step "Liste des serveurs conserv${e1}e : $ConfigFile"
    }
    elseif (Test-Path -LiteralPath $LegacyConfig) {
        $converted = ConvertTo-SafeServerList ([IO.File]::ReadAllLines($LegacyConfig))
        $header = @(
            "# Liste reprise de $LegacyConfig le $(Get-Date -Format 'dd/MM/yyyy')",
            "# Format : voir ListMonDrive.example.txt dans le dossier d'installation de $AppName",
            ''
        )
        [IO.File]::WriteAllLines($ConfigFile, [string[]]($header + $converted.Lines), (New-Object Text.UTF8Encoding $true))
        Write-Step "Liste des serveurs reprise : $LegacyConfig -> $ConfigFile"
        if ($converted.Removed -gt 0) {
            Write-Host ("   {0} mot(s) de passe retir{1}(s). Ils {2}taient stock{1}s en clair et lisibles par tous les utilisateurs :" -f
                $converted.Removed, $e1, $e1) -ForegroundColor Yellow
            Write-Host "   changez-les, puis configurez une cl${e1} SSH pour $AppName (voir README)." -ForegroundColor Yellow
        }
        Remove-Item -LiteralPath $LegacyConfig -Force
        Write-Step "Ancienne liste supprim${e1}e : $LegacyConfig"
    }
    else {
        Copy-Item -LiteralPath (Join-Path $ExampleDir 'ListMonDrive.example.txt') -Destination $ConfigFile
        Write-Step "Liste des serveurs cr${e1}${e1}e : $ConfigFile (modifier avec : $AppName.ps1 -EditConfig)"
    }
    # Le fichier reprend les droits du dossier protege et appartient aux Administrateurs.
    Invoke-Icacls $ConfigFile /reset /Q
    Invoke-Icacls $ConfigFile /setowner '*S-1-5-32-544' /Q
}

function Remove-Legacy {
    foreach ($name in 'tiny', 'plink') {
        Get-Process -Name $name -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -and $_.Path.StartsWith($LegacyDir, [StringComparison]::OrdinalIgnoreCase) } |
            Stop-Process -Force -ErrorAction SilentlyContinue
    }
    $items = @(
        $LegacyDir,
        (Join-Path ([Environment]::GetFolderPath('Desktop')) "$AppName.exe"),
        (Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) "$AppName.exe"),
        (Join-Path $env:SystemRoot "Temp\$AppName-Update.exe")
    )
    foreach ($item in $items) {
        if (-not (Test-Path -LiteralPath $item)) { continue }
        try {
            Remove-Item -LiteralPath $item -Recurse -Force
            Write-Step "Ancienne version supprim${e1}e : $item"
        }
        catch {
            Write-Host "   (impossible de supprimer $item pour l'instant : $($_.Exception.Message))" -ForegroundColor DarkGray
        }
    }
}

function Invoke-Elevated {
    <# Relance l'installateur avec elevation UAC. #>
    $installer = $PSCommandPath
    $isSelf = $installer -and ([IO.Path]::GetFileName($installer) -eq 'install.ps1') -and (Test-Path -LiteralPath $installer)
    if (-not $isSelf) {
        # Execution via Invoke-Expression (migration depuis la v1) : on recupere l'installateur de la release.
        $release = Get-Release
        $temp = New-TempDirectory
        $installer = Join-Path $temp 'install.ps1'
        Save-VerifiedAsset -Release $release -Name 'install.ps1' -Path $installer
    }
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$installer`"", '-Version', $Version, '-PauseAtEnd')
    if ($Uninstall) { $arguments += '-Uninstall' }
    if ($NoShortcut) { $arguments += '-NoShortcut' }
    if ($InstallDir) { $arguments += @('-InstallDir', "`"$InstallDir`"") }
    if ($PackagePath) { $arguments += @('-PackagePath', "`"$PackagePath`"", '-Sha256', $Sha256) }
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $process = Start-Process -FilePath $powershell -ArgumentList ($arguments -join ' ') -Verb RunAs -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "L'installation a ${e1}chou${e1} (code $($process.ExitCode))." }
}

# ---------------------------------------------------------------------------------------------

Write-Host ''
Write-Host " $AppName - installation" -ForegroundColor Cyan
Write-Host ''

if ($PackagePath -and $Sha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "-PackagePath exige -Sha256 (empreinte de 64 caract${e2}res hexad${e1}cimaux, voir $AppName.zip.sha256)."
}

if (-not (Test-IsAdministrator)) {
    Write-Step "Droits administrateur requis : demande d'${e1}l${e1}vation (UAC)..."
    Invoke-Elevated
    Write-LegacyNotice
    return
}

$target = if ($InstallDir) { $InstallDir } else { Join-Path (Get-ProgramFilesDir) $AppName }
$temp = New-TempDirectory
try {
    if ($Uninstall) {
        if (Test-Path -LiteralPath $target) {
            Assert-AppDirectory $target
            Remove-Item -LiteralPath $target -Recurse -Force
            Write-Step "Supprim${e1} : $target"
        }
        $shortcut = Get-ShortcutPath
        if (Test-Path -LiteralPath $shortcut) { Remove-Item -LiteralPath $shortcut -Force; Write-Step "Supprim${e1} : $shortcut" }
        Remove-Legacy
        Write-Host ''
        Write-Host " $AppName est d${e1}sinstall${e1}. Conserv${e1}s : la liste $ConfigFile et les rapports de %LOCALAPPDATA%\$AppName." -ForegroundColor Green
        return
    }

    $zip = Join-Path $temp "$AppName.zip"
    if ($PackagePath) {
        Write-Step "Paquet local : $PackagePath"
        Copy-Item -LiteralPath $PackagePath -Destination $zip
        Assert-FileHash -Path $zip -Expected @($Sha256 | Where-Object { $_ }) -Name "$AppName.zip"
    }
    else {
        $release = Get-Release
        Write-Step "T${e1}l${e1}chargement de $AppName $($release.tag_name)..."
        Save-VerifiedAsset -Release $release -Name "$AppName.zip" -Path $zip
    }

    Write-Step "Extraction et contr${o3}le du paquet..."
    $staging = Join-Path $temp 'staging'
    Expand-Archive -LiteralPath $zip -DestinationPath $staging
    $source = Resolve-PackageRoot $staging
    Test-PackageContent $source

    Write-Step "Installation dans $target..."
    Install-Directory -Source $source -Target $target

    Initialize-Config $target
    if (-not $NoShortcut) { New-AppShortcut $target }
    Remove-Legacy

    $installed = (Get-Content -LiteralPath (Join-Path $target 'VERSION') -TotalCount 1).Trim()
    Write-Host ''
    Write-Host " $AppName v$installed install${e1} avec succ${e2}s." -ForegroundColor Green
    Write-Host " Lancer : raccourci $AppName du Bureau, ou $target\$AppName.ps1" -ForegroundColor Green
    Write-LegacyNotice
}
catch {
    Write-Host ''
    Write-Host " $([char]0xC9)chec : $($_.Exception.Message)" -ForegroundColor Red
    throw
}
finally {
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    if ($PauseAtEnd) { [void](Read-Host (' Appuyez sur Entr{0}e pour fermer' -f $e1)) }
}
