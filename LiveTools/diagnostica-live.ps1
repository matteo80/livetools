# Diagnostica laptop per uso live (SOLA LETTURA - non modifica nulla)
# Uso: powershell -NoProfile -ExecutionPolicy Bypass -File .\diagnostica-live.ps1
# Per risultati completi (Defender, risparmio energia USB) eseguire come Amministratore.

$ErrorActionPreference = 'SilentlyContinue'
$report = Join-Path $PSScriptRoot ("report-live-" + (Get-Date -Format 'yyyyMMdd-HHmm') + ".txt")
Start-Transcript -Path $report | Out-Null

function Section($t) { Write-Output ""; Write-Output ("=" * 70); Write-Output "  $t"; Write-Output ("=" * 70) }
function RegVal($path, $name) {
    if (-not (Test-Path $path)) { return $null }
    $k = Get-Item -Path $path -ErrorAction SilentlyContinue
    if ($k -and ($k.GetValueNames() -contains $name)) { return $k.GetValue($name) }
    return $null
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Section "SISTEMA"
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor
$cs = Get-CimInstance Win32_ComputerSystem
Write-Output ("Windows      : {0} build {1}" -f $os.Caption, $os.BuildNumber)
Write-Output ("Modello      : {0} {1}" -f $cs.Manufacturer, $cs.Model)
Write-Output ("CPU          : {0}" -f $cpu.Name)
Write-Output ("Core/Thread  : {0} / {1}  (HT attivo: {2})" -f $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors, ($cpu.NumberOfLogicalProcessors -gt $cpu.NumberOfCores))
Write-Output ("RAM          : {0:N1} GB" -f ($cs.TotalPhysicalMemory / 1GB))
Write-Output ("Uptime       : {0}" -f ((Get-Date) - $os.LastBootUpTime).ToString("d\g\ hh\h\ mm\m"))
Write-Output ("Admin        : {0}" -f $isAdmin)

Section "DISCHI"
Get-PhysicalDisk | Select-Object DeviceId, FriendlyName, MediaType, BusType, @{n='GB';e={[math]::Round($_.Size/1GB)}} | Format-Table -AutoSize | Out-String -Width 200
Get-Disk | Select-Object Number, FriendlyName, @{n='Offline';e={$_.IsOffline}}, OperationalStatus | Format-Table -AutoSize | Out-String -Width 200
Get-Partition | Where-Object DriveLetter | Select-Object DriveLetter, DiskNumber, @{n='GB';e={[math]::Round($_.Size/1GB)}} | Format-Table -AutoSize | Out-String
Write-Output "File di paging:"
Write-Output ("  Gestione automatica: {0}" -f $cs.AutomaticManagedPagefile)
Get-CimInstance Win32_PageFileUsage | ForEach-Object { Write-Output ("  {0}  (alloc {1} MB, uso attuale {2} MB)" -f $_.Name, $_.AllocatedBaseSize, $_.CurrentUsage) }

Write-Output ""
Write-Output "Memoria impegnata (commit):"
try {
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class LtPerf {
  [StructLayout(LayoutKind.Sequential)] public struct PI {
    public uint cb; public UIntPtr CommitTotal, CommitLimit, CommitPeak, PhysicalTotal, PhysicalAvailable,
      SystemCache, KernelTotal, KernelPaged, KernelNonpaged, PageSize;
    public uint HandleCount, ProcessCount, ThreadCount; }
  [DllImport("psapi.dll", SetLastError=true)] public static extern bool GetPerformanceInfo(out PI pi, uint cb);
}
'@ -ErrorAction Stop
    $pi = New-Object LtPerf+PI
    if ([LtPerf]::GetPerformanceInfo([ref]$pi, [Runtime.InteropServices.Marshal]::SizeOf($pi))) {
        $pg = [double]$pi.PageSize.ToUInt64()
        $gb = { param($v) [math]::Round($v.ToUInt64() * $pg / 1GB, 1) }
        Write-Output ("  Attuale {0} GB / limite {1} GB  -  PICCO dall'avvio: {2} GB" -f (& $gb $pi.CommitTotal), (& $gb $pi.CommitLimit), (& $gb $pi.CommitPeak))
        Write-Output "  (il picco e' utile solo se la diagnostica gira a fine prova, SENZA riavviare)"
    }
} catch { Write-Output "  non leggibile: $($_.Exception.Message)" }

Section "RISPARMIO ENERGIA"
# pipe: con l'output rediretto (GUI) l'output di un .exe non finirebbe nella trascrizione
powercfg /getactivescheme | Out-String | Write-Output
function PowerVal($sub, $set, $label) {
    $lines = powercfg /q SCHEME_CURRENT $sub $set | Select-String ':\s*0x[0-9a-fA-F]+\s*$'
    if ($lines.Count -ge 2) {
        $ac = [Convert]::ToInt32(($lines[-2].Line -split '0x')[-1].Trim(), 16)
        $dc = [Convert]::ToInt32(($lines[-1].Line -split '0x')[-1].Trim(), 16)
        Write-Output ("  {0,-38} corrente: {1,-6} batteria: {2}" -f $label, $ac, $dc)
    } else { Write-Output ("  {0,-38} (non disponibile/nascosto)" -f $label) }
}
PowerVal 54533251-82be-4824-96c1-47b60b740d00 893dee8e-2bef-41e0-89c6-b55d0929964c "Stato min. processore (%)"
PowerVal 54533251-82be-4824-96c1-47b60b740d00 bc5038f7-23e0-4960-96da-33abaf5935ec "Stato max. processore (%)"
PowerVal 54533251-82be-4824-96c1-47b60b740d00 be337238-0d82-4146-a960-4f3749d470c7 "Boost processore (0=off,2=aggr.)"
PowerVal 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 "Sospensione selettiva USB (0=off)"
PowerVal 501a4d13-42af-4429-9fd1-a8218c268e20 ee12f906-d277-404b-b6da-e5fa1a576df5 "PCIe Link State (0=off)"
PowerVal 0012ee47-9041-4b5d-9b77-535fba8b1442 6738e2c4-e8a5-4a42-b16a-e040e769756e "Spegni disco dopo (s, 0=mai)"
PowerVal 238c9fa8-0aad-41ed-83f4-97be242c8f20 29f6c1db-86da-48c5-9fdb-f2b67b1f44da "Sospensione dopo (s, 0=mai)"
Write-Output ("  Avvio rapido (Hiberboot)              : {0}" -f (RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' HiberbootEnabled))

Section "SCHEDULAZIONE PROCESSORE"
$ps = RegVal 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' Win32PrioritySeparation
$psText = switch ($ps) { 2 {'Programmi (default)'} 38 {'Programmi'} 24 {'Servizi in background'} default {'personalizzato'} }
Write-Output ("Win32PrioritySeparation = {0} -> {1}" -f $ps, $psText)

Section "SERVIZI (telemetria, update, disco)"
$svc = 'DiagTrack','dmwappushservice','wuauserv','UsoSvc','WaaSMedicSvc','BITS','DoSvc','WSearch','SysMain','WerSvc','MapsBroker','XblGameSave','XboxNetApiSvc','Spooler','Fax','RetailDemo','lfsvc','WdiServiceHost','PcaSvc','diagsvc','WinDefend','OneSyncSvc','TabletInputService','bthserv','wlidsvc','DPS'
Get-Service -Name $svc | Select-Object Name, Status, StartType, DisplayName | Sort-Object Name | Format-Table -AutoSize | Out-String -Width 200

Section "TELEMETRIA / CRITERI"
Write-Output ("AllowTelemetry (criterio)     : {0}" -f (RegVal 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' AllowTelemetry))
Write-Output ("AllowTelemetry (impostazione) : {0}" -f (RegVal 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' AllowTelemetry))
Write-Output ("Manutenzione autom. disattiva : {0}" -f (RegVal 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' MaintenanceDisabled))
Write-Output ("WU NoAutoUpdate (criterio)    : {0}" -f (RegVal 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' NoAutoUpdate))
Write-Output ("WU AUOptions (criterio)       : {0}" -f (RegVal 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' AUOptions))
Write-Output ("WU pausa fino a               : {0}" -f (RegVal 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' PauseUpdatesExpiryTime))
Write-Output ("Delivery Optimization mode    : {0}" -f (RegVal 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' DODownloadMode))
Write-Output ("Notifiche toast abilitate     : {0}" -f (RegVal 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications' ToastEnabled))
Write-Output ("Game DVR                      : {0}" -f (RegVal 'HKCU:\System\GameConfigStore' GameDVR_Enabled))
Write-Output ("Modalita gioco auto           : {0}" -f (RegVal 'HKCU:\Software\Microsoft\GameBar' AutoGameModeEnabled))
Write-Output ("Cortana/ricerca web           : {0}" -f (RegVal 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' BingSearchEnabled))

Section "ATTIVITA PIANIFICATE CHE USANO IL DISCO / TELEMETRIA"
$taskPaths = '\Microsoft\Windows\Application Experience\','\Microsoft\Windows\Customer Experience Improvement Program\','\Microsoft\Windows\Defrag\','\Microsoft\Windows\DiskDiagnostic\','\Microsoft\Windows\Windows Defender\','\Microsoft\Windows\UpdateOrchestrator\','\Microsoft\Windows\WindowsUpdate\','\Microsoft\Windows\Maintenance\','\Microsoft\Windows\Windows Error Reporting\','\Microsoft\Windows\Feedback\Siuf\','\Microsoft\Windows\Autochk\','\Microsoft\Windows\.NET Framework\','\Microsoft\Windows\Chkdsk\','\Microsoft\Windows\Diagnosis\','\Microsoft\Windows\Power Efficiency Diagnostics\','\Microsoft\Windows\Flighting\','\Microsoft\Windows\Data Integrity Scan\'
foreach ($p in $taskPaths) {
    Get-ScheduledTask -TaskPath $p | ForEach-Object {
        $info = $_ | Get-ScheduledTaskInfo
        Write-Output ("  [{0,-8}] {1}{2}   ultima esecuzione: {3}" -f $_.State, $_.TaskPath, $_.TaskName, $info.LastRunTime)
    }
}
Write-Output ""
Write-Output "Volumi:"
Get-Volume | Where-Object DriveLetter | ForEach-Object { Write-Output ("  {0}: {1,-20} {2:N0} GB liberi su {3:N0}" -f $_.DriveLetter, $_.FileSystemLabel, ($_.SizeRemaining/1GB), ($_.Size/1GB)) }

Section "INDICIZZAZIONE (Windows Search)"
$ws = Get-Service WSearch
if ($ws -and $ws.Status -ne 'Running') { Write-Output ("Servizio Windows Search: {0} / {1} -> indice NON attivo." -f $ws.Status, $ws.StartType) }
else { try {
    $conn = New-Object -ComObject ADODB.Connection
    $conn.Open("Provider=Search.CollatorDSO;Extended Properties='Application=Windows';")
    Write-Output "Indice attivo (servizio raggiungibile)."
    $conn.Close()
} catch { Write-Output "Indice non raggiungibile (probabilmente servizio disattivato)." } }
$crawl = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules'
if ($crawl) { Write-Output "Percorsi inclusi nell'indice:"; $crawl | ForEach-Object { $u = (Get-ItemProperty $_.PSPath).URL; $inc = (Get-ItemProperty $_.PSPath).Include; if ($inc -eq 1) { Write-Output "  + $u" } } }

Section "DEFENDER"
$mp = Get-MpComputerStatus
if ($mp) {
    Write-Output ("Protezione tempo reale : {0}" -f $mp.RealTimeProtectionEnabled)
    Write-Output ("Antivirus attivo       : {0}" -f $mp.AntivirusEnabled)
    Write-Output ("Ultima scansione rapida: {0}" -f $mp.QuickScanEndTime)
    Write-Output ("Ultima scansione compl.: {0}" -f $mp.FullScanEndTime)
} else { Write-Output "Defender non disponibile o altro antivirus installato." }
$pref = Get-MpPreference
if ($pref) {
    Write-Output ("Esclusioni percorsi    : {0}" -f (($pref.ExclusionPath) -join '; '))
    Write-Output ("Esclusioni processi    : {0}" -f (($pref.ExclusionProcess) -join '; '))
    Write-Output ("Esclusioni estensioni  : {0}" -f (($pref.ExclusionExtension) -join '; '))
    Write-Output ("Scansione pianificata  : giorno {0} (8=mai), ora {1}" -f $pref.ScanScheduleDay, $pref.ScanScheduleTime)
    Write-Output ("Invio campioni         : {0}  MAPS: {1}" -f $pref.SubmitSamplesConsent, $pref.MAPSReporting)
}
if (-not $isAdmin) { Write-Output "(Esclusioni visibili solo come Amministratore)" }
Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntivirusProduct | ForEach-Object { Write-Output ("Antivirus registrato   : {0}" -f $_.displayName) }

Section "DISPOSITIVI (rete, bluetooth, video, audio, batteria, camera, USB)"
Get-PnpDevice -PresentOnly | Where-Object { $_.Class -in 'Net','Bluetooth','Display','MEDIA','AudioEndpoint','Battery','Camera','Image','Biometric','SDHost','SmartCardReader','Mouse','HIDClass','USB','Modem' } |
    Where-Object { $_.Class -ne 'HIDClass' -or $_.FriendlyName -match 'touch|I2C' } |
    Sort-Object Class, FriendlyName | Select-Object Status, Class, FriendlyName | Format-Table -AutoSize | Out-String -Width 200
Write-Output "(Status 'Error' con dispositivo disattivato manualmente = disabilitato)"

Section "SCHEDE DI RETE"
Get-NetAdapter | Select-Object Name, InterfaceDescription, Status | Format-Table -AutoSize | Out-String -Width 200

Section "DRIVER ASIO INSTALLATI"
Get-ChildItem 'HKLM:\SOFTWARE\ASIO' | ForEach-Object { Write-Output ("  " + $_.PSChildName) }
Get-ChildItem 'HKLM:\SOFTWARE\WOW6432Node\ASIO' | ForEach-Object { Write-Output ("  (32bit) " + $_.PSChildName) }

Section "RISPARMIO ENERGIA DISPOSITIVI USB (consenti spegnimento)"
$pm = Get-CimInstance -Namespace root\wmi -ClassName MSPower_DeviceEnable
if ($pm) {
    $usb = Get-PnpDevice -PresentOnly | Where-Object { $_.Class -in 'USB','MEDIA','Net','HIDClass' }
    foreach ($d in $pm) {
        $m = $usb | Where-Object { $d.InstanceName -like ($_.InstanceId + '*') }
        if ($m) { Write-Output ("  spegnimento consentito={0,-5} {1}" -f $d.Enable, $m.FriendlyName) }
    }
} else { Write-Output "Non leggibile (serve Amministratore)." }

Section "PROGRAMMI ALL'AVVIO"
$approved = @{}
foreach ($hive in 'HKCU:', 'HKLM:') {
    foreach ($sub in 'Run', 'Run32', 'StartupFolder') {
        $k = Get-Item "$hive\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\$sub"
        if ($k) { foreach ($n in $k.GetValueNames()) { $v = $k.GetValue($n); if ($v -is [byte[]] -and $v.Length) { $approved[$n] = (($v[0] % 2) -eq 0) } } }
    }
}
Get-CimInstance Win32_StartupCommand | Select-Object @{n='Attivo';e={ $key = $_.Name; if ($_.Location -match 'Startup') { $key = Split-Path $_.Command -Leaf; $m = $approved.Keys | Where-Object { $_ -like "$($key.Split('.')[0])*" } | Select-Object -First 1; if ($m) { $key = $m } }; if ($approved.ContainsKey($key)) { if ($approved[$key]) { 'Si' } else { 'NO' } } else { 'Si' } }}, Name, Command | Format-Table -AutoSize | Out-String -Width 250
Write-Output "(Attivo=NO: disattivato da Gestione attivita > Avvio)"

Section "PROCESSI CON PIU' I/O DISCO (snapshot)"
Write-Output "(totale cumulato dall'avvio del processo)"
Get-CimInstance Win32_Process | Sort-Object { [double]$_.ReadTransferCount + [double]$_.WriteTransferCount } -Descending | Select-Object -First 12 Name, ProcessId, @{n='Letti MB';e={[math]::Round($_.ReadTransferCount/1MB)}}, @{n='Scritti MB';e={[math]::Round($_.WriteTransferCount/1MB)}} | Format-Table -AutoSize | Out-String

Section "ULTIMI AGGIORNAMENTI INSTALLATI"
Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 8 HotFixID, Description, InstalledOn | Format-Table -AutoSize | Out-String

Section "STATO LIVETOOLS"
$lo = Join-Path $env:ProgramData 'LiveOptimizer'
$st = Join-Path $lo 'stato-live.json'
if (Test-Path $st) {
    Write-Output ("Modalita LIVE attiva dal {0}" -f (Get-Item $st).LastWriteTime)
    $j = Get-Content $st -Raw | ConvertFrom-Json
    @($j.Devices) | Where-Object { $_ } | ForEach-Object { Write-Output "  disattivato: $($_.Name)" }
    @($j.Disks) | Where-Object { $null -ne $_ } | ForEach-Object { Write-Output "  disco offline: $_" }
} else { Write-Output "Modalita LIVE non attiva." }
if (Test-Path (Join-Path $lo 'backup-permanente.json')) { Write-Output ("Backup ottimizzazione permanente: {0}" -f (Get-Item (Join-Path $lo 'backup-permanente.json')).LastWriteTime) }
foreach ($tn in 'LiveTools-BloccaUpdate', 'LiveTools-SceltaAvvio') {
    $t = Get-ScheduledTask -TaskName $tn
    if ($t) { $i = $t | Get-ScheduledTaskInfo; Write-Output ("Attivita {0}: {1}, ultima esecuzione {2}, esito {3}" -f $tn, $t.State, $i.LastRunTime, $i.LastTaskResult) }
    else { Write-Output "Attivita ${tn}: non installata" }
}
$bl = Join-Path $lo 'blocca-update.log'
if (Test-Path $bl) { Write-Output ""; Write-Output "Ultime righe di blocca-update.log:"; Get-Content $bl -Tail 25 | ForEach-Object { "  $_" } }
Get-ChildItem $lo -Filter 'log-permanente-*.txt' | Sort-Object LastWriteTime | ForEach-Object {
    Write-Output ""
    Write-Output ("Log {0}:" -f $_.Name)
    $w = @(Select-String -Path $_.FullName -Pattern '^\s*!!' | ForEach-Object { '  ' + $_.Line.Trim() })
    if ($w.Count) { $w } else { Write-Output "  nessun avviso" }
}

Stop-Transcript | Out-Null
Write-Output ""
Write-Output "Report salvato in: $report"
