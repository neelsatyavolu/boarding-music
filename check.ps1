# Builds, runs the tests on made-up clips (no network, muted, off-screen) and draws the window into shots\.
$ErrorActionPreference = 'Stop'; Set-Location $PSScriptRoot
& .\build.ps1
Remove-Item shots,shots.error.txt,test.txt,test.txt.error.txt -Recurse -Force -ErrorAction SilentlyContinue
foreach ($a in "--test `"$PSScriptRoot\test.txt`"", "--preview `"$PSScriptRoot\shots`"") { $p = Start-Process dist\BoardingMusic.exe $a -PassThru; if (-not $p.WaitForExit(90000)) { $p.Kill(); "timed out: $a" } }
Get-Content test.txt,test.txt.error.txt,shots.error.txt -ErrorAction SilentlyContinue
