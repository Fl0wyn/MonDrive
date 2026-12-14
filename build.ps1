#Requires -Version 5.1
<#
.SYNOPSIS
    Construit le paquet de distribution MonDrive. Ne publie rien (voir publish.ps1).

.DESCRIPTION
    1. npm ci puis npm run build : rapport HTML autonome avec CSP par empreintes.
    2. Assemble dist\package\MonDrive\ et contrôle les scripts (syntaxe, encodage).
    3. Optionnel : signe les scripts (Authenticode) avec -CertificateThumbprint.
    4. Produit dist\MonDrive.zip et dist\MonDrive.zip.sha256.

.PARAMETER CertificateThumbprint
    Empreinte d'un certificat de signature de code (magasin CurrentUser\My ou LocalMachine\My).

.PARAMETER TimestampServer
    Serveur d'horodatage utilisé pour la signature.

.PARAMETER SkipNpm
    Réutilise dist\web\report.template.html déjà construit.
#>
[CmdletBinding()]
param(
    [string]$CertificateThumbprint,
    [string]$TimestampServer = 'http://timestamp.digicert.com',
    [switch]$SkipNpm
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AppName = 'MonDrive'
$root = $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()
$dist = Join-Path $root 'dist'
$package = Join-Path $dist "package\$AppName"

Write-Host "Construction de $AppName v$version" -ForegroundColor Cyan

if (-not $SkipNpm) {
    Push-Location $root
    try {
        npm ci --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw 'npm ci a échoué.' }
        npm run build
        if ($LASTEXITCODE -ne 0) { throw 'npm run build a échoué.' }
    }
    finally { Pop-Location }
}

$template = Join-Path $dist 'web\report.template.html'
if (-not (Test-Path -LiteralPath $template)) { throw "Modèle introuvable : $template" }

if (Test-Path -LiteralPath $package) { Remove-Item -LiteralPath $package -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $package 'lib') -Force | Out-Null

Copy-Item -LiteralPath (Join-Path $root "powershell\$AppName.ps1") -Destination $package
Copy-Item -LiteralPath (Join-Path $root "powershell\$AppName.cmd") -Destination $package
Copy-Item -Path (Join-Path $root 'powershell\lib\*.ps1') -Destination (Join-Path $package 'lib')
Copy-Item -LiteralPath (Join-Path $root 'scripts\install.ps1') -Destination $package
Copy-Item -LiteralPath $template -Destination $package
Copy-Item -LiteralPath (Join-Path $root "assets\$AppName.ico") -Destination $package
Copy-Item -LiteralPath (Join-Path $root 'VERSION') -Destination $package
Copy-Item -LiteralPath (Join-Path $root 'powershell\ListMonDrive.example.txt') -Destination $package
Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination $package

# Contrôles : syntaxe PowerShell et encodage.
#  - install.ps1 : ASCII pur (exécuté via Invoke-Expression par les versions 1.x pour migrer) ;
#  - autres scripts : UTF-8 avec BOM (sinon Windows PowerShell 5.1 lit les accents en ANSI).
foreach ($script in Get-ChildItem -LiteralPath $package -Recurse -File -Filter *.ps1) {
    $bytes = [IO.File]::ReadAllBytes($script.FullName)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if ($script.Name -eq 'install.ps1') {
        if (@($bytes | Where-Object { $_ -gt 0x7F }).Count -gt 0) { throw 'install.ps1 doit rester en ASCII pur.' }
    }
    elseif (-not $hasBom) {
        throw "BOM UTF-8 manquant : $($script.Name)"
    }
    $errors = $null
    [void][Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$null, [ref]$errors)
    if ($errors) { throw "Erreur de syntaxe dans $($script.Name) : $($errors[0])" }
}

if ($CertificateThumbprint) {
    $certificate = Get-ChildItem -Path Cert:\CurrentUser\My, Cert:\LocalMachine\My -CodeSigningCert |
        Where-Object { $_.Thumbprint -eq $CertificateThumbprint } | Select-Object -First 1
    if (-not $certificate) { throw "Certificat de signature introuvable : $CertificateThumbprint" }
    foreach ($script in Get-ChildItem -LiteralPath $package -Recurse -File -Filter *.ps1) {
        $signature = Set-AuthenticodeSignature -FilePath $script.FullName -Certificate $certificate `
            -TimestampServer $TimestampServer -HashAlgorithm SHA256
        if ($signature.Status -ne 'Valid') { throw "Signature invalide pour $($script.Name) : $($signature.StatusMessage)" }
    }
    Write-Host "Scripts signés avec $($certificate.Subject)"
}

$zip = Join-Path $dist "$AppName.zip"
Remove-Item -LiteralPath $zip, "$zip.sha256" -ErrorAction SilentlyContinue
Compress-Archive -LiteralPath $package -DestinationPath $zip
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$zip.sha256", "$hash  $AppName.zip`n", (New-Object Text.UTF8Encoding $false))

Write-Host ''
Write-Host "Paquet  : $zip" -ForegroundColor Green
Write-Host "SHA-256 : $hash" -ForegroundColor Green
