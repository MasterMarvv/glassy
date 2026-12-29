<#
.SYNOPSIS
    Builds glassy-<version>.zip, glassy-<version>-setup.exe and glassy-<version>.msi from the last commit.
    ZIP and EXE need git and Windows. The MSI also needs the .NET SDK, which downloads the WiX Toolset from nuget.org.
#>
param([string]$Out = (Join-Path (Split-Path $PSScriptRoot -Parent) 'dist'))

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$version = ([System.IO.File]::ReadAllText((Join-Path $repo 'glassy.json')) | ConvertFrom-Json).version
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
# The app looks for exactly this file name and compares the checksum GitHub calculates for it.
$zip = Join-Path $Out "glassy-$version.zip"
$exe = Join-Path $Out "glassy-$version-setup.exe"

& git -C $repo -c core.autocrlf=false -c core.eol=lf archive --format=zip --prefix=glassy/ "--output=$zip" HEAD
if ($LASTEXITCODE) { throw 'git archive failed' }

$info = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N') + '.cs')
Set-Content $info -Encoding ASCII -Value @"
using System.Reflection;
[assembly: AssemblyTitle("Glassy Setup")]
[assembly: AssemblyProduct("Glassy")]
[assembly: AssemblyCompany("MasterMarvv")]
[assembly: AssemblyVersion("$version.0")]
[assembly: AssemblyInformationalVersion("$version")]
"@
try {
    & "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:anycpu /optimize+ /warnaserror+ `
        "/out:$exe" "/win32icon:$(Join-Path $repo 'app\glassy.ico')" "/resource:$zip,glassy.zip" `
        /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Windows.Forms.dll `
        (Join-Path $PSScriptRoot 'Setup.cs') $info
    if ($LASTEXITCODE) { throw 'csc failed' }
} finally { Remove-Item $info -ErrorAction SilentlyContinue }

$msi = Join-Path $Out "glassy-$version.msi"
$work = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $work)
Push-Location $work      # WiX keeps its extensions in the current folder
try {
    & dotnet tool install wix --version 5.0.2 --tool-path (Join-Path $work 'wix')
    if ($LASTEXITCODE) { throw 'The WiX Toolset could not be installed' }
    $wix = Join-Path $work 'wix\wix.exe'
    & $wix extension add WixToolset.Util.wixext/5.0.2
    if ($LASTEXITCODE) { throw 'wix extension add failed' }
    & $wix build (Join-Path $PSScriptRoot 'Glassy.wxs') -arch x64 -ext WixToolset.Util.wixext -d "Version=$version" -bindpath "files=$work\glassy" -pdbtype none -o $msi
    if ($LASTEXITCODE) { throw 'wix build failed' }
} finally { Pop-Location; Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue }
Get-Item $zip, $exe, $msi | ForEach-Object { Write-Host ('{0}  {1:N0} bytes' -f $_.FullName, $_.Length) }
