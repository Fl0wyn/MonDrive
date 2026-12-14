#Requires -Version 5.1
<#
    Fonctions communes à MonIT et MonDrive.
    Ce fichier est identique dans les deux dépôts : le modifier dans les deux.

    Compatible Windows PowerShell 5.1 (Windows Server 2016+) et PowerShell 7.
#>
Set-StrictMode -Version Latest

#region Utilitaires ------------------------------------------------------------

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal $identity
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-PropValue {
    <# Lit une propriété sans lever d'erreur en mode strict si elle n'existe pas. #>
    param($InputObject, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $InputObject) { return $null }
    $prop = $InputObject.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    $null
}

function ConvertTo-CleanArray {
    <# Renvoie toujours un tableau, sans éléments nuls ni vides (évite le piège @($null)). #>
    param($InputObject)
    , @($InputObject | Where-Object { $null -ne $_ -and "$_" -ne '' })
}

function ConvertTo-IsoDate {
    <# Convertit une date (DateTime, date WMI/DMTF ou texte) en ISO 8601 avec fuseau, ou $null. #>
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [string]) {
        if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
        if ($Value -match '^\d{14}\.\d{6}[+-]\d{3}$') {
            $Value = [Management.ManagementDateTimeConverter]::ToDateTime($Value)
        }
        else {
            $parsed = [datetime]::MinValue
            $ok = [datetime]::TryParse($Value, [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None, [ref]$parsed)
            if (-not $ok) { return $null }
            $Value = $parsed
        }
    }
    if ($Value -isnot [datetime]) { return $null }
    if ($Value.Year -lt 1980) { return $null }
    ([datetimeoffset]$Value).ToString('yyyy-MM-ddTHH:mm:sszzz', [Globalization.CultureInfo]::InvariantCulture)
}

function ConvertTo-CommandLineArgument {
    <# Échappe un argument selon les règles de CommandLineToArgvW (pas d'injection d'arguments). #>
    param([AllowEmptyString()][string]$Value)
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $backslash = [char]92
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('"')
    $pending = 0
    foreach ($c in $Value.ToCharArray()) {
        if ($c -eq $backslash) { $pending++; continue }
        if ($c -eq '"') {
            [void]$sb.Append($backslash, 2 * $pending + 1)
        }
        else {
            [void]$sb.Append($backslash, $pending)
        }
        [void]$sb.Append($c)
        $pending = 0
    }
    [void]$sb.Append($backslash, 2 * $pending)
    [void]$sb.Append('"')
    $sb.ToString()
}

function Invoke-NativeCommand {
    <#
        Exécute un programme externe sans passer par un shell :
        arguments échappés, stdout/stderr capturés séparément, délai maximal garanti.
    #>
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [ValidateRange(1, 3600)][int]$TimeoutSec = 60,
        # Sans capture : pour les programmes qui laissent des processus enfants (navigateurs).
        [switch]$NoCapture
    )
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = (@($ArgumentList) | ForEach-Object { ConvertTo-CommandLineArgument $_ }) -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    if (-not $NoCapture) {
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding $false
        $psi.StandardErrorEncoding = New-Object Text.UTF8Encoding $false
    }

    $process = New-Object Diagnostics.Process
    $process.StartInfo = $psi
    try {
        [void]$process.Start()
        $stdout = $null
        $stderr = $null
        if (-not $NoCapture) {
            $process.StandardInput.Close()
            $stdout = $process.StandardOutput.ReadToEndAsync()
            $stderr = $process.StandardError.ReadToEndAsync()
        }
        if (-not $process.WaitForExit($TimeoutSec * 1000)) {
            try { $process.Kill() } catch { Write-Verbose $_.Exception.Message }
            throw ("Délai dépassé ({0} s) pour {1}" -f $TimeoutSec, [IO.Path]::GetFileName($FilePath))
        }
        if ($NoCapture) {
            return [pscustomobject]@{ ExitCode = $process.ExitCode; StdOut = ''; StdErr = '' }
        }
        $process.WaitForExit()
        [pscustomobject]@{
            ExitCode = $process.ExitCode
            StdOut   = $stdout.Result
            StdErr   = $stderr.Result
        }
    }
    finally {
        $process.Dispose()
    }
}

#endregion

#region Sections du rapport ----------------------------------------------------

function New-Unavailable {
    <# Valeur renvoyée par un collecteur quand la fonctionnalité est absente (ce n'est pas une erreur). #>
    param([string]$Message)
    [pscustomobject]@{ PSTypeName = 'Mon.Unavailable'; Message = $Message }
}

function Invoke-Section {
    <#
        Exécute un collecteur et normalise son résultat :
        { status: ok|unavailable|error, message, data, durationMs }.
        Une erreur dans une section n'interrompt jamais le rapport.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock
    )
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $result = [ordered]@{ status = 'ok'; message = $null; data = $null; durationMs = 0 }
    try {
        $data = & $ScriptBlock
        if ($null -eq $data) {
            $result.status = 'unavailable'
        }
        elseif (@($data.PSObject.TypeNames) -contains 'Mon.Unavailable') {
            $result.status = 'unavailable'
            $result.message = $data.Message
        }
        else {
            $result.data = $data
        }
    }
    catch {
        $result.status = 'error'
        $result.message = $_.Exception.Message
        Write-Verbose ("[{0}] {1}" -f $Name, $_.ScriptStackTrace)
    }
    $result.durationMs = [int]$watch.ElapsedMilliseconds
    [pscustomobject]$result
}

function Invoke-Parallel {
    <#
        Exécute $ScriptBlock (param($Item, $Context)) pour chaque élément dans un pool de runspaces
        (Windows PowerShell 5.1 n'a pas ForEach-Object -Parallel).
        Les fichiers $ImportScript sont chargés dans chaque runspace.
        $OnResult (param($Item, $Output)) est appelé dans le thread principal dès qu'un élément se termine.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$InputObject,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        $Context,
        [string[]]$ImportScript = @(),
        [ValidateRange(1, 64)][int]$ThrottleLimit = 8,
        [scriptblock]$OnResult
    )
    if ($InputObject.Count -eq 0) { return }
    $wrapper = {
        param($Code, $Item, $Context, $Imports)
        Set-StrictMode -Version Latest
        $ErrorActionPreference = 'Stop'
        $ProgressPreference = 'SilentlyContinue'
        foreach ($file in $Imports) { . $file }
        & ([scriptblock]::Create($Code)) $Item $Context
    }
    $pool = [runspacefactory]::CreateRunspacePool(1, $ThrottleLimit)
    $pool.Open()
    $pending = New-Object Collections.Generic.List[object]
    try {
        foreach ($item in $InputObject) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($wrapper.ToString()).
            AddArgument($ScriptBlock.ToString()).AddArgument($item).AddArgument($Context).AddArgument($ImportScript)
            $pending.Add([pscustomobject]@{ Item = $item; PowerShell = $ps; Handle = $ps.BeginInvoke() })
        }
        while ($pending.Count -gt 0) {
            # .ToArray() et non @($pending) : @() sur une List[object] plante sous Windows PowerShell 5.1.
            foreach ($job in $pending.ToArray()) {
                if (-not $job.Handle.IsCompleted) { continue }
                [void]$pending.Remove($job)
                $output = $null
                try {
                    $output = $job.PowerShell.EndInvoke($job.Handle)
                    if ($output.Count -eq 1) { $output = $output[0] }
                    elseif ($output.Count -eq 0) {
                        $reason = if ($job.PowerShell.Streams.Error.Count -gt 0) { [string]$job.PowerShell.Streams.Error[0] } else { 'aucun résultat' }
                        $output = [pscustomobject]@{ PSTypeName = 'Mon.ParallelError'; Message = $reason }
                    }
                }
                catch {
                    $output = [pscustomobject]@{ PSTypeName = 'Mon.ParallelError'; Message = $_.Exception.Message }
                }
                finally {
                    $job.PowerShell.Dispose()
                }
                if ($OnResult) { & $OnResult $job.Item $output } else { $output }
            }
            if ($pending.Count -gt 0) { Start-Sleep -Milliseconds 50 }
        }
    }
    finally {
        foreach ($job in $pending) { try { $job.PowerShell.Stop(); $job.PowerShell.Dispose() } catch { Write-Verbose $_ } }
        $pool.Close()
        $pool.Dispose()
    }
}

#endregion

#region Rapport HTML -----------------------------------------------------------

$script:MonDataTag = '<script type="application/json" id="mon-data">'
$script:MonDataPlaceholder = $script:MonDataTag + '__MON_DATA__</script>'

function ConvertTo-ReportJson {
    <# JSON sûr à insérer dans un bloc <script> : < > & et séparateurs de ligne échappés. #>
    param([Parameter(Mandatory)]$InputObject)
    $json = ConvertTo-Json -InputObject $InputObject -Depth 12 -Compress
    # Windows PowerShell 5.1 échappe déjà < > & ; PowerShell 7 non. Séquences \uXXXX construites
    # par code de caractère pour rester lisibles quel que soit l'outil d'édition.
    foreach ($code in 0x3C, 0x3E, 0x26, 0x2028, 0x2029) {
        $json = $json.Replace([string][char]$code, ([string][char]92) + 'u' + $code.ToString('x4'))
    }
    $json
}

function Write-HtmlReport {
    <# Injecte les données dans le modèle HTML autonome (aucun serveur web nécessaire). #>
    param(
        [Parameter(Mandatory)][string]$TemplatePath,
        [Parameter(Mandatory)]$Data,
        [Parameter(Mandatory)][string]$Path
    )
    $template = [IO.File]::ReadAllText($TemplatePath, [Text.Encoding]::UTF8)
    $first = $template.IndexOf($script:MonDataPlaceholder, [StringComparison]::Ordinal)
    $last = $template.LastIndexOf($script:MonDataPlaceholder, [StringComparison]::Ordinal)
    if ($first -lt 0 -or $first -ne $last) {
        throw "Modèle de rapport invalide (emplacement des données introuvable) : $TemplatePath"
    }
    $json = ConvertTo-ReportJson -InputObject $Data
    $html = $template.Substring(0, $first) + $script:MonDataTag + $json + '</script>' +
    $template.Substring($first + $script:MonDataPlaceholder.Length)

    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory)) {
        $null = New-Item -ItemType Directory -Path $directory -Force
    }
    [IO.File]::WriteAllText($Path, $html, (New-Object Text.UTF8Encoding $false))
}

function Remove-OldReport {
    <# Conserve les N rapports les plus récents d'un dossier. #>
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][string]$Prefix,
        [int]$Keep = 30
    )
    if (-not (Test-Path -LiteralPath $Directory)) { return }
    foreach ($extension in '*.html', '*.pdf') {
        Get-ChildItem -LiteralPath $Directory -File -Filter "$Prefix$extension" |
            Sort-Object LastWriteTime -Descending |
            Select-Object -Skip $Keep |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
}

function Find-ChromiumBrowser {
    $candidates = @(
        (Join-Path ([string]${env:ProgramFiles(x86)}) 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path ([string]$env:ProgramFiles) 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path ([string]$env:ProgramFiles) 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ([string]${env:ProgramFiles(x86)}) 'Google\Chrome\Application\chrome.exe')
    )
    $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

function Export-PdfReport {
    <# Convertit le rapport HTML en PDF avec Edge/Chrome en mode headless (aucune dépendance ajoutée). #>
    param(
        [Parameter(Mandatory)][string]$HtmlPath,
        [Parameter(Mandatory)][string]$PdfPath
    )
    $browser = Find-ChromiumBrowser
    if (-not $browser) { throw 'Microsoft Edge ou Google Chrome introuvable : export PDF impossible.' }
    $profileDir = Join-Path ([IO.Path]::GetTempPath()) ('mon-pdf-' + [guid]::NewGuid().ToString('N'))
    try {
        $arguments = @(
            '--headless', '--disable-gpu', '--no-first-run', '--disable-extensions',
            '--disable-background-networking', '--no-pdf-header-footer',
            "--user-data-dir=$profileDir", "--print-to-pdf=$PdfPath",
            ([uri]$HtmlPath).AbsoluteUri
        )
        $null = Invoke-NativeCommand -FilePath $browser -ArgumentList $arguments -TimeoutSec 120 -NoCapture
    }
    finally {
        Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path -LiteralPath $PdfPath)) { throw "Le PDF n'a pas été généré : $PdfPath" }
}

#endregion

#region Sécurité de l'installation ---------------------------------------------

function Get-InsecureAclFinding {
    <#
        Signale les fichiers/dossiers qu'un compte autre que les Administrateurs, SYSTEM,
        TrustedInstaller ou l'utilisateur courant peut modifier (droit d'écriture, ou propriétaire,
        qui peut toujours changer les droits). Un script modifiable par un autre compte puis exécuté
        par un administrateur est une élévation de privilèges.
        Renvoie un objet { Path; Account } par compte en cause.
    #>
    param([Parameter(Mandatory)][string[]]$Path)
    $trusted = @(
        'S-1-5-32-544'   # Administrateurs
        'S-1-5-18'       # SYSTEM
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464'   # TrustedInstaller
        'S-1-3-4'        # OWNER RIGHTS (le propriétaire est contrôlé à part)
        [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    )
    $rights = [Security.AccessControl.FileSystemRights]
    $writeMask = [int64](
        $rights::WriteData -bor $rights::AppendData -bor $rights::WriteAttributes -bor
        $rights::WriteExtendedAttributes -bor $rights::Delete -bor $rights::ChangePermissions -bor
        $rights::TakeOwnership) -bor 0x40000000 -bor 0x10000000   # + GENERIC_WRITE, GENERIC_ALL

    foreach ($item in $Path) {
        if (-not (Test-Path -LiteralPath $item)) { continue }
        $acl = Get-Acl -LiteralPath $item
        $sids = New-Object Collections.Generic.List[string]
        $owner = try { $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value } catch { $null }
        if ($owner -and $trusted -notcontains $owner) { $sids.Add($owner) }
        foreach ($rule in $acl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -ne 'Allow') { continue }
            if (($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
            if (([int64]$rule.FileSystemRights -band $writeMask) -eq 0) { continue }
            $sid = $rule.IdentityReference.Value
            if ($trusted -contains $sid -or $sids.Contains($sid)) { continue }
            $sids.Add($sid)
        }
        foreach ($sid in $sids) {
            $account = try {
                (New-Object Security.Principal.SecurityIdentifier $sid).Translate([Security.Principal.NTAccount]).Value
            }
            catch { $sid }
            [pscustomobject]@{ Path = $item; Account = $account }
        }
    }
}

function Get-InstallationWarning {
    <# Un seul avertissement (ou $null) si le dossier d'installation ou un de ses fichiers est modifiable par un non-administrateur. #>
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$AppName
    )
    $paths = @($Root) + @(Get-ChildItem -LiteralPath $Root -Recurse -Force | ForEach-Object FullName)
    $findings = @(Get-InsecureAclFinding -Path $paths)
    if ($findings.Count -eq 0) { return $null }
    $items = @($findings | ForEach-Object Path | Select-Object -Unique)
    $accounts = ($findings | ForEach-Object Account | Sort-Object -Unique) -join ' », « '
    ("Installation non protégée : {0} élément(s) de {1} (dont « {2} ») sont modifiables par « {3} ». " +
        "Un autre compte pourrait y placer du code exécuté ensuite avec vos privilèges. " +
        "Réinstallez {4} avec install.ps1 (dossier Program Files protégé).") -f
    $items.Count, $Root, (Split-Path -Leaf $items[0]), $accounts, $AppName
}

#endregion

#region Mises à jour (notification uniquement) ---------------------------------

function ConvertTo-AppVersion {
    param([string]$Value)
    $clean = ($Value -replace '^[vV]', '').Trim()
    $parts = @($clean -split '\.' | Select-Object -First 3)
    while ($parts.Count -lt 3) { $parts += '0' }
    [version]($parts -join '.')
}

function Start-UpdateCheck {
    <# Interroge l'API GitHub en arrière-plan : le rapport n'attend jamais le réseau. #>
    param(
        [Parameter(Mandatory)][string]$Repository,
        [int]$TimeoutSec = 5
    )
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
            param($Repository, $TimeoutSec)
            $ErrorActionPreference = 'Stop'
            $ProgressPreference = 'SilentlyContinue'
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor
            [Net.SecurityProtocolType]::Tls12
            $release = Invoke-RestMethod -UseBasicParsing -TimeoutSec $TimeoutSec `
                -Uri "https://api.github.com/repos/$Repository/releases/latest" `
                -Headers @{ Accept = 'application/vnd.github+json' }
            [pscustomobject]@{ tag = [string]$release.tag_name; url = [string]$release.html_url }
        }).AddArgument($Repository).AddArgument($TimeoutSec)
    [pscustomobject]@{ PowerShell = $ps; Handle = $ps.BeginInvoke() }
}

function Receive-UpdateCheck {
    param($Job, [Parameter(Mandatory)][string]$CurrentVersion, [int]$WaitMs = 2000)
    if ($null -eq $Job) { return $null }
    try {
        if (-not $Job.Handle.AsyncWaitHandle.WaitOne($WaitMs)) { return $null }
        $output = $Job.PowerShell.EndInvoke($Job.Handle)
        $Job.PowerShell.Dispose()
        if ($output.Count -eq 0 -or -not $output[0].tag) { return $null }
        $latest = ConvertTo-AppVersion $output[0].tag
        $current = ConvertTo-AppVersion $CurrentVersion
        [pscustomobject]@{
            current   = $current.ToString()
            latest    = $latest.ToString()
            available = ($latest -gt $current)
            url       = $output[0].url
        }
    }
    catch {
        Write-Verbose "Vérification de mise à jour impossible : $($_.Exception.Message)"
        $null
    }
}

function Start-AppUpdate {
    <#
        Lance l'installateur présent dans le dossier d'installation (protégé en écriture)
        avec élévation UAC. Il télécharge la release GitHub et vérifie son SHA-256.
    #>
    param(
        [Parameter(Mandatory)][string]$InstallerPath,
        [string]$Version = 'latest'
    )
    if (-not (Test-Path -LiteralPath $InstallerPath)) { throw "Installateur introuvable : $InstallerPath" }
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $InstallerPath, '-Version', $Version) |
        ForEach-Object { ConvertTo-CommandLineArgument $_ }
    Start-Process -FilePath $powershell -ArgumentList ($arguments -join ' ') -Verb RunAs -WorkingDirectory $env:SystemRoot
}

#endregion

#region Console ----------------------------------------------------------------

function Write-AppBanner {
    param([string]$Name, [string]$Version, [string]$Subtitle)
    Write-Host ''
    Write-Host "  $Name " -ForegroundColor Cyan -NoNewline
    Write-Host "v$Version" -ForegroundColor DarkGray -NoNewline
    Write-Host "  $Subtitle"
    Write-Host ''
}

function Write-StepStart {
    param([int]$Index, [int]$Total, [string]$Label)
    Write-Host (' [{0,2}/{1}] ' -f $Index, $Total) -ForegroundColor DarkCyan -NoNewline
    Write-Host ($Label.PadRight(32)) -NoNewline
}

function Write-StepEnd {
    param($Result)
    switch ($Result.status) {
        'ok' { Write-Host 'OK' -ForegroundColor Green -NoNewline }
        'unavailable' { Write-Host 'non disponible' -ForegroundColor DarkGray -NoNewline }
        default { Write-Host 'erreur' -ForegroundColor Yellow -NoNewline }
    }
    if ($Result.message) { Write-Host "  $($Result.message)" -ForegroundColor DarkGray } else { Write-Host '' }
}

#endregion
