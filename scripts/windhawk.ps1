# Installs or removes the Windhawk mods listed in windhawk/mods.json. Must run elevated;
# install.ps1 and uninstall.ps1 take care of that.
param(
    [Parameter(Mandatory = $true)][ValidateSet('Install', 'Remove')][string]$Action,
    [Parameter(Mandatory = $true)][string]$StatePath,
    [string]$LogPath
)

. (Join-Path $PSScriptRoot 'common.ps1')
if ($LogPath) { $env:GLASSY_LOG = $LogPath }      # runs without a window, install.ps1 passes the messages on
$config = Read-JsonFile (Join-Path (Split-Path $PSScriptRoot -Parent) 'windhawk\mods.json')
$appDir = Join-Path $env:ProgramFiles 'Windhawk'
$cli = Join-Path $appDir 'windhawk-cli.exe'

function Invoke-Cli([string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'      # 5.1 turns redirected stderr of a program into a fatal error otherwise
    $raw = & $cli --json --yes @Arguments 2>$null
    $ErrorActionPreference = 'Stop'
    $reply = $null
    try { $reply = ($raw -join "`n") | ConvertFrom-Json } catch { $reply = $null }
    if ($null -eq $reply) { throw "windhawk-cli $($Arguments -join ' '): no readable answer (exit code $LASTEXITCODE)" }
    if (-not $reply.success) { throw "windhawk-cli $($Arguments -join ' '): $($reply.error.message)" }
    return $reply.data
}

function Write-ModSettings([string]$Id, $Settings) {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("glassy-" + [guid]::NewGuid().ToString('N') + '.json')
    try {
        Write-JsonFile $tmp $Settings
        Invoke-Cli @('mod', 'settings', 'write', $Id, $tmp) | Out-Null
    } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
}

function Install-Windhawk {
    if (Test-Path $cli) { Write-Ok 'Windhawk with command line found'; return $false }
    if (Test-Path (Join-Path $appDir 'windhawk.exe')) {
        throw "Windhawk 1.x is installed. Glassy needs Windhawk 2.0 or later for its command line. Update Windhawk (your mods and settings are kept) and run the installer again: https://github.com/ramensoftware/windhawk/releases"
    }
    Write-Host "  Downloading Windhawk $($config.windhawk.version) ..."
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) ('glassy-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    try {
        $setup = Join-Path $dir 'windhawk_setup.exe'
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $config.windhawk.url -OutFile $setup -UseBasicParsing
        if ((Get-FileHash $setup -Algorithm SHA256).Hash -ne $config.windhawk.sha256) { throw 'The Windhawk download does not match the expected checksum. Nothing was installed.' }
        $p = Start-Process -FilePath $setup -ArgumentList '/S', '/STANDARD' -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "Windhawk setup ended with code $($p.ExitCode)" }
    } finally { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
    for ($i = 0; $i -lt 20 -and -not (Test-Path $cli); $i++) { Start-Sleep -Milliseconds 500 }
    if (-not (Test-Path $cli)) { throw "Windhawk was installed, but $cli is missing." }
    Write-Ok "Windhawk $($config.windhawk.version) installed"
    return $true
}

# Windhawk shows "Mod tasks in progress" when the mods take longer than this many milliseconds to load.
# Returns the value from before, or nothing if this version of Windhawk does not know the setting.
function Set-TaskWindowDelay([int]$Delay) {
    try { return (Invoke-Cli @('app', 'settings', 'set', 'modTasksDialogDelay', "$Delay")).previousValue }
    catch { Write-Verbose "Windhawk task window: $($_.Exception.Message)" }
}

# Runs $Work without that window. Windhawk reads the value when the tasks begin, a moment after the last change.
function Invoke-WithoutTaskWindow([scriptblock]$Work) {
    $before = Set-TaskWindowDelay 600000
    try { return (& $Work) }
    finally {
        if ($null -ne $before) { Start-Sleep -Seconds 5; [void](Set-TaskWindowDelay $before) }
    }
}

function Install-Mods([bool]$FreshApp) {
    $installed = @{}
    foreach ($m in @((Invoke-Cli @('mod', 'list')).mods)) { if ($m) { $installed[$m.id] = $m } }

    # Remember what was there before - once. Running the installer again must not overwrite it.
    if (Test-Path $StatePath) { $state = Read-JsonFile $StatePath }
    else { $state = [pscustomobject]@{ appInstalledByGlassy = $FreshApp; mods = [pscustomobject]@{} } }

    $failed = 0
    foreach ($mod in $config.mods) {
        try {
            if (-not $state.mods.PSObject.Properties[$mod.id]) {
                $before = [pscustomobject]@{ existed = $installed.ContainsKey($mod.id); enabled = $false; settings = $null; includeCustom = @() }
                if ($before.existed) {
                    $before.enabled = [bool]$installed[$mod.id].enabled
                    $before.settings = (Invoke-Cli @('mod', 'settings', 'get', $mod.id)).settings
                    $before.includeCustom = @((Invoke-Cli @('mod', 'config', 'get', $mod.id, 'includeCustom')).value)
                }
                $state.mods | Add-Member -NotePropertyName $mod.id -NotePropertyValue $before
                Write-JsonFile $StatePath $state
            }
            if (-not $installed.ContainsKey($mod.id)) { Invoke-Cli @('mod', 'install', $mod.id, '--disabled') | Out-Null }

            $settings = (Invoke-Cli @('mod', 'settings', 'defaults', $mod.id)).settings
            foreach ($p in $mod.settings.PSObject.Properties) {
                # Mods do not resolve %SystemRoot% themselves.
                $value = if ($p.Value -is [string]) { [Environment]::ExpandEnvironmentVariables($p.Value) } else { $p.Value }
                $settings | Add-Member -NotePropertyName $p.Name -NotePropertyValue $value -Force
            }
            Write-ModSettings $mod.id $settings
            if ($mod.PSObject.Properties['includeCustom']) {
                $own = @($state.mods.PSObject.Properties[$mod.id].Value.includeCustom | Where-Object { $_ })
                $apps = @($own + @($mod.includeCustom) | Select-Object -Unique)
                Invoke-Cli (@('mod', 'config', 'set', $mod.id, 'includeCustom') + $apps) | Out-Null
            }
            Invoke-Cli @('mod', 'enable', $mod.id) | Out-Null
            Write-Ok "$($mod.area)  ($($mod.id))"
        } catch {
            $failed++
            Write-Note "$($mod.id): $($_.Exception.Message)"
        }
    }
    return $failed
}

function Remove-Mods {
    if (-not (Test-Path $StatePath)) { Write-Note 'No Windhawk backup found - nothing to do.'; return 0 }
    if (-not (Test-Path $cli)) { Write-Note 'Windhawk is no longer installed.'; return 0 }
    $state = Read-JsonFile $StatePath
    $failed = 0
    foreach ($p in $state.mods.PSObject.Properties) {
        try {
            if ($p.Value.existed) {
                Write-ModSettings $p.Name $p.Value.settings
                Invoke-Cli (@('mod', 'config', 'set', $p.Name, 'includeCustom') + @($p.Value.includeCustom | Where-Object { $_ })) | Out-Null
                if (-not $p.Value.enabled) { Invoke-Cli @('mod', 'disable', $p.Name) | Out-Null }
                Write-Ok "$($p.Name): previous settings restored"
            } else {
                Invoke-Cli @('mod', 'remove', $p.Name) | Out-Null
                Write-Ok "$($p.Name): removed"
            }
        } catch {
            $failed++
            Write-Note "$($p.Name): $($_.Exception.Message)"
        }
    }
    if ($state.appInstalledByGlassy) { Write-Host '  Windhawk itself stays installed. Remove it under Settings > Apps if you do not need it.' }
    return $failed
}

$code = 0
try {
    Write-Step "Windhawk: $Action"
    if ($Action -eq 'Install') { $fresh = Install-Windhawk; $code = Invoke-WithoutTaskWindow { Install-Mods $fresh } }
    elseif (Test-Path $cli) { $code = Invoke-WithoutTaskWindow { Remove-Mods } }
    else { $code = Remove-Mods }
} catch {
    Write-Note $_.Exception.Message
    $code = 99
}
exit $code
