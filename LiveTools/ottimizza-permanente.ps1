# Ottimizzazione permanente laptop live (Cantabile, nessuna stampante, nessun Bluetooth)
# - Chiede conferma per ogni gruppo di modifiche
# - Salva lo stato originale in C:\ProgramData\LiveOptimizer\backup-permanente.json
# - Con -Ripristina riporta tutto come prima
# Eseguire come Amministratore (usare i file .bat).

param([switch]$Ripristina, [string]$Gruppi = '', [switch]$PuntoRipristino)
$GruppiSel = @($Gruppi -split '[,; ]' | Where-Object { $_ })

$stateDir = Join-Path $env:ProgramData 'LiveOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$backupFile = Join-Path $stateDir 'backup-permanente.json'
$log = Join-Path $stateDir ("log-permanente-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".txt")
Start-Transcript -Path $log | Out-Null

function AskG($n) { if ($GruppiSel.Count) { return ($GruppiSel -contains [string]$n) }; return (Ask 'Applico?') }
function Ask($q) { Write-Host ""; $r = Read-Host "$q [S/n]"; return ($r -eq '' -or $r -match '^[sSyY]') }
function Ok($t)   { Write-Host "  OK  $t" -ForegroundColor Green }
function Warn($t) { Write-Host "  !!  $t" -ForegroundColor Yellow }
function Title($t){ Write-Host ""; Write-Host "=== $t ===" -ForegroundColor Cyan }
function Arr($x)  { return @($x | Where-Object { $null -ne $_ }) }

# ---------------------------------------------------------------- backup
$B = [ordered]@{
    Services = @(); Tasks = @(); Registry = @(); Devices = @(); Pagefile = $null; StartupTasks = @()
    Defender = [ordered]@{ AddedPaths = @(); AddedProcesses = @(); AddedExtensions = @(); Orig = $null }
}
if (Test-Path $backupFile) {
    $j = Get-Content $backupFile -Raw | ConvertFrom-Json
    $B.Services = Arr $j.Services; $B.Tasks = Arr $j.Tasks; $B.Registry = Arr $j.Registry
    $B.Devices = Arr $j.Devices; $B.Pagefile = $j.Pagefile; $B.StartupTasks = Arr $j.StartupTasks
    $B.Defender.AddedPaths = Arr $j.Defender.AddedPaths
    $B.Defender.AddedProcesses = Arr $j.Defender.AddedProcesses
    $B.Defender.AddedExtensions = Arr $j.Defender.AddedExtensions
    $B.Defender.Orig = $j.Defender.Orig
}
function Save-Backup { $B | ConvertTo-Json -Depth 6 | Set-Content -Path $backupFile -Encoding UTF8 }

$startCode = @{ 'Automatic' = 2; 'Manual' = 3; 'Disabled' = 4 }

# ---------------------------------------------------------------- attivita di avvio / SYSTEM
$bloccaScript = Join-Path $stateDir 'blocca-update.ps1'
$bloccaLog    = Join-Path $stateDir 'blocca-update.log'
function Show-BloccaLog($fromLine) {
    if (Test-Path $bloccaLog) {
        @(Get-Content $bloccaLog) | Select-Object -Skip $fromLine | ForEach-Object {
            if ($_ -match '!!') { Warn ($_ -replace '^.*?!!\s*', '') } else { Write-Host "      $_" }
        }
    }
}
function Wait-Task($name, $sec = 180) {
    $t0 = Get-Date
    Start-Sleep -Seconds 2
    while (((Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue).State -eq 'Running') -and ((Get-Date) - $t0).TotalSeconds -lt $sec) { Start-Sleep -Seconds 1 }
}
function Invoke-AsSystem($arguments) {
    # esecuzione una tantum come SYSTEM: Windows non lascia all'Amministratore alcune modifiche
    $n = 'LiveTools-Temp'
    $before = 0; if (Test-Path $bloccaLog) { $before = @(Get-Content $bloccaLog).Count }
    $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$bloccaScript`" $arguments"
    $pr = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    Register-ScheduledTask -TaskName $n -Action $a -Principal $pr -Force | Out-Null
    Start-ScheduledTask -TaskName $n
    Wait-Task $n
    Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue
    Show-BloccaLog $before
}
function Add-StartupTask($name) { if ($B.StartupTasks -notcontains $name) { $B.StartupTasks = @($B.StartupTasks + $name) } }

# ---------------------------------------------------------------- RIPRISTINO
if ($Ripristina) {
    if (-not (Test-Path $backupFile)) { Warn "Nessun backup trovato in $backupFile"; Stop-Transcript | Out-Null; return }
    Title "RIPRISTINO dello stato originale"

    if ((Test-Path $bloccaScript) -and (Test-Path (Join-Path $stateDir 'update-originali.json'))) {
        Write-Host "  Riattivo servizi e attivita di Windows Update (come SYSTEM)..."
        Invoke-AsSystem '-Ripristina'
    }
    foreach ($tn in $B.StartupTasks) {
        Unregister-ScheduledTask -TaskName $tn -Confirm:$false -ErrorAction SilentlyContinue
        Ok "attivita di avvio rimossa: $tn"
    }
    Remove-Item $bloccaScript -ErrorAction SilentlyContinue

    foreach ($s in $B.Services) {
        try { Set-Service -Name $s.Name -StartupType $s.StartType -ErrorAction Stop; Ok "servizio $($s.Name) -> $($s.StartType)" }
        catch {
            try { Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)" -Name Start -Value $startCode[$s.StartType] -ErrorAction Stop; Ok "servizio $($s.Name) -> $($s.StartType) (registro)" }
            catch { Warn "servizio $($s.Name): $($_.Exception.Message)" }
        }
    }
    foreach ($t in $B.Tasks) {
        if ($t.State -ne 'Disabled') {
            try { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop | Out-Null; Ok "attivita $($t.Name) riattivata" }
            catch { Warn "attivita $($t.Name): $($_.Exception.Message)" }
        }
    }
    foreach ($r in $B.Registry) {
        try {
            if ($r.Existed) { New-ItemProperty -Path $r.Path -Name $r.Name -Value $r.Value -PropertyType $r.Type -Force | Out-Null; Ok "$($r.Path)\$($r.Name) = $($r.Value)" }
            else { Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction SilentlyContinue; Ok "$($r.Path)\$($r.Name) rimosso" }
        } catch { Warn "$($r.Path)\$($r.Name): $($_.Exception.Message)" }
    }
    foreach ($d in $B.Devices) {
        try { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop; Ok "dispositivo riattivato: $($d.Name)" }
        catch { Warn "dispositivo $($d.Name): $($_.Exception.Message)" }
    }
    if ($B.Defender.AddedPaths.Count)      { Remove-MpPreference -ExclusionPath $B.Defender.AddedPaths; Ok "esclusioni percorsi Defender rimosse" }
    if ($B.Defender.AddedProcesses.Count)  { Remove-MpPreference -ExclusionProcess $B.Defender.AddedProcesses; Ok "esclusioni processi Defender rimosse" }
    if ($B.Defender.AddedExtensions.Count) { Remove-MpPreference -ExclusionExtension $B.Defender.AddedExtensions; Ok "esclusioni estensioni Defender rimosse" }
    if ($B.Defender.Orig) {
        $o = $B.Defender.Orig
        Set-MpPreference -ScanScheduleDay $o.ScanScheduleDay -DisableCatchupQuickScan $o.DisableCatchupQuickScan -DisableCatchupFullScan $o.DisableCatchupFullScan -ScanOnlyIfIdleEnabled $o.ScanOnlyIfIdleEnabled
        Ok "pianificazione Defender ripristinata"
    }
    if ($B.Pagefile -eq 'created') {
        Get-WmiObject Win32_PageFileSetting | ForEach-Object { $_.Delete() }
        Ok "file di paging rimosso (come in origine) - effettivo al riavvio"
    }
    Move-Item $backupFile ($backupFile -replace '\.json$', ("-ripristinato-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".json"))
    Write-Host ""; Write-Host "Ripristino completato. RIAVVIA il computer." -ForegroundColor Cyan
    Stop-Transcript | Out-Null
    return
}

# ---------------------------------------------------------------- helper modifiche
function Set-Svc($name, $type) {
    $s = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $s) { return }
    if (-not ($B.Services | Where-Object { $_.Name -eq $name })) { $B.Services += [pscustomobject]@{ Name = $name; StartType = [string]$s.StartType } }
    if ($type -eq 'Disabled') { Stop-Service -Name $name -Force -ErrorAction SilentlyContinue }
    try { Set-Service -Name $name -StartupType $type -ErrorAction Stop; Ok "servizio $name -> $type" }
    catch {
        try { Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\$name" -Name Start -Value $startCode[$type] -ErrorAction Stop; Ok "servizio $name -> $type (registro)" }
        catch { Warn "servizio $name protetto da Windows, non modificabile" }
    }
}
function Disable-Task($path, $name) {
    $t = Get-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction SilentlyContinue
    if (-not $t) { return }
    if (-not ($B.Tasks | Where-Object { $_.Path -eq $path -and $_.Name -eq $name })) { $B.Tasks += [pscustomobject]@{ Path = $path; Name = $name; State = [string]$t.State } }
    try { Disable-ScheduledTask -TaskPath $path -TaskName $name -ErrorAction Stop | Out-Null; Ok "attivita disattivata: $name" }
    catch { Warn "attivita protetta da Windows: $name (ignorata)" }
}
function Set-Reg($path, $name, $value, $type = 'DWord') {
    if (-not ($B.Registry | Where-Object { $_.Path -eq $path -and $_.Name -eq $name })) {
        $existed = $false; $old = $null
        if (Test-Path $path) { $k = Get-Item $path; if ($k.GetValueNames() -contains $name) { $existed = $true; $old = $k.GetValue($name) } }
        $B.Registry += [pscustomobject]@{ Path = $path; Name = $name; Existed = $existed; Value = $old; Type = $type }
    }
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    New-ItemProperty -Path $path -Name $name -Value $value -PropertyType $type -Force | Out-Null
    Ok "$path\$name = $value"
}

Write-Host "OTTIMIZZAZIONE PERMANENTE PER IL LIVE" -ForegroundColor Cyan
Write-Host "Per ogni gruppo premi INVIO (=Si) oppure N (=salta)."
Write-Host "Backup: $backupFile"

# ---------------------------------------------------------------- 0. Punto di ripristino
function New-RestorePoint {
    Title "Punto di ripristino di Windows"
    $drive = "$env:SystemDrive\"
    try { Enable-ComputerRestore -Drive $drive -ErrorAction Stop; Ok "Protezione sistema attiva su $drive" }
    catch { Warn "Impossibile attivare la Protezione sistema: $($_.Exception.Message)"; return $false }
    # Windows normalmente crea al massimo un punto ogni 24 ore: tolgo il limite solo per questa volta
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $k = Get-Item $key -ErrorAction SilentlyContinue
    $hadFreq = [bool]($k -and ($k.GetValueNames() -contains 'SystemRestorePointCreationFrequency'))
    $oldFreq = $null
    if ($hadFreq) { $oldFreq = $k.GetValue('SystemRestorePointCreationFrequency') }
    New-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -Value 0 -PropertyType DWord -Force | Out-Null
    $before = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
    Write-Host "  Creazione in corso (puo' richiedere 1-2 minuti)..."
    $created = $false
    try {
        Checkpoint-Computer -Description ("Prima di LiveTools " + (Get-Date -Format 'dd/MM/yyyy HH:mm')) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        $after = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue)
        if ($after.Count -gt $before) { $created = $true; Ok "punto di ripristino creato: $($after[-1].Description)" }
        else { Warn "Windows non ha creato il punto di ripristino" }
    } catch { Warn "punto di ripristino non creato: $($_.Exception.Message)" }
    finally {
        if ($hadFreq) { Set-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -Value $oldFreq }
        else { Remove-ItemProperty -Path $key -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
    }
    return $created
}

if ($GruppiSel.Count) { $wantRp = [bool]$PuntoRipristino }
else { $wantRp = Ask "Creo prima un punto di ripristino di Windows? (consigliato)" }
if ($wantRp) {
    if (-not (New-RestorePoint)) {
        if ($GruppiSel.Count) {
            Warn "Punto di ripristino non creato: NESSUNA modifica applicata."
            Stop-Transcript | Out-Null; exit 3
        }
        $r = Read-Host "Continuo comunque SENZA punto di ripristino? [s/N]"
        if ($r -notmatch '^[sS]') { Warn "Nessuna modifica applicata."; Stop-Transcript | Out-Null; exit 3 }
    }
}

# ---------------------------------------------------------------- 1. Telemetria
Title "1. Telemetria, diagnostica e inventario programmi"
Write-Host "Disattiva DiagTrack, Compatibility Appraiser, CEIP, segnalazione errori, feedback."
Write-Host "Sono i processi che partono appena il PC vede internet."
if (AskG 1) {
    Set-Svc DiagTrack Disabled
    Set-Svc dmwappushservice Disabled
    Set-Svc WerSvc Disabled
    Set-Svc PcaSvc Disabled
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' AllowTelemetry 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' DoNotShowFeedbackNotifications 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' AITEnable 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat' DisableInventory 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting' Disabled 1
    $ae = '\Microsoft\Windows\Application Experience\'
    Disable-Task $ae 'Microsoft Compatibility Appraiser'
    Disable-Task $ae 'ProgramDataUpdater'
    Disable-Task $ae 'PcaPatchDbTask'
    Disable-Task $ae 'StartupAppTask'
    Disable-Task '\Microsoft\Windows\Customer Experience Improvement Program\' 'Consolidator'
    Disable-Task '\Microsoft\Windows\Customer Experience Improvement Program\' 'UsbCeip'
    Disable-Task '\Microsoft\Windows\Windows Error Reporting\' 'QueueReporting'
    Disable-Task '\Microsoft\Windows\Feedback\Siuf\' 'DmClient'
    Disable-Task '\Microsoft\Windows\Feedback\Siuf\' 'DmClientOnScenarioDownload'
    Disable-Task '\Microsoft\Windows\Maintenance\' 'WinSAT'
    Disable-Task '\Microsoft\Windows\Power Efficiency Diagnostics\' 'AnalyzeSystem'
    Disable-Task '\Microsoft\Windows\Diagnosis\' 'Scheduled'
    Disable-Task '\Microsoft\Windows\Diagnosis\' 'RecommendedTroubleshootingScanner'
    Disable-Task '\Microsoft\Windows\Chkdsk\' 'ProactiveScan'
    Disable-Task '\Microsoft\Windows\Autochk\' 'Proxy'
    Save-Backup
}

# ---------------------------------------------------------------- 2. Windows Update
Title "2. Windows Update e Ottimizzazione recapito"
Write-Host "Niente download/installazioni automatiche e niente condivisione P2P."
Write-Host "Potrai sempre aggiornare a mano da Impostazioni > Windows Update."
if (AskG 2) {
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' NoAutoUpdate 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' AUOptions 2
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' ExcludeWUDriversInQualityUpdate 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' DODownloadMode 0
    Set-Svc DoSvc Manual
    $uo = '\Microsoft\Windows\UpdateOrchestrator\'
    Disable-Task $uo 'Schedule Scan'
    Disable-Task $uo 'Schedule Scan Static Task'
    Disable-Task $uo 'USO_UxBroker'
    Disable-Task $uo 'MusUx_UpdateInterval'
    Disable-Task $uo 'UpdateModelTask'
    Disable-Task $uo 'Report policies'
    Disable-Task '\Microsoft\Windows\WindowsUpdate\' 'Scheduled Start'
    Save-Backup
}

# ---------------------------------------------------------------- 3. Defender
Title "3. Defender: esclusioni per Cantabile/VST e niente scansioni pianificate"
Write-Host "La protezione in tempo reale resta attiva; Defender ignora pero' Cantabile,"
Write-Host "le cartelle dei plugin e i soundbank UVI (.ufs). Niente scansioni pianificate/di recupero."
if (AskG 3) {
    $p = Get-MpPreference
    if (-not $B.Defender.Orig) {
        $B.Defender.Orig = [pscustomobject]@{
            ScanScheduleDay = [int]$p.ScanScheduleDay
            DisableCatchupQuickScan = [bool]$p.DisableCatchupQuickScan
            DisableCatchupFullScan = [bool]$p.DisableCatchupFullScan
            ScanOnlyIfIdleEnabled = [bool]$p.ScanOnlyIfIdleEnabled
        }
    }
    $cand = @(
        "$env:ProgramFiles\Topten Software", "${env:ProgramFiles(x86)}\Topten Software",
        "$env:ProgramFiles\VSTPlugins", "$env:ProgramFiles\Steinberg\VSTPlugins",
        "$env:ProgramFiles\Common Files\VST3", "$env:ProgramFiles\Common Files\VST2",
        "$env:ProgramFiles\Common Files\CLAP", "${env:ProgramFiles(x86)}\VSTPlugins",
        "${env:ProgramFiles(x86)}\Steinberg\VSTPlugins", "$env:ProgramFiles\UVI",
        "$env:ProgramFiles\UVI Workstation", "$env:ProgramFiles\GG Audio",
        "$env:PUBLIC\Documents\UVI", "$env:APPDATA\Cantabile"
    )
    $paths = @($cand | Where-Object { Test-Path $_ })
    $procs = @('Cantabile.exe')
    Get-ChildItem "$env:ProgramFiles\Topten Software", "${env:ProgramFiles(x86)}\Topten Software" -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'Cantabile*' } | ForEach-Object { $procs += $_.Name }
    # Bome MIDI Translator e Camelot Pro (Audio Modeling): cartelle di installazione ed eseguibili
    $extraDirs = @(Get-ChildItem $env:ProgramFiles, ${env:ProgramFiles(x86)} -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'Bome*' -or $_.Name -like 'Camelot*' -or $_.Name -eq 'Audio Modeling' })
    foreach ($bd in $extraDirs) {
        $paths += $bd.FullName
        # percorso completo (non il solo nome: "java.exe" escluderebbe ogni Java del PC)
        # e niente runtime Java/updater inclusi nei pacchetti
        Get-ChildItem $bd.FullName -Recurse -Filter '*.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch 'unins|setup|install|^java|^jab|^unpack200|^keytool' -and $_.FullName -notmatch '\\(jre|jdk|java|runtime)[^\\]*\\' } |
            ForEach-Object { $procs += $_.FullName }
    }
    $procs = @($procs | Select-Object -Unique)
    # versione precedente: esclusioni per solo nome aggiunte da LiveTools (tranne Cantabile) -> rimosse
    $legacy = @($B.Defender.AddedProcesses | Where-Object { $_ -notmatch '\\' -and $_ -notlike 'Cantabile*' })
    if ($legacy.Count) {
        Remove-MpPreference -ExclusionProcess $legacy
        $B.Defender.AddedProcesses = @($B.Defender.AddedProcesses | Where-Object { $legacy -notcontains $_ })
        $legacy | ForEach-Object { Ok "esclusione per solo nome rimossa: $_" }
        $p = Get-MpPreference
    }
    $exts = @('ufs')

    $newPaths = @($paths | Where-Object { $p.ExclusionPath -notcontains $_ })
    $newProcs = @($procs | Where-Object { $p.ExclusionProcess -notcontains $_ })
    $newExts  = @($exts  | Where-Object { $p.ExclusionExtension -notcontains $_ })
    if ($newPaths.Count) { Add-MpPreference -ExclusionPath $newPaths; $B.Defender.AddedPaths = @($B.Defender.AddedPaths + $newPaths); $newPaths | ForEach-Object { Ok "esclusione cartella: $_" } }
    if ($newProcs.Count) { Add-MpPreference -ExclusionProcess $newProcs; $B.Defender.AddedProcesses = @($B.Defender.AddedProcesses + $newProcs); $newProcs | ForEach-Object { Ok "esclusione processo: $_" } }
    if ($newExts.Count)  { Add-MpPreference -ExclusionExtension $newExts; $B.Defender.AddedExtensions = @($B.Defender.AddedExtensions + $newExts); $newExts | ForEach-Object { Ok "esclusione estensione: .$_" } }
    try {
        Set-MpPreference -ScanScheduleDay 8 -DisableCatchupQuickScan $true -DisableCatchupFullScan $true -ScanOnlyIfIdleEnabled $true -ErrorAction Stop
        Ok "scansioni pianificate e di recupero disattivate"
    } catch { Warn "pianificazione Defender non modificabile: $($_.Exception.Message)" }
    Disable-Task '\Microsoft\Windows\Windows Defender\' 'Windows Defender Scheduled Scan'
    Write-Host "  Nota: se le librerie dei VST sono in un'altra cartella, aggiungila a mano in" -ForegroundColor Gray
    Write-Host "  Sicurezza di Windows > Protezione da virus > Esclusioni." -ForegroundColor Gray
    Save-Backup
}

# ---------------------------------------------------------------- 4. Servizi e Bluetooth
Title "4. Servizi inutili sul palco + Bluetooth (non usato)"
Write-Host "Disattiva: spooler di stampa, Bluetooth (servizio e scheda), SysMain,"
Write-Host "mappe, georilevazione, demo negozio, fax."
if (AskG 4) {
    foreach ($s in 'Spooler','bthserv','BTAGService','SysMain','MapsBroker','lfsvc','RetailDemo','Fax') { Set-Svc $s Disabled }
    Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.Status -eq 'OK' -and $_.FriendlyName -match 'Adapter|Realtek|Intel|Broadcom|Qualcomm' } | ForEach-Object {
            $B.Devices += [pscustomobject]@{ InstanceId = $_.InstanceId; Name = $_.FriendlyName }
            try { Disable-PnpDevice -InstanceId $_.InstanceId -Confirm:$false -ErrorAction Stop; Ok "dispositivo disattivato: $($_.FriendlyName)" }
            catch { Warn "dispositivo $($_.FriendlyName): $($_.Exception.Message)" }
        }
    Save-Backup
}

# ---------------------------------------------------------------- 5. Game DVR e app in background
Title "5. Game DVR / Game Bar e app in background"
if (AskG 5) {
    Set-Reg 'HKCU:\System\GameConfigStore' GameDVR_Enabled 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' AppCaptureEnabled 0
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' AllowGameDVR 0
    Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' GlobalUserDisabled 1
    Save-Backup
}

# ---------------------------------------------------------------- 6. File di paging
Title "6. File di paging"
$pfNow = Get-WmiObject Win32_PageFileSetting
if ($pfNow) {
    Write-Host "  File di paging gia' configurato: $($pfNow.Name) ($($pfNow.InitialSize)-$($pfNow.MaximumSize) MB). Nessuna modifica."
} else {
    Write-Host "Ora NON c'e' file di paging: se la RAM finisce (es. Ravenscroft + altri VST)"
    Write-Host "il programma si chiude di colpo. Creo un file FISSO di 6 GB sull'SSD ($env:SystemDrive)."
    if (AskG 6) {
        try {
            $cs = Get-WmiObject Win32_ComputerSystem -EnableAllPrivileges
            if ($cs.AutomaticManagedPagefile) { $cs.AutomaticManagedPagefile = $false; $null = $cs.Put() }
            $pfName = "$env:SystemDrive\pagefile.sys"
            $null = Set-WmiInstance -Class Win32_PageFileSetting -Arguments @{ Name = $pfName } -ErrorAction Stop
            $pf = Get-WmiObject Win32_PageFileSetting | Where-Object { $_.Name -eq $pfName }
            $pf.InitialSize = 6144; $pf.MaximumSize = 6144; $null = $pf.Put()
            $B.Pagefile = 'created'
            Ok "file di paging fisso 6144 MB su $pfName (attivo dopo il riavvio)"
        } catch { Warn "file di paging: $($_.Exception.Message)" }
        Save-Backup
    }
}

# ---------------------------------------------------------------- 7. Blocco totale Windows Update
Title "7. Blocco totale di Windows Update"
Write-Host "Windows Update spento per sempre: servizi e attivita di aggiornamento disattivati"
Write-Host "a ogni avvio da un'attivita che gira come SYSTEM (Windows a volte li riattiva)."
Write-Host "Si annulla con il ripristino."
if (AskG 7) {
    $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    Set-Reg "$wu\AU" NoAutoUpdate 1
    Set-Reg "$wu\AU" AUOptions 2
    Set-Reg "$wu\AU" UseWUServer 1
    Set-Reg $wu WUServer 'http://127.0.0.1:8531' 'String'
    Set-Reg $wu WUStatusServer 'http://127.0.0.1:8531' 'String'
    Set-Reg $wu UpdateServiceUrlAlternate 'http://127.0.0.1:8531' 'String'
    Set-Reg $wu DoNotConnectToWindowsUpdateInternetLocations 1
    Set-Reg $wu DisableWindowsUpdateAccess 1
    Set-Reg $wu SetDisableUXWUAccess 1
    Set-Reg $wu ExcludeWUDriversInQualityUpdate 1
    Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' DODownloadMode 0
    $src = Join-Path $PSScriptRoot 'blocca-update.ps1'
    if (-not (Test-Path $src)) { Warn "manca ${src} - sezione saltata" }
    else {
        Copy-Item $src $bloccaScript -Force
        $n = 'LiveTools-BloccaUpdate'
        $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$bloccaScript`""
        $tr = New-ScheduledTaskTrigger -AtStartup
        $pr = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $st = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
        Register-ScheduledTask -TaskName $n -Action $a -Trigger $tr -Principal $pr -Settings $st -Force | Out-Null
        Add-StartupTask $n
        Ok "attivita di avvio installata: $n"
        Save-Backup
        Write-Host "  Primo blocco adesso (come SYSTEM)..."
        $before = 0; if (Test-Path $bloccaLog) { $before = @(Get-Content $bloccaLog).Count }
        Start-ScheduledTask -TaskName $n
        Wait-Task $n
        Show-BloccaLog $before
    }
    Save-Backup
}

# ---------------------------------------------------------------- 8. Scelta modalita all'avvio
Title "8. Scelta LIVE / INTERNET a ogni accesso"
Write-Host "All'accesso a Windows compare una finestra: LIVE, INTERNET o non cambiare."
Write-Host "Se non scegli nulla, dopo 60 secondi parte la modalita LIVE."
if (AskG 8) {
    $src = Join-Path $PSScriptRoot 'scelta-avvio.ps1'
    if (-not (Test-Path $src)) { Warn "manca ${src} - sezione saltata" }
    else {
        $n = 'LiveTools-SceltaAvvio'
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        # con LiveTools.exe nessuna console compare all'accesso (powershell -WindowStyle Hidden lampeggia)
        $launcher = Join-Path $PSScriptRoot 'LiveTools.exe'
        if (Test-Path $launcher) { $a = New-ScheduledTaskAction -Execute $launcher -Argument '/scelta' -WorkingDirectory $PSScriptRoot }
        else { $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$src`"" }
        $tr = New-ScheduledTaskTrigger -AtLogOn -User $user
        $pr = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
        $st = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
        Register-ScheduledTask -TaskName $n -Action $a -Trigger $tr -Principal $pr -Settings $st -Force | Out-Null
        Add-StartupTask $n
        Ok "finestra di scelta installata per ${user}"
        Write-Host "  Usa i file nella cartella ${PSScriptRoot} - se sposti LiveTools, riapplica questa sezione." -ForegroundColor Gray
        Save-Backup
    }
}

# ---------------------------------------------------------------- 9. Manutenzione automatica e OneDrive all'avvio
Title "9. Manutenzione automatica e OneDrive all'avvio"
Write-Host "Windows avvia la manutenzione (Defender, .NET NGEN...) quando crede il PC inattivo:"
Write-Host "le note MIDI non contano come uso del PC, quindi puo' partire durante il live."
Write-Host "Toglie anche OneDriveSetup dai programmi all'avvio."
if (AskG 9) {
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance' MaintenanceDisabled 1
    $wd = '\Microsoft\Windows\Windows Defender\'
    Disable-Task $wd 'Windows Defender Cache Maintenance'
    Disable-Task $wd 'Windows Defender Cleanup'
    Disable-Task $wd 'Windows Defender Verification'
    $nf = '\Microsoft\Windows\.NET Framework\'
    Disable-Task $nf '.NET Framework NGEN v4.0.30319'
    Disable-Task $nf '.NET Framework NGEN v4.0.30319 64'
    $runKeys = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
                 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')
    foreach ($sid in '.DEFAULT', 'S-1-5-19', 'S-1-5-20') { $runKeys += "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Run" }
    $found = $false
    foreach ($rk in $runKeys) {
        $k = Get-Item $rk -ErrorAction SilentlyContinue
        if (-not $k) { continue }
        foreach ($vn in $k.GetValueNames()) {
            if ($vn -like 'OneDriveSetup*' -or [string]$k.GetValue($vn) -match 'OneDriveSetup\.exe') {
                $found = $true
                if (-not ($B.Registry | Where-Object { $_.Path -eq $rk -and $_.Name -eq $vn })) {
                    $B.Registry += [pscustomobject]@{ Path = $rk; Name = $vn; Existed = $true; Value = [string]$k.GetValue($vn, $null, 'DoNotExpandEnvironmentNames'); Type = [string]$k.GetValueKind($vn) }
                }
                try { Remove-ItemProperty -Path $rk -Name $vn -ErrorAction Stop; Ok "avvio rimosso: $vn ($rk)" }
                catch { Warn "avvio ${vn}: $($_.Exception.Message)" }
            }
        }
    }
    if (-not $found) { Ok "OneDriveSetup non presente all'avvio" }
    Save-Backup
}

Write-Host ""
Write-Host "FATTO. Riavvia il computer per rendere effettive tutte le modifiche." -ForegroundColor Cyan
Write-Host "Backup salvato in: $backupFile"
Write-Host "Log: $log"
Stop-Transcript | Out-Null
