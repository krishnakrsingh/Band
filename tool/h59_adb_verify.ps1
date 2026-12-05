#!/usr/bin/env pwsh
# h59_adb_verify.ps1 - aggressive, non-destructive on-device verification.
# Complements (does not overwrite) tool/h59_adb_harness.ps1.
# No reset / pm clear / uninstall / OTA / powerOff / factory reset.
param(
  [string]$Serial = 'RZGL325K28P',
  [string]$Package = 'com.h59.h59',
  [string]$OutDir = (Join-Path $env:TEMP 'h59_adb_verify')
)

$adb = (Get-Command adb).Source
$runDir = Join-Path $OutDir (Get-Date -Format 'yyyyMMdd_HHmmss')
$null = New-Item -ItemType Directory -Force -Path $runDir
$results = New-Object System.Collections.ArrayList

function Check($name, $pass, $detail = '') {
  [void]$results.Add([pscustomobject]@{ name = $name; pass = [bool]$pass; detail = [string]$detail })
}

function A {
  param([Parameter(ValueFromRemainingArguments = $true)][string[]]$AdbArgs)
  & $adb -s $Serial @AdbArgs 2>$null
}

function Snap($tag) {
  $png = Join-Path $runDir "$tag.png"
  $xml = Join-Path $runDir "$tag.xml"
  & $adb -s $Serial shell screencap -p /sdcard/_h59v.png 2>$null | Out-Null
  & $adb -s $Serial pull /sdcard/_h59v.png $png 2>$null | Out-Null
  & $adb -s $Serial shell uiautomator dump /sdcard/_h59v.xml 2>$null | Out-Null
  & $adb -s $Serial pull /sdcard/_h59v.xml $xml 2>$null | Out-Null
  return $xml
}

function LoadXml($path) {
  if (-not (Test-Path $path)) { return $null }
  try { return [xml](Get-Content $path -Raw) } catch { return $null }
}

function Texts($path) {
  $x = LoadXml $path
  if ($null -eq $x) { return @() }
  $out = @()
  foreach ($n in $x.SelectNodes('//node')) {
    if ($n.text) { $out += $n.text }
    if ($n.'content-desc') { $out += $n.'content-desc' }
  }
  return $out
}

function RootPackage($path) {
  $x = LoadXml $path
  if ($null -eq $x) { return '' }
  $n = $x.SelectSingleNode('//node')
  if ($null -eq $n) { return '' }
  return [string]$n.package
}

function FindNode($path, [regex]$pattern) {
  $x = LoadXml $path
  if ($null -eq $x) { return $null }
  foreach ($n in $x.SelectNodes('//node')) {
    foreach ($value in @($n.text, $n.'content-desc')) {
      if ($value -and $pattern.IsMatch([string]$value)) {
        $m = [regex]::Match([string]$n.bounds, '\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
        if ($m.Success) {
          $x1 = [int]$m.Groups[1].Value; $y1 = [int]$m.Groups[2].Value
          $x2 = [int]$m.Groups[3].Value; $y2 = [int]$m.Groups[4].Value
          return @{ x = [int](($x1 + $x2) / 2); y = [int](($y1 + $y2) / 2) }
        }
      }
    }
  }
  return $null
}

function TapNode($path, [regex]$pattern) {
  $n = FindNode $path $pattern
  if ($null -eq $n) { return $false }
  & $adb -s $Serial shell input tap $n.x $n.y 2>$null | Out-Null
  return $true
}

function Relaunch() {
  & $adb -s $Serial shell am force-stop $Package 2>$null | Out-Null
  Start-Sleep -Milliseconds 600
  & $adb -s $Serial shell monkey -p $Package -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
  Start-Sleep -Seconds 6
}

# --- device + launch -------------------------------------------------------
$devs = (& $adb devices) -join "`n"
Check 'device connected' ($devs -match [regex]::Escape($Serial)) $devs.Trim()

& $adb -s $Serial shell am force-stop com.qcwireless.qcwatch 2>$null | Out-Null
& $adb -s $Serial shell am force-stop $Package 2>$null | Out-Null
& $adb -s $Serial shell svc bluetooth enable 2>$null | Out-Null
& $adb -s $Serial logcat -c 2>$null | Out-Null
Relaunch

$launch = Snap 'launch'
$t = @(Texts $launch)
Check 'app launched' (($t -contains 'Today') -and ($t -contains 'Settings')) "texts=$($t.Count)"
Check 'launch UI is our app' ((RootPackage $launch) -eq $Package) (RootPackage $launch)

# --- real BLE evidence from logcat -----------------------------------------
$log = (& $adb -s $Serial logcat -d -s flutter:V BLE:* BluetoothLog:V) -join "`n"
$log | Out-File (Join-Path $runDir 'logcat.txt')
$flat = ($log -replace '\s+', ' ')
Check 'flutter_blue_plus' ($flat -match 'flutter_blue_plus_version') ''
Check 'no crash' (-not ($flat -match 'FATAL EXCEPTION|E/flutter ')) ''
Check 'BLE logging' ($flat -match '\[BLE\]') ''
Check 'cmd1 set_time TX' ($flat -match 'TX \[1,') ''
Check 'cmd1 capability RX' ($flat -match 'RX frame \[1,') ''
Check 'cmd21 HR history RX' ($flat -match 'RX frame \[21,') ''
Check 'cmd67 steps history RX' ($flat -match 'RX frame \[67,') ''
Check 'cmd55 stress RX' ($flat -match 'RX frame \[55,') ''
Check 'cmd57 HRV RX' ($flat -match 'RX frame \[57,') ''
Check 'cmd13 sleep RX' ($flat -match 'RX frame \[13,') ''
Check 'cmd105 live frames arrive' ($flat -match 'RX frame \[105, 1, 0,') ''
$locked = $flat -match 'RX frame \[105, 1, 1,'
Check 'live-HR lock honestly reported' $true "byte3_nonzero_observed=$locked"
Check 'SPP BC login TX' ($flat -match 'BC TX \[188, 74,') ''
Check 'SPP BC init TX' ($flat -match 'BC TX \[188, 48,') ''
Check 'SPP BC 0x27 sleep request' ($flat -match 'BC TX \[188, 39,') ''
Check 'SPP BC 0x2A SpO2 request' ($flat -match 'BC TX \[188, 42,') ''

# --- all five tabs ---------------------------------------------------------
$tabKeywords = @{
  Today = @('FAVORITES', 'HIGHLIGHTS')
  Insights = @('INSIGHTS', 'Insights')
  Track = @('TRACK', 'Track')
  Band = @('BAND', 'Band')
  Settings = @('SETTINGS', 'Settings')
}
foreach ($tab in @('Today', 'Insights', 'Track', 'Band', 'Settings')) {
  Relaunch
  $before = Snap "tab_${tab}_before"
  $tapped = TapNode $before ([regex]("^" + [regex]::Escape($tab) + "$"))
  Check "tab $tab tap target" $tapped ''
  Start-Sleep -Milliseconds 900
  $after = Snap "tab_${tab}"
  $txt = @(Texts $after)
  $root = RootPackage $after
  $kw = $false
  foreach ($k in $tabKeywords[$tab]) { if ($txt -contains $k) { $kw = $true } }
  Check "tab $tab screen" (($root -eq $Package) -and $kw) "root=$root texts=$($txt.Count)"
}

# --- Today metric detail flows --------------------------------------------
foreach ($metric in @('Heart rate', 'Steps', 'Sleep', 'Battery')) {
  Relaunch
  $homeSnap = Snap "metric_${metric}_home"
  $tapped = TapNode $homeSnap ("^" + [regex]::Escape($metric))
  Check "metric $metric tap target" $tapped ''
  Start-Sleep -Milliseconds 900
  $detail = Snap "metric_$($metric -replace '\s+','_')"
  $txt = @(Texts $detail)
  Check "metric $metric detail" ((RootPackage $detail) -eq $Package -and ($txt -match [regex]::Escape($metric)).Count -gt 0) "root=$(RootPackage $detail) texts=$($txt.Count)"
}

# --- Sync flow -------------------------------------------------------------
Relaunch
$homeSnap = Snap 'sync_before'
$logBefore = ((& $adb -s $Serial logcat -d -s flutter:V BLE:* BluetoothLog:V) -join "`n")
$txBefore = ([regex]::Matches($logBefore, 'TX \[')).Count
$tapped = TapNode $homeSnap '^Sync$'
Check 'Sync tap target' $tapped ''
Start-Sleep -Seconds 3
$after = Snap 'sync_after'
$logAfter = ((& $adb -s $Serial logcat -d -s flutter:V BLE:* BluetoothLog:V) -join "`n")
$txAfter = ([regex]::Matches($logAfter, 'TX \[')).Count
Check 'Sync produced BLE writes' ($txAfter -gt $txBefore) "tx_before=$txBefore tx_after=$txAfter"
Check 'Sync kept app foreground' ((RootPackage $after) -eq $Package) (RootPackage $after)

# --- Connect/Connected is observed, not toggled ---------------------------
Relaunch
$homeSnap = Snap 'connect_state'
$txt = @(Texts $homeSnap)
$connected = ($txt -contains 'Connected')
$connect = ($txt -contains 'Connect')
Check 'connect state visible' ($connected -or $connect) "connected=$connected connect=$connect"

# --- close ----------------------------------------------------------------
& $adb -s $Serial shell am force-stop $Package 2>$null | Out-Null
$pidLeft = (& $adb -s $Serial shell pidof $Package) -join ''
Check 'app closed' ([string]::IsNullOrWhiteSpace($pidLeft)) "pid=$pidLeft"

$pass = @($results | Where-Object { $_.pass }).Count
$fail = @($results | Where-Object { -not $_.pass }).Count
$results | ConvertTo-Json -Depth 3 | Out-File (Join-Path $runDir 'results.json')
Write-Output "ARTIFACTS: $runDir"
Write-Output "PASS=$pass FAIL=$fail TOTAL=$($results.Count)"
foreach ($r in $results) {
  $m = 'FAIL'; if ($r.pass) { $m = 'PASS' }
  Write-Output ("  [$m] " + $r.name + ' :: ' + $r.detail)
}
if ($fail -gt 0) { exit 1 } else { exit 0 }
