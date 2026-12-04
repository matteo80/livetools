# Blocco totale di Windows Update - eseguito come SYSTEM dall'attivita "LiveTools-BloccaUpdate"
# a ogni avvio (Windows a volte riattiva i servizi: qui vengono rimessi a posto).
# Lo installa/rimuove ottimizza-permanente.ps1 (sezione 7). Non lanciarlo a mano.
#   (nessun parametro) : disattiva servizi e attivita di aggiornamento
#   -Ripristina        : riporta servizi e attivita allo stato salvato al primo blocco

param([switch]$Ripristina)
$ErrorActionPreference = 'Continue'
$dir  = Join-Path $env:ProgramData 'LiveOptimizer'
$orig = Join-Path $dir 'update-originali.json'
$log  = Join-Path $dir 'blocca-update.log'
$out  = New-Object System.Collections.ArrayList
function L($t) { [void]$out.Add(("{0:dd/MM/yyyy HH:mm:ss}  {1}" -f (Get-Date), $t)) }

$services  = 'wuauserv', 'UsoSvc', 'WaaSMedicSvc', 'DoSvc'
$taskPaths = '\Microsoft\Windows\UpdateOrchestrator\', '\Microsoft\Windows\WindowsUpdate\', '\Microsoft\Windows\WaaSMedic\'
$svcKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\'

L ("utente: {0}  modo: {1}" -f [Security.Principal.WindowsIdentity]::GetCurrent().Name, $(if ($Ripristina) { 'RIPRISTINA' } else { 'BLOCCA' }))

if ($Ripristina) {
    if (-not (Test-Path $orig)) { L "nessuno stato originale salvato: niente da ripristinare" }
    else {
        $o = Get-Content $orig -Raw | ConvertFrom-Json
        foreach ($s in @($o.Services)) {
            try { Set-ItemProperty ($svcKey + $s.Name) -Name Start -Value ([int]$s.Start) -ErrorAction Stop; L "servizio $($s.Name) -> Start=$($s.Start)" }
            catch { L "!! servizio $($s.Name): $($_.Exception.Message)" }
        }
        foreach ($t in @($o.Tasks)) {
            if ($t.State -eq 'Disabled') { continue }
            try { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop | Out-Null; L "attivita riattivata: $($t.Name)" }
            catch { L "!! attivita $($t.Name): $($_.Exception.Message)" }
        }
        Move-Item $orig ($orig -replace '\.json$', ("-ripristinato-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".json")) -Force
    }
}
else {
    # stato originale: salvato solo la prima volta, cosi' il ripristino torna a com'era prima di LiveTools
    if (-not (Test-Path $orig)) {
        $o = [ordered]@{ Services = @(); Tasks = @() }
        foreach ($n in $services) {
            $k = Get-Item ($svcKey + $n) -ErrorAction SilentlyContinue
            if ($k) { $o.Services += [pscustomobject]@{ Name = $n; Start = [int]$k.GetValue('Start') } }
        }
        foreach ($p in $taskPaths) {
            Get-ScheduledTask -TaskPath $p -ErrorAction SilentlyContinue | ForEach-Object {
                $o.Tasks += [pscustomobject]@{ Path = $_.TaskPath; Name = $_.TaskName; State = [string]$_.State }
            }
        }
        $o | ConvertTo-Json -Depth 4 | Set-Content $orig -Encoding UTF8
        L "stato originale salvato in $orig"
    }
    foreach ($n in $services) {
        if (-not (Test-Path ($svcKey + $n))) { continue }
        Stop-Service -Name $n -Force -ErrorAction SilentlyContinue
        try {
            $cur = (Get-Item ($svcKey + $n)).GetValue('Start')
            if ($cur -ne 4) { Set-ItemProperty ($svcKey + $n) -Name Start -Value 4 -ErrorAction Stop; L "servizio $n disattivato (era Start=$cur)" }
            else { L "servizio $n gia' disattivato" }
        } catch { L "!! servizio ${n}: $($_.Exception.Message)" }
    }
    foreach ($p in $taskPaths) {
        Get-ScheduledTask -TaskPath $p -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object {
            try { Disable-ScheduledTask -TaskPath $_.TaskPath -TaskName $_.TaskName -ErrorAction Stop | Out-Null; L "attivita disattivata: $($_.TaskName)" }
            catch { L "!! attivita $($_.TaskName): $($_.Exception.Message)" }
        }
    }
    L "fine"
}

# log breve: solo le ultime 200 righe
$old = @(); if (Test-Path $log) { $old = @(Get-Content $log) }
@($old + $out) | Select-Object -Last 200 | Set-Content $log -Encoding UTF8
