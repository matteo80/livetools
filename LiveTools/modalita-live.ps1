# Modalita LIVE / INTERNET per il laptop
#  -Modo Live     : disattiva Wi-Fi, webcam, GPU NVIDIA (ibrida), audio integrato,
#                   batteria ACPI (solo se collegato alla corrente), mette offline l'HDD,
#                   ferma i servizi di aggiornamento.
#  -Modo Internet : riattiva esattamente cio' che e' stato disattivato.
# Stato salvato in C:\ProgramData\LiveOptimizer\stato-live.json
# Eseguire come Amministratore (usare i file .bat).

param([Parameter(Mandatory = $true)][ValidateSet('Live', 'Internet')][string]$Modo, [string]$Escludi = '')
$Esc = @($Escludi -split '[,; ]' | Where-Object { $_ })

# Impostazioni (metti $false per non toccare un elemento)
$DisattivaWiFi        = $Esc -notcontains 'WiFi'
$DisattivaWebcam      = $Esc -notcontains 'Webcam'
$DisattivaGpuNvidia   = $Esc -notcontains 'GPU'
$DisattivaAudioIntegr = $Esc -notcontains 'Audio'
$DisattivaBatteria    = $Esc -notcontains 'Batteria'
$HddOffline           = $Esc -notcontains 'HDD'

$stateDir = Join-Path $env:ProgramData 'LiveOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$stateFile = Join-Path $stateDir 'stato-live.json'

function Ok($t)   { Write-Host "  OK  $t" -ForegroundColor Green }
function Warn($t) { Write-Host "  !!  $t" -ForegroundColor Yellow }

if ($Modo -eq 'Live') {
    Write-Host "=== MODALITA LIVE ===" -ForegroundColor Cyan
    $state = [ordered]@{ Devices = @(); Disks = @() }
    if (Test-Path $stateFile) {
        $old = Get-Content $stateFile -Raw | ConvertFrom-Json
        $state.Devices = @($old.Devices | Where-Object { $_ }); $state.Disks = @($old.Disks | Where-Object { $null -ne $_ })
    }

    $dev = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'OK' }
    $targets = @()
    if ($DisattivaWiFi) {
        $targets += $dev | Where-Object { $_.Class -eq 'Net' -and $_.FriendlyName -match 'Wi-?Fi|Wireless|WLAN|802\.11' -and $_.FriendlyName -notmatch 'Virtual|Direct|Miniport' }
    }
    if ($DisattivaWebcam) {
        $targets += $dev | Where-Object { $_.Class -in 'Camera', 'Image' -and $_.FriendlyName -match 'Cam|Truevision|Webcam|HD Video|Integrated' -and $_.FriendlyName -notmatch 'DeskJet|Scan|Print' }
    }
    if ($DisattivaGpuNvidia) {
        $disp = @($dev | Where-Object Class -eq 'Display')
        if (($disp | Where-Object { $_.FriendlyName -match 'Intel' }) -and $disp.Count -gt 1) {
            $targets += $disp | Where-Object { $_.FriendlyName -match 'NVIDIA|GeForce|Radeon|AMD' }
        }
    }
    if ($DisattivaAudioIntegr) {
        $targets += $dev | Where-Object { $_.Class -eq 'MEDIA' -and $_.FriendlyName -match '^(Realtek High Definition Audio|Realtek Audio|Dispositivo High Definition Audio|High Definition Audio Device|NVIDIA Virtual Audio|NVIDIA High Definition Audio|Intel\(R\) Display Audio)' }
    }
    if ($DisattivaBatteria) {
        $bat = Get-CimInstance Win32_Battery
        if ($bat -and $bat.BatteryStatus -eq 2) {
            $targets += $dev | Where-Object { $_.Class -eq 'Battery' -and $_.FriendlyName -match 'ACPI' -and $_.FriendlyName -notmatch 'Scheda AC|AC Adapter' }
        } elseif ($bat) {
            Warn "Il portatile NON e' collegato alla corrente: batteria ACPI lasciata attiva."
        }
    }

    foreach ($d in $targets) {
        try {
            Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop
            if (-not ($state.Devices | Where-Object { $_.InstanceId -eq $d.InstanceId })) {
                $state.Devices += [pscustomobject]@{ InstanceId = $d.InstanceId; Name = $d.FriendlyName }
            }
            Ok "disattivato: $($d.FriendlyName)"
        } catch { Warn "non disattivabile: $($d.FriendlyName) - $($_.Exception.Message)" }
    }

    if ($HddOffline) {
        $sysDisk = (Get-Partition -DriveLetter $env:SystemDrive.Substring(0, 1)).DiskNumber
        $pfDrives = @(Get-CimInstance Win32_PageFileSetting | ForEach-Object { $_.Name.Substring(0, 1) })
        foreach ($pd in (Get-PhysicalDisk | Where-Object { $_.MediaType -eq 'HDD' -and $_.BusType -ne 'USB' })) {
            $disk = Get-Disk -Number $pd.DeviceId
            $letters = @(Get-Partition -DiskNumber $disk.Number | Where-Object DriveLetter | ForEach-Object { [string]$_.DriveLetter })
            if ($disk.IsBoot -or $disk.IsSystem -or $disk.Number -eq $sysDisk -or ($letters | Where-Object { $pfDrives -contains $_ })) {
                Warn "disco $($pd.FriendlyName) contiene sistema o file di paging: lasciato online"; continue
            }
            if ($disk.IsOffline) { continue }
            try {
                Set-Disk -Number $disk.Number -IsOffline $true -ErrorAction Stop
                if ($state.Disks -notcontains $disk.Number) { $state.Disks += $disk.Number }
                Ok "HDD messo offline: $($pd.FriendlyName) ($($letters -join ', '):) - fermo e silenzioso"
            } catch { Warn "HDD $($pd.FriendlyName): $($_.Exception.Message)" }
        }
    }

    foreach ($s in 'wuauserv', 'UsoSvc', 'BITS', 'DoSvc', 'WSearch', 'SysMain') {
        Stop-Service -Name $s -Force -ErrorAction SilentlyContinue
    }
    Ok "servizi di aggiornamento fermati per questa sessione"

    $state | ConvertTo-Json -Depth 4 | Set-Content $stateFile -Encoding UTF8
    Write-Host ""
    Write-Host "Checklist prima di suonare:" -ForegroundColor Cyan
    Write-Host "  - alimentatore collegato"
    Write-Host "  - scheda audio e tastiera MIDI direttamente sulle porte del laptop (no hub)"
    Write-Host "  - in Cantabile: driver ASIO della scheda (UMC/Soundcraft), buffer provato a casa"
    Write-Host "  - per tornare online: 'modalita-INTERNET.bat'"
}
else {
    Write-Host "=== MODALITA INTERNET ===" -ForegroundColor Cyan
    if (-not (Test-Path $stateFile)) { Warn "Nessuno stato salvato: niente da riattivare."; return }
    $state = Get-Content $stateFile -Raw | ConvertFrom-Json
    foreach ($n in @($state.Disks | Where-Object { $null -ne $_ })) {
        try { Set-Disk -Number $n -IsOffline $false -ErrorAction Stop; Ok "HDD (disco $n) di nuovo online" }
        catch { Warn "disco ${n}: $($_.Exception.Message)" }
    }
    foreach ($d in @($state.Devices | Where-Object { $_ })) {
        try { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop; Ok "riattivato: $($d.Name)" }
        catch { Warn "non riattivabile: $($d.Name) - $($_.Exception.Message)" }
    }
    Remove-Item $stateFile
    Write-Host ""
    Write-Host "Consiglio: in Impostazioni > Rete > Wi-Fi > (rete) attiva 'Connessione a consumo'" -ForegroundColor Gray
    Write-Host "per ridurre download in background quando sei collegato." -ForegroundColor Gray
}
