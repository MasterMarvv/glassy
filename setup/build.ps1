<#
.SYNOPSIS
    Builds glassy-<version>.zip and glassy-<version>-setup.exe from the last commit. Needs git and nothing else that is not part of Windows.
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
Get-Item $zip, $exe | ForEach-Object { Write-Host ('{0}  {1:N0} bytes' -f $_.FullName, $_.Length) }
