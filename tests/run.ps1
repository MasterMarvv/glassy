# Tests that need neither Windhawk nor Rainmeter. They run on Windows PowerShell 5.1 and PowerShell 7 (any OS):
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'scripts/common.ps1')
$script:failures = 0
function Assert-Equal($Actual, $Expected, [string]$What) {
    if ("$Actual" -ceq "$Expected") { Write-Host "  ok    $What" }
    else { $script:failures++; Write-Host "  FAIL  $What`n        expected: $Expected`n        actual:   $Actual" -ForegroundColor Red }
}

Write-Host 'Syntax and encoding'
foreach ($f in Get-ChildItem $repo -Recurse -Include *.ps1) {
    $errors = $null; $tokens = $null
    [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    Assert-Equal (@($errors).Count) 0 "$($f.Name) parses"
    $bad = @([System.IO.File]::ReadAllBytes($f.FullName) | Where-Object { $_ -gt 127 }).Count
    Assert-Equal $bad 0 "$($f.Name) is ASCII (5.1 would misread anything else)"
}

Write-Host 'Theme conversion'
$base = @'
; Custom theme
[Theme]
DisplayName=My theme
ThemeId={11111111-2222-3333-4444-555555555555}

[Control Panel\Cursors]
Arrow=%SystemRoot%\cursors\mine.cur

[Control Panel\Desktop]
Wallpaper=C:\old.jpg
Wallpaper0=C:\second.jpg
MultimonBackgrounds=1
TileWallpaper=0
WallpaperStyle=2

[Slideshow]
Interval=1800000
ImagesRootPath=C:\pics

[VisualStyles]
Path=%SystemRoot%\resources\themes\Aero\Aero.msstyles
AutoColorization=1
ColorizationColor=0XC40078D7
SystemMode=Light
AppMode=Light

[MasterThemeSelector]
MTSM=RJSPBS
'@
$t = ConvertTo-GlassyTheme $base 'C:\new.jpg' 'Dark' '1F9FB3'
Assert-Equal (Get-IniValue $t 'Theme' 'DisplayName') 'Glassy Dark' 'name'
Assert-Equal (Get-IniValue $t 'Theme' 'ThemeId') '' 'theme id dropped'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'Wallpaper') 'C:\new.jpg' 'wallpaper'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'Wallpaper0') '' 'per-monitor wallpaper dropped'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'MultimonBackgrounds') '0' 'one wallpaper for all monitors'
Assert-Equal (Get-IniValue $t 'Control Panel\Desktop' 'WallpaperStyle') '10' 'wallpaper fills the screen'
Assert-Equal ($t -match 'Slideshow|ImagesRootPath') 'False' 'slideshow dropped'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'ColorizationColor') '0XC41F9FB3' 'accent colour'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'AutoColorization') '0' 'accent is not taken from the wallpaper'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'SystemMode') 'Dark' 'system mode'
Assert-Equal (Get-IniValue $t 'VisualStyles' 'AppMode') 'Dark' 'app mode'
Assert-Equal (Get-IniValue $t 'Control Panel\Cursors' 'Arrow') '%SystemRoot%\cursors\mine.cur' 'cursors kept'
Assert-Equal (Get-IniValue $t 'MasterThemeSelector' 'MTSM') 'RJSPBS' 'theme marker kept'
Assert-Equal (ConvertTo-GlassyTheme $t 'C:\new.jpg' 'Dark' '1F9FB3') $t 'converting twice changes nothing'
$min = ConvertTo-GlassyTheme "[Theme]`r`n" 'C:\n.jpg' 'Light' '007E94'
Assert-Equal (Get-IniValue $min 'VisualStyles' 'AppMode') 'Light' 'missing sections are added'

Write-Host 'Applying without Settings'
$look = Get-ThemeLook $t
Assert-Equal "$($look.AppMode) $($look.SystemMode) $($look.Accent) $($look.AutoAccent) $($look.Wallpaper) $($look.Position) $($look.Managed)" 'Dark Dark 1F9FB3 False C:\new.jpg 4 False' 'look of the Glassy theme'
$look = Get-ThemeLook $base
Assert-Equal "$($look.Accent) $($look.AutoAccent) $($look.Position) $($look.Managed)" '0078D7 True 2 True' 'look of a slideshow theme'
Assert-Equal (Get-WallpaperPosition '0' '1') 1 'tiled wallpaper'
$palette = Get-AccentPalette '1F9FB3'
Assert-Equal $palette.Count 32 'palette size'
Assert-Equal ($palette[12..15] -join ' ') '31 159 179 0' 'palette contains the accent colour'
Assert-Equal (ConvertTo-Dword 'FFB39F1F') -5005537 'DWORD above 0x7FFFFFFF'
$opens = @(Get-ChildItem $repo -Recurse -Include *.ps1 -Exclude run.ps1 | Select-String 'Start-Process.*(\.theme|\$theme|previousTheme)|ms-settings:|control\.exe|\.cpl|explorer\.exe|Shell\.Application')
Assert-Equal $opens.Count 0 'nothing opens Settings, Control Panel or Explorer windows'

Write-Host 'Updates from GitHub'
. (Join-Path $repo 'scripts/update.ps1')
foreach ($pair in @('v1.10.0', '1.10.0'), @('1.2.3', '1.2.3'), @('v2.0.0-beta.1', ''), @('latest', ''), @('v1.2', '')) { Assert-Equal (ConvertTo-GlassyVersion $pair[0]) $pair[1] "version '$($pair[0])'" }
$info = [pscustomobject]@{ version = '1.9.0'; repository = 'someone/glassy' }
$zipHash = 'a' * 64
function New-TestRelease([string]$Tag, [string]$Name, $Digest, [string]$Repository = 'someone/glassy') {
    $asset = [pscustomobject]@{ browser_download_url = "https://github.com/$Repository/releases/download/$Tag/$Name" }
    if ($Digest) { $asset | Add-Member -NotePropertyName digest -NotePropertyValue $Digest }
    return [pscustomobject]@{ tag_name = $Tag; body = " Notes`r`n"; assets = @($asset) }
}
function Get-LatestRelease([string]$Repository) { return $script:release }
function Test-Release($Release) { $script:release = $Release; $r = Find-GlassyUpdate $info; return "$($r.State) $($r.Version) $([bool]$r.Url)" }
Assert-Equal (Test-Release (New-TestRelease 'v1.10.0' 'glassy-1.10.0.zip' "sha256:$zipHash")) 'Available 1.10.0 True' '1.10.0 is newer than 1.9.0'
Assert-Equal (Test-Release (New-TestRelease 'v1.9.0' 'glassy-1.9.0.zip' "sha256:$zipHash")) 'Current 1.9.0 False' 'same version'
Assert-Equal (Test-Release (New-TestRelease 'v1.8.9' 'glassy-1.8.9.zip' "sha256:$zipHash")) 'Current 1.9.0 False' 'never goes back to an older version'
Assert-Equal (Test-Release (New-TestRelease 'v2.0.0' 'glassy-2.0.0.zip' $null)) 'Available 2.0.0 False' 'no checksum: only the web page is offered'
Assert-Equal (Test-Release (New-TestRelease 'v2.0.0' 'other.zip' "sha256:$zipHash")) 'Available 2.0.0 False' 'no matching file: only the web page is offered'
Assert-Equal (Test-Release (New-TestRelease 'v2.0.0' 'glassy-2.0.0.zip' "sha256:$zipHash" 'evil/glassy')) 'Available 2.0.0 False' 'file from another repository is ignored'
Assert-Equal (Test-Release ([pscustomobject]@{ tag_name = 'v2.0.0'; body = $null; assets = @() })) 'Available 2.0.0 False' 'release without files and notes'

$profileFolder = $env:USERPROFILE
$env:USERPROFILE = 'C:\Users\Someone'
$url = Get-ProblemUrl $info '25H2 (26300.1)' "Not found & gone: 'c:\users\someone\a.txt'"
# PowerShell 5.1 leaves these three as they are, which is just as valid.
$url = $url.Replace('(', '%28').Replace(')', '%29').Replace("'", '%27')
Assert-Equal $url 'https://github.com/someone/glassy/issues/new?template=problem.yml&version=1.9.0&windows=25H2%20%2826300.1%29&message=Not%20found%20%26%20gone%3A%20%27%25USERPROFILE%25%5Ca.txt%27' 'report without the user folder'
$long = Get-ProblemUrl $info '25H2' (([string][char]0xE4) * 5000)
Assert-Equal ($long.Length -le 2000 -and $long.Length -gt 1500) 'True' 'long messages are cut'
Assert-Equal ((Get-ProblemUrl $info '25H2' '') -match 'message') 'False' 'report without a message'
$env:USERPROFILE = $profileFolder
$form = Join-Path $repo '.github/ISSUE_TEMPLATE/problem.yml'
if (Test-Path $form) {      # not part of the download
    $fields = @([regex]::Matches([System.IO.File]::ReadAllText($form), '(?m)^\s+id: (\w+)') | ForEach-Object { $_.Groups[1].Value })
    foreach ($field in 'version', 'windows', 'message') { Assert-Equal ($fields -contains $field) 'True' "the form on GitHub has the field $field" }
}

$work = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$package = Join-Path $work 'package'
Copy-GlassyApp $repo (Join-Path $package 'glassy')
Compress-Archive -Path (Join-Path $package 'glassy') -DestinationPath (Join-Path $work 'release.zip')
function Get-UpdateFile([string]$Url, [string]$Path) { Copy-Item (Join-Path $work 'release.zip') $Path }
function Test-Download([string]$Version, [string]$Hash) {
    try { return (Split-Path (Save-GlassyUpdate ([pscustomobject]@{ Version = $Version; Url = 'x'; Sha256 = $Hash }) (Join-Path $work 'update')) -Leaf) } catch { return $_.Exception.Message }
}
$own = (Read-JsonFile (Join-Path $repo 'glassy.json')).version
$hash = (Get-FileHash (Join-Path $work 'release.zip') -Algorithm SHA256).Hash.ToLower()
Assert-Equal (Test-Download $own $hash) 'glassy' 'download is unpacked'
Assert-Equal ((Test-Download $own $zipHash) -match 'checksum') 'True' 'damaged download is refused'
Assert-Equal (Test-Path (Join-Path $work 'update/files')) 'False' 'and not even unpacked'
Assert-Equal ((Test-Download '99.0.0' $hash) -match 'different version') 'True' 'wrong version is refused'
$old = Join-Path $package 'glassy/scripts/old.ps1'; Set-Content $old 'x'
Copy-GlassyApp $repo (Join-Path $package 'glassy')
Assert-Equal (Test-Path $old) 'False' 'files of the old version are dropped'
foreach ($f in 'app/Glassy.ps1', 'app/window.xaml', 'app/strings.json', 'app/glassy.ico', 'scripts/windhawk.ps1', 'scripts/taskbar-edge.cs', 'uninstall.ps1', 'wallpaper/glassy-dark.jpg') { Assert-Equal (Test-Path (Join-Path $package "glassy/$f")) 'True' "app folder has $f" }
Remove-Item $work -Recurse -Force

if ($env:OS -eq 'Windows_NT') {
    Write-Host 'Taskbar edge'
    $RunKey = "HKCU:\Software\GlassyTest-$([guid]::NewGuid().ToString('N'))"      # not the real autostart
    $exe = Join-Path ([System.IO.Path]::GetTempPath()) "$([guid]::NewGuid().ToString('N'))\GlassyTaskbarEdge.exe"
    function Get-EdgeCount { return @(Get-Process GlassyTaskbarEdge -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }).Count }
    if (Get-Process GlassyTaskbarEdge -ErrorAction SilentlyContinue) { Write-Host '  skipped, Glassy is running on this PC' }
    else {
        # The next step has to wait until the program is up, otherwise the later start wins and never ends.
        function Wait-Edge {
            for ($i = 0; $i -lt 100; $i++) {
                $up = $null
                if ([System.Threading.EventWaitHandle]::TryOpenExisting('Local\GlassyTaskbarEdgeStop', [ref]$up)) { $up.Dispose(); return }
                Start-Sleep -Milliseconds 100
            }
            throw 'The taskbar helper did not start.'
        }
        Install-TaskbarEdge $repo $exe
        Wait-Edge
        Install-TaskbarEdge $repo $exe
        Wait-Edge
        $second = Start-Process $exe -PassThru
        Assert-Equal ($second.WaitForExit(10000)) 'True' 'a second start ends by itself'
        Start-Sleep -Seconds 1
        Assert-Equal (Get-EdgeCount) 1 'compiles, replaces itself and runs once'
        Assert-Equal (Get-ItemProperty $RunKey).GlassyTaskbarEdge "`"$exe`"" 'starts with Windows'
        Remove-TaskbarEdge $exe
        Assert-Equal "$(Get-EdgeCount) $(Test-Path $exe) $(@((Get-Item $RunKey).Property).Count)" '0 False 0' 'is removed without a trace'
    }
    Remove-Item $RunKey -Recurse -ErrorAction SilentlyContinue
}

if ($env:OS -eq 'Windows_NT') {
    Write-Host 'Administrator part'
    . (Join-Path $PSScriptRoot 'window-watch.ps1')
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $work 'scripts') | Out-Null
    Copy-Item (Join-Path $repo 'scripts\common.ps1') (Join-Path $work 'scripts')
    # Stands in for the real one and starts a console program, as that does.
    Set-Content (Join-Path $work 'scripts\windhawk.ps1') @'
param([string]$Action, [string]$LogPath)
. (Join-Path $PSScriptRoot 'common.ps1')
$env:GLASSY_LOG = $LogPath
Write-Step "Windhawk: $Action"
Write-Note 'a | problem'
& "$env:SystemRoot\System32\ping.exe" -n 3 127.0.0.1 | Out-Null
exit 7
'@
    if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Start-WindowWatch
        Start-Process "$env:SystemRoot\System32\ping.exe" -ArgumentList '-n', '3', '127.0.0.1' -Wait
        Assert-Equal @(Select-Console ([GlassyTest.WindowWatch]::Stop())).Count 1 'the test notices a console window'
        Start-InstallLog (Join-Path $work 'install.log') 'Test'
        Start-WindowWatch
        Assert-Equal (Invoke-WindhawkScript $work @('-Action', 'Install')) 7 'exit code is passed on'
        Assert-NoConsole 'no console or Windhawk window'
        $InstallLog = $null
        $log = Get-Content (Join-Path $work 'install.log')
        Assert-Equal (@($log | ForEach-Object { $_.Substring(21) }) -join ';') 'start Test;step  Windhawk: Install;note  a | problem' 'and its messages are in the log'
    } else { Write-Host '  skipped, needs administrator rights' }
    Remove-Item $work -Recurse -Force
}

Write-Host 'App texts'
$strings = Read-JsonFile (Join-Path $repo 'app/strings.json')
$app = [System.IO.File]::ReadAllText((Join-Path $repo 'app/Glassy.ps1'))
$used = @([regex]::Matches($app, "Strings\.(\w+)|Get-Text '(\w+)'") | ForEach-Object { $_.Groups[1].Value + $_.Groups[2].Value } | Select-Object -Unique)
foreach ($language in 'en', 'de') {
    $have = @($strings.$language.PSObject.Properties.Name)
    Assert-Equal (@($used | Where-Object { $have -notcontains $_ }) -join ',') '' "$language has every text the app uses"
    Assert-Equal (@($have | Where-Object { $used -notcontains $_ }) -join ',') '' "$language has no unused texts"
    Assert-Equal (@($strings.$language.steps.PSObject.Properties.Name) -join ',') (@($strings.en.steps.PSObject.Properties.Name) -join ',') "$language names the same steps"
}
$steps = @(Get-ChildItem $repo -Recurse -Include install.ps1, uninstall.ps1, windhawk.ps1 | Select-String "Write-Step ['""]([^'""]+)" | ForEach-Object { $_.Matches[0].Groups[1].Value })
$prefixes = @($strings.en.steps.PSObject.Properties.Name)
Assert-Equal (@($steps | Where-Object { $s = $_; -not @($prefixes | Where-Object { $s.StartsWith($_) }) }) -join ',') '' 'every installer step has a text'
Assert-Equal (@($steps | Where-Object { $s = $_; @($prefixes | Where-Object { $s.StartsWith($_) }).Count -gt 1 }) -join ',') '' 'and only one that fits'
$xaml = [xml][System.IO.File]::ReadAllText((Join-Path $repo 'app/window.xaml'))
$names = @($xaml.SelectNodes('//*[@*[local-name()="Name"]]') | ForEach-Object { $_.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml') })
$wanted = @([regex]::Matches($app, '\$Ui\.(\w+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
Assert-Equal (@($wanted | Where-Object { $names -notcontains $_ -or $app -notmatch "'$_'" }) -join ',') '' 'the window has every element the app uses'

Write-Host 'File encoding'
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$umlaut = 'Wallpaper=C:\Users\J' + [char]0xFC + 'rgen\a.jpg'
foreach ($text in 'Wallpaper=C:\a.jpg', $umlaut) { Write-IniFile $tmp $text; Assert-Equal (Read-IniFile $tmp) $text "round trip ($($text.Length) characters)" }
Remove-Item $tmp

Write-Host 'Data files'
$notes = [System.IO.File]::ReadAllText((Join-Path $repo 'CHANGELOG.md'))
Assert-Equal ($notes -match "(?m)^## $([regex]::Escape($own))\r?$") 'True' "the changelog has a section for $own"
$mods = Read-JsonFile (Join-Path $repo 'windhawk/mods.json')
Assert-Equal (@($mods.mods | Select-Object -ExpandProperty id -Unique).Count) (@($mods.mods).Count) 'mod ids are unique'
foreach ($mod in $mods.mods) {
    # Windhawk stops reading at the first gap, so everything after it would be ignored without a message.
    $keys = @($mod.settings.PSObject.Properties.Name)
    $gaps = @($keys | Where-Object { $_ -match '^(.*)\[(\d+)\]([^\[\]]*)$' -and [int]$Matches[2] -gt 0 -and $keys -notcontains "$($Matches[1])[$([int]$Matches[2] - 1)]$($Matches[3])" })
    Assert-Equal ($gaps -join ',') '' "$($mod.id): lists have no gaps"
    $noStyles = @($keys | Where-Object { $_ -match '^(controlStyles\[\d+\])\.target$' -and $keys -notcontains "$($Matches[1]).styles[0]" })
    Assert-Equal ($noStyles -join ',') '' "$($mod.id): every target has a style"
}
$rules = ($mods.mods | Where-Object { $_.id -eq 'translucent-windows' }).settings
Assert-Equal "$($rules.'RenderingMod.ThemeBackground') $($rules.'BackgroundEffects.type')" '0 none' 'other programs keep the normal system colours'
# The first rule that fits wins, so the exceptions have to come before the Windows folder.
$targets = @($rules.PSObject.Properties | Where-Object { $_.Name -like 'RuledPrograms*.target' } | ForEach-Object { $_.Value })
Assert-Equal $targets[-1] '%SystemRoot%' 'the rule for the Windows folder comes last'
Assert-Equal $rules."RuledPrograms[$($targets.Count - 1)].RenderingMod.ThemeBackground" '1' 'and switches the effect on'
foreach ($exe in 'msiexec.exe', 'msedgewebview2.exe') {
    Assert-Equal $rules."RuledPrograms[$([array]::IndexOf($targets, $exe))].RenderingMod.ThemeBackground" '0' "$exe keeps the normal system colours"
}
Assert-Equal ($mods.windhawk.sha256 -match '^[0-9a-f]{64}$') 'True' 'checksum format'
$term = Read-JsonFile (Join-Path $repo 'terminal/glassy.json')
$names = @($term.schemes | ForEach-Object { $_.name })
foreach ($p in $term.profiles) { foreach ($n in $p.colorScheme.dark, $p.colorScheme.light) { if ($names -notcontains $n) { Assert-Equal $n 'a defined scheme' 'terminal profile' } } }
$need = 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white', 'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan', 'brightWhite'
foreach ($s in $term.schemes) { Assert-Equal (@($need | Where-Object { -not $s.PSObject.Properties[$_] }).Count) 0 "$($s.name) has all 16 colours" }

Write-Host ''
if ($script:failures) { Write-Host "$($script:failures) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All passed' -ForegroundColor Green
