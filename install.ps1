# SentinelOne quick install for 64-bit Windows 10 1607 and above
function Install-S1 {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
  $repo    = 'RonFahima1/s1'
  $version = '26.2.4.208'
  $sha256  = 'f1cb1033c6f8b0ce61bc395e55859b95d0deddb7708350b64653c787ec4cbf86'
  $token   = 'eyJ1cmwiOiAiaHR0cHM6Ly9ldWNlMS1zd3ByZDIuc2VudGluZWxvbmUubmV0IiwgInNpdGVfa2V5IjogIjcwZTgxNGRhNDQ2NWY3M2JjY2Y1NjQ5ZGRkODQ2ODFkNzNlNDA3ODJmZTM1N2U3NDQ5MmU3YWYxNGVhNDJmOTcifQ=='
  $msiUrl  = "https://github.com/$repo/releases/download/v$version/SentinelInstaller_windows_64bit_v26_2_4_208.msi"

  $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Asking for administrator rights...'
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"irm https://raw.githubusercontent.com/$repo/main/install.ps1 | iex`""
    return
  }
  if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or -not [Environment]::Is64BitOperatingSystem) {
    Write-Host 'FAILED: this package is only for 64-bit Intel/AMD Windows.' -ForegroundColor Red; return
  }

  $old = Get-Item 'C:\Program Files\SentinelOne\Sentinel Agent *' -ErrorAction SilentlyContinue |
    ForEach-Object { [version]($_.Name -replace '^Sentinel Agent ', '') } | Sort-Object | Select-Object -Last 1
  if ((Get-Service SentinelAgent -ErrorAction SilentlyContinue) -and $old -ge [version]$version) {
    Write-Host "SentinelOne $old is already installed. Nothing was changed." -ForegroundColor Green; return
  }

  $msi = Join-Path $env:SystemRoot "Temp\S1-$([guid]::NewGuid().ToString('N')).msi"
  $log = Join-Path $env:SystemRoot 'Temp\SentinelInstall.log'
  try {
    $t = [Diagnostics.Stopwatch]::StartNew()
    Write-Host "Downloading SentinelOne $version..."
    (New-Object Net.WebClient).DownloadFile($msiUrl, $msi)
    if ((Get-FileHash $msi -Algorithm SHA256).Hash -ne $sha256) { throw 'The downloaded file is damaged. Run the command again.' }
    $dl = [int]$t.Elapsed.TotalSeconds
    Write-Host "Downloaded in $dl seconds. Installing..."
    $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i `"$msi`" /qn /norestart /l* `"$log`" SITE_TOKEN=$token"
    if ($p.ExitCode -notin 0, 3010, 1641) { throw "Installer error $($p.ExitCode). Log: $log" }
    for ($i = 0; $i -lt 30 -and (Get-Service SentinelAgent -ErrorAction SilentlyContinue).Status -ne 'Running'; $i++) { Start-Sleep 1 }
    if ((Get-Service SentinelAgent -ErrorAction SilentlyContinue).Status -ne 'Running') { throw 'Installed, but the agent is not running. Restart the computer and check again.' }
    Write-Host "SUCCESS: SentinelOne is installed and running ($([int]$t.Elapsed.TotalSeconds) seconds in total)." -ForegroundColor Green
    if ($p.ExitCode -ne 0) { Write-Host 'Restart the computer to finish the installation.' -ForegroundColor Yellow }
  } catch {
    Write-Host "FAILED: $($_.Exception.Message)" -ForegroundColor Red
  } finally {
    Remove-Item $msi -Force -ErrorAction SilentlyContinue
  }
}
Install-S1
