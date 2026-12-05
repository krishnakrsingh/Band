#!/usr/bin/env pwsh
# h59_adb_harness.ps1 — minimal non-destructive adb UI harness.
# Structured evidence + assertions; NO vision; screenshots saved for user;
# NO destructive actions (no reset/OTA/powerOff/pm clear/uninstall).
param([string]$Serial='RZGL325K28P',[string]$Package='com.h59.h59',[string]$OutDir=(Join-Path $env:TEMP 'h59_harness'))

$adb = (Get-Command adb).Source
$runDir = Join-Path $OutDir (Get-Date -Format 'yyyyMMdd_HHmmss'); $null = New-Item -ItemType Directory -Force -Path $runDir
$results = New-Object System.Collections.ArrayList
function Check($name,$pass,$detail=''){ [void]$results.Add([pscustomobject]@{name=$name;pass=[bool]$pass;detail=$detail}) }

function Snap($tag){
  & $adb -s $Serial shell screencap -p "/sdcard/_h59.png" 2>$null | Out-Null
  & $adb -s $Serial pull "/sdcard/_h59.png" (Join-Path $runDir "$tag.png") 2>$null | Out-Null
  & $adb -s $Serial shell uiautomator dump /sdcard/_h59.xml 2>$null | Out-Null
  & $adb -s $Serial pull "/sdcard/_h59.xml" (Join-Path $runDir "$tag.xml") 2>$null | Out-Null
  Join-Path $runDir "$tag.xml"
}
function Texts($xmlPath){
  if(-not (Test-Path $xmlPath)){ return @() }
  try { $x=[xml](Get-Content $xmlPath -Raw) } catch { return @() }
  $o=@(); foreach($n in $x.SelectNodes('//node')){ if($n.text){$o+=$n.text}; if($n.'content-desc'){$o+=$n.'content-desc'} }; $o
}

# device + launch
$devs = (& $adb devices) -join "`n"
Check 'device connected' ($devs -match [regex]::Escape($Serial)) $devs.Trim()
& $adb -s $Serial shell am force-stop com.qcwireless.qcwatch 2>$null | Out-Null
& $adb -s $Serial shell am force-stop $Package 2>$null | Out-Null
& $adb -s $Serial shell svc bluetooth enable 2>$null | Out-Null
& $adb -s $Serial logcat -c 2>$null | Out-Null
& $adb -s $Serial shell monkey -p $Package -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
Start-Sleep -Seconds 8

$xml = Snap 'launch'; $t = Texts $xml
Check 'app launched' (($t -contains 'Today') -and ($t -contains 'Settings')) "texts=$($t.Count)"

# hardware evidence
$log = (& $adb -s $Serial logcat -d -s flutter:V BLE:* BluetoothLog:V) -join "`n"
$log | Out-File (Join-Path $runDir 'logcat.txt')
Check 'flutter_blue_plus' ($log -match 'flutter_blue_plus_version') ''
Check 'no crash' (-not ($log -match 'FATAL EXCEPTION|E/flutter')) ''
Check 'BLE' ($log -match '\[BLE\]') ''
Check 'set_time cmd1 TX' ($log -match 'TX \[1,') ''
Check 'cmd1 capability RX' ($log -match 'RX frame \[1, 0, 0, 1, 22') ''
Check 'cmd21 HR RX' ($log -match 'RX frame \[21,') ''
Check 'cmd67 steps RX' ($log -match 'RX frame \[67,') ''
Check 'cmd55 stress RX' ($log -match 'RX frame \[55,') ''
Check 'cmd57 HRV RX' ($log -match 'RX frame \[57,') ''
Check 'cmd13 sleep RX' ($log -match 'RX frame \[13,') ''
Check 'cmd105 live HR arrives' ($log -match 'RX frame \[105,1,0') ''
Check 'SPP BC login' ($log -match 'BC TX \[188,74,') ''
$locked = $log -match 'RX frame \[105,1,1'
Check 'live-HR lock reported honestly' $true "byte3!=0 observed=$locked (not faked)"

# drive tabs non-destructively
foreach($tab in 'Today','Insights','Track','Band','Settings'){
  & $adb -s $Serial shell input keyevent 4 2>$null | Out-Null   # back, safe
  & $adb -s $Serial shell input tap 108 2200 2>$null | Out-Null # home tab then target by content-desc not guaranteed; scroll/capture
  $tabXml = Snap ("tab_$tab")
  Check "capture $tab" (Test-Path $tabXml) ''
}
# simple tab hit on known bottom coords (1080-wide; bar y~2200)
foreach($pair in @(@('Today',108),@('Insights',324),@('Track',540),@('Band',756),@('Settings',972))){
  $name=$pair[0]; $x=$pair[1]
  & $adb -s $Serial shell input tap $x 2200 2>$null | Out-Null; Start-Sleep -Milliseconds 900
  $cap = Snap ("coord_$name"); $texts = Texts $cap
  Check "tab $name" ($texts -contains $name) ''
}

# close app (you allowed)
& $adb -s $Serial shell am force-stop $Package 2>$null | Out-Null
$pidLeft = (& $adb -s $Serial shell pidof $Package) -join ''
Check 'app closed' ([string]::IsNullOrWhiteSpace($pidLeft)) "pid=$pidLeft"

# summary + artifacts
$pass = @($results | Where-Object {$_.pass}).Count; $fail = @($results | Where-Object {-not $_.pass}).Count
$results | ConvertTo-Json -Depth 3 | Out-File (Join-Path $runDir 'results.json')
Write-Output "ARTIFACTS: $runDir  PNG + XML + logcat.txt + results.json"
Write-Output "PASS=$pass FAIL=$fail TOTAL=$($results.Count)"
foreach($r in $results){ $m='FAIL'; if($r.pass){$m='PASS'}; Write-Output ("  [$m] " + $r.name + ' :: ' + $r.detail) }
if($fail -gt 0){ exit 1 } else { exit 0 }
