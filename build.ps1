# Builds dist\BoardingMusic.exe with the C# compiler that ships with Windows. Installs nothing.
$ErrorActionPreference = 'Stop'
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"; $out = "$PSScriptRoot\dist"
New-Item -ItemType Directory -Force $out | Out-Null
$refs = 'System.dll','System.Core.dll','System.IO.Compression.dll','System.IO.Compression.FileSystem.dll','System.Web.Extensions.dll','System.Xaml.dll','WPF\WindowsBase.dll','WPF\PresentationCore.dll','WPF\PresentationFramework.dll' | % { "/reference:$fw\$_" }
$code = 'App.cs','Player.cs','Library.cs','YouTube.cs','Tests.cs' | % { "$PSScriptRoot\$_" }
& "$fw\csc.exe" /nologo /target:winexe /optimize+ /out:$out\BoardingMusic.exe "/resource:$PSScriptRoot\Main.xaml,Main.xaml" "/win32manifest:$PSScriptRoot\app.manifest" "/win32icon:$PSScriptRoot\app.ico" $refs $code
if ($LASTEXITCODE) { throw 'Build failed.' }
Copy-Item "$PSScriptRoot\airlines.json","$PSScriptRoot\packs.json" $out -Force
Copy-Item "$PSScriptRoot\logos" $out -Recurse -Force
