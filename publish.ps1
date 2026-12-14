#Requires -Version 5.1
<#
.SYNOPSIS
    Publie la release GitHub de la version courante (après build.ps1). Demande confirmation.

.DESCRIPTION
    Publie MonDrive.zip, MonDrive.zip.sha256 et install.ps1 dans la release vX.Y.Z (CLI « gh » requise).
    Les notes de version sont tirées de la section correspondante de CHANGELOG.md.

    Ordre recommandé pour ne pas casser les installations 1.x (qui suivent la branche master) :
      1. build.ps1, puis publish.ps1 (la release v2 doit exister) ;
      2. ensuite seulement, fusionner la branche dans master.
#>
[CmdletBinding()]
param([switch]$Draft)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$AppName = 'MonDrive'
$Repository = 'Fl0wyn/MonDrive'
$root = $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $root 'VERSION') -TotalCount 1).Trim()
$tag = "v$version"
$zip = Join-Path $root "dist\$AppName.zip"
$sum = "$zip.sha256"
$installer = Join-Path $root 'scripts\install.ps1'

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'GitHub CLI (gh) introuvable.' }
foreach ($file in $zip, $sum, $installer) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Fichier manquant : $file (lancer build.ps1)" }
}
$expected = ([IO.File]::ReadAllText($sum) -split '\s+')[0]
$actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
if ($expected -ne $actual) { throw 'MonDrive.zip ne correspond pas à MonDrive.zip.sha256 : relancer build.ps1.' }

# Notes : section « ### [X.Y.Z] » du CHANGELOG jusqu'à la section suivante
$changelog = Get-Content -LiteralPath (Join-Path $root 'CHANGELOG.md') -Encoding UTF8
$start = ($changelog | Select-String -SimpleMatch "### [$version]" | Select-Object -First 1).LineNumber
if (-not $start) { throw "Section [$version] absente de CHANGELOG.md" }
$notes = New-Object Collections.Generic.List[string]
foreach ($line in $changelog[$start..($changelog.Count - 1)]) {
    if ($line -match '^### \[') { break }
    $notes.Add($line)
}
$notesFile = Join-Path ([IO.Path]::GetTempPath()) "$AppName-notes-$version.md"
$notes.Add('')
$notes.Add("SHA-256 de $AppName.zip : ``$actual``")
[IO.File]::WriteAllText($notesFile, ($notes -join "`n"), (New-Object Text.UTF8Encoding $false))

# Le tag est créé sur le commit courant, qui doit être poussé et sans modification locale.
# Sans --target, gh créerait le tag sur la branche par défaut (master), qui peut encore être l'ancienne version.
if (git -C $root status --porcelain) { throw 'Modifications locales non commitées : commiter avant de publier.' }
$commit = (git -C $root rev-parse HEAD).Trim()
if (-not (git -C $root branch -r --contains $commit)) { throw "Le commit $commit n'est pas poussé sur GitHub." }

Write-Host "Release $tag sur $Repository (commit $($commit.Substring(0, 7)))" -ForegroundColor Cyan
Write-Host "SHA-256 : $actual"
$answer = Read-Host 'Publier cette release ? (o/N)'
if ($answer -notmatch '^[oOyY]') { Write-Host 'Annulé.'; return }

$arguments = @('release', 'create', $tag, '--repo', $Repository, '--target', $commit, '--title', "$AppName $tag",
    '--notes-file', $notesFile, $zip, $sum, $installer)
if ($Draft) { $arguments += '--draft' }
& gh @arguments
if ($LASTEXITCODE -ne 0) { throw 'gh release create a échoué.' }
Remove-Item -LiteralPath $notesFile -ErrorAction SilentlyContinue
