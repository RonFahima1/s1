# SentinelOne install: Server 2012 and 2012 R2 (64-bit)
# [Net.ServicePointManager]::SecurityProtocol=3072; irm https://raw.githubusercontent.com/RonFahima1/s1/main/install-old.ps1 | iex
function Install-S1 {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
  $repo    = 'RonFahima1/s1'
  $build   = [int](Get-WmiObject Win32_OperatingSystem).BuildNumber
  if ($build -ge 14393) {
    Write-Host 'This Windows needs the other script. Run this command instead:' -ForegroundColor Yellow
    Write-Host '[Net.ServicePointManager]::SecurityProtocol=3072; irm https://raw.githubusercontent.com/RonFahima1/s1/main/install.ps1 | iex'; return
  }
  if ($build -ge 9600) {       # Windows 8.1, Server 2012 R2
    $version = '26.1.5.223'
    $sha256  = 'd664cdd909ec2e275d297c227c9ff9ccb1977a7216341d7f26c89f40d04ab659'
  } elseif ($build -eq 9200) { # Windows 8, Server 2012
    $version = '23.2.3.358'
    $sha256  = 'fd324d65438b457475ba276a99a0f7d2a3cf945d8ce1da87d055957b9e9a1152'
  } else {
    Write-Host "FAILED: Windows build $build is too old. Server 2012 or newer is needed." -ForegroundColor Red; return
  }
  $token   = 'eyJ1cmwiOiAiaHR0cHM6Ly9ldWNlMS1zd3ByZDIuc2VudGluZWxvbmUubmV0IiwgInNpdGVfa2V5IjogIjcwZTgxNGRhNDQ2NWY3M2JjY2Y1NjQ5ZGRkODQ2ODFkNzNlNDA3ODJmZTM1N2U3NDQ5MmU3YWYxNGVhNDJmOTcifQ=='
  $msiUrl  = "https://github.com/$repo/releases/download/v$version/SentinelInstaller_windows_64bit_v$($version -replace '\.', '_').msi"

  $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
  if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Asking for administrator rights...'
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"[Net.ServicePointManager]::SecurityProtocol=3072; irm https://raw.githubusercontent.com/$repo/main/install-old.ps1 | iex`""
    return
  }
  if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or -not [Environment]::Is64BitOperatingSystem) {
    Write-Host 'FAILED: this package is only for 64-bit Intel/AMD Windows.' -ForegroundColor Red; return
  }

  if (Get-Service SentinelAgent -ErrorAction SilentlyContinue) {
    $old = Get-Item 'C:\Program Files\SentinelOne\Sentinel Agent *' -ErrorAction SilentlyContinue | Select-Object -Last 1
    Write-Host "Already installed: $($old.Name). Nothing was changed. Upgrades are done from the SentinelOne console." -ForegroundColor Green; return
  }

  if ($build -eq 9600 -and -not (Get-HotFix -Id KB2919355 -ErrorAction SilentlyContinue)) {
    Write-Host 'NOTE: Windows update KB2919355 was not found. If the installation fails, install it, restart, and try again.' -ForegroundColor Yellow
  }

  $msi = Join-Path $env:SystemRoot "Temp\S1-$([guid]::NewGuid().ToString('N')).msi"
  $log = Join-Path $env:SystemRoot 'Temp\SentinelInstall.log'
  try {
    $t = [Diagnostics.Stopwatch]::StartNew()
    Write-Host "Downloading SentinelOne $version..."
    for ($try = 1; $try -le 3; $try++) {
      $wc = New-Object Net.WebClient
      $problem = $null
      try {
        $task = $wc.DownloadFileTaskAsync($msiUrl, $msi)
        $last = -1; $idle = 0; $sec = 0
        while (-not $task.IsCompleted) {
          Start-Sleep 1; $sec++
          $now = 0; if (Test-Path $msi) { $now = (New-Object IO.FileInfo($msi)).Length }
          if ($now -gt $last) { $last = $now; $idle = 0 } else { $idle++ }
          if ($sec % 5 -eq 0) { Write-Host "  $([int]($now / 1MB)) MB" }
          if ($idle -ge 60) { $wc.CancelAsync(); throw 'the download stopped moving for 60 seconds' }
        }
        if ($task.IsFaulted) { throw $task.Exception.GetBaseException().Message }
      } catch { $problem = $_.Exception.Message }
      if (-not $problem) { break }
      Write-Host "Download attempt $try of 3 failed: $problem" -ForegroundColor Yellow
      Start-Sleep 3
    }
    if ($problem) { throw "Could not download the installer: $problem" }
    $skew = 0
    if ($wc.ResponseHeaders['Date']) { $skew = [int][math]::Abs(((Get-Date).ToUniversalTime() - ([datetime]::Parse($wc.ResponseHeaders['Date'], [Globalization.CultureInfo]::InvariantCulture)).ToUniversalTime()).TotalMinutes) }
    if ($skew -gt 10) { Write-Host "WARNING: the clock of this computer is wrong by $skew minutes. Fix it, or the agent will not connect to the console." -ForegroundColor Yellow }
    # Get-FileHash does not exist in PowerShell 3 (Server 2012)
    $fs = [IO.File]::OpenRead($msi)
    try { $hash = [BitConverter]::ToString((New-Object Security.Cryptography.SHA256CryptoServiceProvider).ComputeHash($fs)) -replace '-', '' } finally { $fs.Close() }
    if ($hash -ne $sha256) { throw 'The downloaded file is damaged. Run the command again.' }
    $dl = [int]$t.Elapsed.TotalSeconds
    Write-Host "Downloaded in $dl seconds. Installing..."
    # Wait while another Windows installation is running (at most 5 minutes)
    for ($i = 0; $i -lt 60; $i++) {
      $busy = $false
      try { ([Threading.Mutex]::OpenExisting('Global\_MSIExecute')).Close(); $busy = $true }
      catch { if ($_.Exception.GetBaseException() -is [UnauthorizedAccessException]) { $busy = $true } }
      if (-not $busy) { break }
      if ($i % 6 -eq 0) { Write-Host '  Another installation is running on this computer. Waiting...' }
      Start-Sleep 5
    }
    if ($busy) { throw 'Another installation has been running for 5 minutes. Finish it or restart the computer, then run this again.' }
    $p = Start-Process msiexec.exe -PassThru -ArgumentList "/i `"$msi`" /qn /norestart /l* `"$log`" SITE_TOKEN=$token"
    $null = $p.Handle
    for ($sec = 10; -not $p.WaitForExit(10000); $sec += 10) {
      Write-Host "  Still installing ($sec seconds)..."
      if ($sec -ge 900) { throw "The installer is still running after 15 minutes. Do not start it again. Log: $log" }
    }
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
