# Looks for a new version on GitHub and downloads it. Dot-sourced by app/Glassy.ps1 after common.ps1.
# Runs on Windows PowerShell 5.1 and PowerShell 7. Keep this file ASCII only.

$script:GitHubApi = 'https://api.github.com'
$script:GitHubWeb = 'https://github.com'

# "v1.2.3" or "1.2.3" -> version, anything else (including pre-releases) -> $null
function ConvertTo-GlassyVersion([string]$Text) {
    if ($Text -notmatch '^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$') { return $null }
    return (New-Object System.Version -ArgumentList ([int]$Matches[1]), ([int]$Matches[2]), ([int]$Matches[3]))
}

function Get-HttpStatus($ErrorRecord) {
    $response = $ErrorRecord.Exception.PSObject.Properties['Response']
    if ($response -and $response.Value) { return [int]$response.Value.StatusCode }
    return 0
}

function Get-LatestRelease([string]$Repository) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    return Invoke-RestMethod -Uri "$GitHubApi/repos/$Repository/releases/latest" -UserAgent 'Glassy' -Headers @{ Accept = 'application/vnd.github+json' } -UseBasicParsing -TimeoutSec 20
}

# State: Current, Available, NoRelease (nothing published, or the repository is private), Limit (too many requests)
# Url and Sha256 are empty if the release cannot be installed from here; then only its web page is offered.
function Find-GlassyUpdate($Info) {
    $result = [pscustomobject]@{ State = 'Current'; Version = $Info.version; Notes = ''; Page = "$GitHubWeb/$($Info.repository)/releases"; Url = ''; Sha256 = '' }
    try { $release = Get-LatestRelease $Info.repository }
    catch {
        switch (Get-HttpStatus $_) {
            404 { $result.State = 'NoRelease'; return $result }
            { $_ -in 403, 429 } { $result.State = 'Limit'; return $result }
        }
        throw
    }
    $new = ConvertTo-GlassyVersion $release.tag_name
    if (-not $new -or $new -le (ConvertTo-GlassyVersion $Info.version)) { return $result }

    $result.State = 'Available'
    $result.Version = $new.ToString()
    $result.Notes = ([string]$release.body).Trim()
    $result.Page = "$GitHubWeb/$($Info.repository)/releases/tag/$($release.tag_name)"
    $expected = "$GitHubWeb/$($Info.repository)/releases/download/$($release.tag_name)/glassy-$new.zip"
    foreach ($asset in @($release.assets)) {
        if (-not $asset -or $asset.browser_download_url -ne $expected) { continue }
        $digest = $asset.PSObject.Properties['digest']
        if ($digest -and "$($digest.Value)" -match '^sha256:([0-9a-f]{64})$') { $result.Url = $expected; $result.Sha256 = $Matches[1] }
    }
    return $result
}

# GitHub's form for a new issue with everything filled in that Glassy knows. Nothing is sent before the user submits it.
# The user folder is taken out because it usually contains a name. Windows opens addresses up to 2083 characters.
function Get-ProblemUrl($Info, [string]$Windows, [string]$Message) {
    if ($env:USERPROFILE) { $Message = $Message -replace [regex]::Escape($env:USERPROFILE), '%USERPROFILE%' }
    do {
        $url = "$GitHubWeb/$($Info.repository)/issues/new?template=problem.yml&version=$($Info.version)&windows=$([Uri]::EscapeDataString($Windows))"
        if ($Message) { $url += "&message=$([Uri]::EscapeDataString($Message))" }
        $Message = $Message.Substring(0, [int][Math]::Floor($Message.Length * 0.9))
    } while ($url.Length -gt 2000)
    return $url
}

function Get-UpdateFile([string]$Url, [string]$Path) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest -Uri $Url -OutFile $Path -UserAgent 'Glassy' -UseBasicParsing -TimeoutSec 300
}

# Downloads and unpacks an update into $Folder (which is replaced). Returns the folder with its install.ps1.
# Nothing from the download runs before its checksum and version are confirmed.
function Save-GlassyUpdate($Update, [string]$Folder) {
    if (Test-Path $Folder) { Remove-Item $Folder -Recurse -Force }
    New-Item -ItemType Directory -Path $Folder -Force | Out-Null
    $zip = Join-Path $Folder 'glassy.zip'
    Get-UpdateFile $Update.Url $zip
    if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $Update.Sha256) { throw 'The download is damaged: its checksum does not match the one on GitHub.' }
    $files = Join-Path $Folder 'files'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $files)      # refuses paths that lead out of $files
    foreach ($root in $files, (Join-Path $files 'glassy')) {
        $json = Join-Path $root 'glassy.json'
        if (-not (Test-Path $json) -or -not (Test-Path (Join-Path $root 'install.ps1'))) { continue }
        if ((Read-JsonFile $json).version -ne $Update.Version) { throw 'The download contains a different version than announced.' }
        return $root
    }
    throw 'The download does not contain Glassy.'
}
