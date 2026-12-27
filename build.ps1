# Builds dist\BoardingMusic.exe with the C# compiler that ships with Windows. Installs nothing.
$ErrorActionPreference = 'Stop'
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"; $out = "$PSScriptRoot\dist"
New-Item -ItemType Directory -Force $out | Out-Null
$refs = 'System.dll','System.Core.dll','System.Web.Extensions.dll','System.Xaml.dll','WPF\WindowsBase.dll','WPF\PresentationCore.dll','WPF\PresentationFramework.dll' | % { "/reference:$fw\$_" }
$icon = @(); if (Test-Path "$PSScriptRoot\app.ico") { $icon = "/win32icon:$PSScriptRoot\app.ico" }
& "$fw\csc.exe" /nologo /target:winexe /optimize+ /out:$out\BoardingMusic.exe "/resource:$PSScriptRoot\Main.xaml,Main.xaml" "/win32manifest:$PSScriptRoot\app.manifest" $icon $refs "$PSScriptRoot\App.cs" "$PSScriptRoot\Library.cs"
if ($LASTEXITCODE) { throw 'Build failed.' }
