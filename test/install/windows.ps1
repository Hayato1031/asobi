# powershell -File windows.ps1 DIR: follows the Windows steps as a newcomer does, on a GitHub machine
# only. Each "new window" is a new PowerShell with the PATH that Windows gives it, without the
# Ruby that GitHub put there. The flags after winget's commands answer its questions with yes.
param([string]$dir)
$ErrorActionPreference = "Stop"
if (-not $env:GITHUB_ACTIONS) { Write-Output "only for GitHub's machines: this installs things"; exit 1 }
$dir = (Resolve-Path $dir).Path

function Window([string]$command) {
  $both = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
  $env:Path = ($both.Split(";") | Where-Object { $_ -and $_ -notmatch "hostedtoolcache.*Ruby" }) -join ";"
  $ErrorActionPreference = "Continue"
  & powershell -NoProfile -Command "$command; exit `$LASTEXITCODE" 2>&1 | ForEach-Object { "$_" } | Tee-Object -Variable said | Out-Host
  $script:code = $LASTEXITCODE
  $script:said = $said -join "`n"
}
function Step([string]$id, [string]$flags = "") {
  $command = (Get-Content "$dir\$id.txt" -Raw).Trim()
  Write-Output "::group::${id}: $command"
  Window "$command $flags"
  Write-Output "::endgroup::"
}
function Must([string]$what, [bool]$yes) { if ($yes) { Write-Output "ok: $what" } else { Write-Output "::error::not so: $what"; exit 1 } }

$yes = "--accept-source-agreements --accept-package-agreements --disable-interactivity"
Step "check"
Must "ruby is not known at first" ($script:said -match "not recognized")
Step "ruby" $yes
Must "winget installs Ruby" ($script:code -eq 0)
Step "again"
Must "a new window has ruby 4" ($script:said -match "^ruby 4")
Step "asobi"
Must "1 gem installed" ($script:said -match "1 gem installed")
Window "asobi version"
Must "the asobi command is found" ($script:code -eq 0)
Step "sonic_pi" $yes
Must "winget installs Sonic Pi" ($script:code -eq 0)
New-Item -ItemType Directory -Force "$HOME\Desktop" | Out-Null
Copy-Item "$dir\drums.rb" "$HOME\Desktop\"
Window "cd ~/Desktop; ruby '$dir\plays.rb'"
Must "ruby drums.rb plays" ($script:code -eq 0)
