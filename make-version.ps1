# Writes version.txt next to WrenchMacros.exe: line 1 = AppVersion from WrenchLauncher.ahk, line 2 = SHA-256 of the exe.
$src = Get-Content -Raw -Path "$PSScriptRoot\WrenchLauncher.ahk"
if ($src -notmatch '(?m)^AppVersion\s*:=\s*"([^"]+)"') { throw "AppVersion not found in WrenchLauncher.ahk" }
$ver = $Matches[1]
$hash = (Get-FileHash -Path "$PSScriptRoot\WrenchMacros.exe" -Algorithm SHA256).Hash.ToLower()
[IO.File]::WriteAllText("$PSScriptRoot\version.txt", "$ver`n$hash", (New-Object Text.UTF8Encoding($false)))
Write-Host "version.txt: $ver  $hash"
