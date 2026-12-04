# LiveTools - interfaccia grafica per ottimizzare il laptop per il live
# Avvio: doppio clic su "LiveTools.bat" (chiede i permessi di Amministratore)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# ------------------------------------------------------------------ permessi
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ErrorAction Stop `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    } catch {
        [Windows.Forms.MessageBox]::Show("Per usare LiveTools servono i permessi di Amministratore.", "LiveTools", 'OK', 'Warning') | Out-Null
    }
    exit
}

[Windows.Forms.Application]::EnableVisualStyles()
$root      = $PSScriptRoot
$stateDir  = Join-Path $env:ProgramData 'LiveOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$liveState = Join-Path $stateDir 'stato-live.json'
$backup    = Join-Path $stateDir 'backup-permanente.json'
$settings  = Join-Path $stateDir 'gui-impostazioni.json'
$oemEnc    = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)

$fNormal = New-Object Drawing.Font('Segoe UI', 9.5)
$fBold   = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
$fTitle  = New-Object Drawing.Font('Segoe UI', 13, [Drawing.FontStyle]::Bold)
$fBig    = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold)
$fSmall  = New-Object Drawing.Font('Segoe UI', 8.5)
$fMono   = New-Object Drawing.Font('Consolas', 9)
$cGray   = [Drawing.Color]::FromArgb(95, 95, 95)
$cGreen  = [Drawing.Color]::FromArgb(25, 120, 60)
$cBlue   = [Drawing.Color]::FromArgb(30, 90, 160)

function New-Label($text, $x, $y, $w, $h, $font = $fNormal, $color = $null) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.Font = $font
    $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h)
    if ($color) { $l.ForeColor = $color }
    return $l
}
function New-Button($text, $x, $y, $w, $h, $font = $fNormal) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Font = $font
    $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, $h)
    return $b
}
function New-Check($text, $x, $y, $w, $tag) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $text; $c.Font = $fBold; $c.Checked = $true; $c.Tag = $tag
    $c.Location = New-Object Drawing.Point($x, $y); $c.Size = New-Object Drawing.Size($w, 24)
    return $c
}

# ------------------------------------------------------------------ finestra
$form = New-Object Windows.Forms.Form
$form.Text = 'LiveTools - laptop per il live'
$form.ClientSize = New-Object Drawing.Size(900, 650)
$form.MinimumSize = New-Object Drawing.Size(860, 600)
$form.StartPosition = 'CenterScreen'
$form.Font = $fNormal
$icoFile = Join-Path $root 'LiveTools.ico'
if (Test-Path $icoFile) { try { $form.Icon = New-Object Drawing.Icon($icoFile) } catch {} }

$statusStrip = New-Object Windows.Forms.StatusStrip
$statusLabel = New-Object Windows.Forms.ToolStripStatusLabel
$statusLabel.Text = 'Pronto'
[void]$statusStrip.Items.Add($statusLabel)

$logBox = New-Object Windows.Forms.TextBox
$logBox.Multiline = $true; $logBox.ReadOnly = $true; $logBox.ScrollBars = 'Vertical'
$logBox.Dock = 'Bottom'; $logBox.Height = 140; $logBox.Font = $fMono
$logBox.BackColor = [Drawing.Color]::FromArgb(30, 30, 30); $logBox.ForeColor = [Drawing.Color]::Gainsboro

$tabs = New-Object Windows.Forms.TabControl
$tabs.Dock = 'Fill'; $tabs.Padding = New-Object Drawing.Point(14, 5)

$form.Controls.Add($tabs); $form.Controls.Add($logBox); $form.Controls.Add($statusStrip)
$tabs.BringToFront()

function Log($t) { $logBox.AppendText($t + "`r`n") }

# ------------------------------------------------------------------ esecuzione script
$script:job = $null
$script:actionButtons = New-Object System.Collections.ArrayList
$timer = New-Object Windows.Forms.Timer
$timer.Interval = 250

function Set-Busy($busy) {
    foreach ($b in $script:actionButtons) { $b.Enabled = -not $busy }
    if ($busy) { $statusLabel.Text = 'Operazione in corso... attendi'; $form.Cursor = [Windows.Forms.Cursors]::WaitCursor }
    else       { $statusLabel.Text = 'Pronto'; $form.Cursor = [Windows.Forms.Cursors]::Default }
}
function Start-Tool($file, $arguments, [scriptblock]$onDone) {
    if ($script:job) { return }
    $out = [IO.Path]::GetTempFileName(); $err = [IO.Path]::GetTempFileName()
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $root $file)`" $arguments"
    Log ""; Log ">>> $file $arguments"
    $p = Start-Process powershell.exe -ArgumentList $argLine -RedirectStandardOutput $out -RedirectStandardError $err -NoNewWindow -PassThru
    $null = $p.Handle
    $script:job = @{ Proc = $p; Out = $out; Err = $err; Pos = 0; OnDone = $onDone }
    Set-Busy $true
    $timer.Start()
}
function Read-NewOutput {
    $j = $script:job
    $fs = New-Object IO.FileStream($j.Out, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        if ($fs.Length -gt $j.Pos) {
            [void]$fs.Seek($j.Pos, [IO.SeekOrigin]::Begin)
            $buf = New-Object byte[] ($fs.Length - $j.Pos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $j.Pos += $n
            $txt = $oemEnc.GetString($buf, 0, $n) -replace "(?<!`r)`n", "`r`n"
            $logBox.AppendText($txt)
        }
    } finally { $fs.Close() }
}
$timer.Add_Tick({
    if (-not $script:job) { $timer.Stop(); return }
    Read-NewOutput
    if ($script:job.Proc.HasExited) {
        $timer.Stop()
        Read-NewOutput
        $e = Get-Content $script:job.Err -Raw
        if ($e) { Log "ERRORI:"; Log $e }
        Remove-Item $script:job.Out, $script:job.Err -ErrorAction SilentlyContinue
        $script:lastExit = $script:job.Proc.ExitCode
        $cb = $script:job.OnDone
        $script:job = $null
        Set-Busy $false
        Log "--- fine ---"
        if ($cb) { & $cb }
    }
})

# ================================================================== TAB 1: MODALITA LIVE
$tabLive = New-Object Windows.Forms.TabPage
$tabLive.Text = 'Modalità Live'; $tabLive.AutoScroll = $true; $tabLive.Padding = New-Object Windows.Forms.Padding(10)
$tabs.TabPages.Add($tabLive)

$lblState = New-Label '' 20 15 840 30 $fTitle
$tabLive.Controls.Add($lblState)
function Update-LiveState {
    if (Test-Path $liveState) {
        $lblState.Text = 'Stato attuale:  MODALITÀ LIVE attiva'; $lblState.ForeColor = $cGreen
    } else {
        $lblState.Text = 'Stato attuale:  normale (Wi-Fi e dispositivi attivi)'; $lblState.ForeColor = $cGray
    }
}

$grpLive = New-Object Windows.Forms.GroupBox
$grpLive.Text = 'In modalità LIVE disattiva:'; $grpLive.Font = $fNormal
$grpLive.Location = New-Object Drawing.Point(20, 55); $grpLive.Size = New-Object Drawing.Size(440, 345)
$tabLive.Controls.Add($grpLive)

$liveItems = @(
    @('WiFi',     'Wi-Fi',                          'Il driver Realtek causa picchi di latenza'),
    @('Webcam',   'Webcam',                         'Non serve sul palco'),
    @('GPU',      'Scheda video NVIDIA 820M',       'Lo schermo resta sulla grafica Intel'),
    @('Audio',    'Audio integrato (Realtek/HDMI)', 'Usi solo la scheda audio esterna'),
    @('Batteria', 'Driver batteria ACPI',           "Solo se l'alimentatore è collegato"),
    @('HDD',      'Disco meccanico D: offline',     'Fermo e silenzioso. C: ed E: non vengono toccati')
)
$liveChecks = @()
$y = 25
foreach ($it in $liveItems) {
    $c = New-Check $it[1] 15 $y 410 $it[0]
    $grpLive.Controls.Add($c); $liveChecks += $c
    $grpLive.Controls.Add((New-Label $it[2] 35 ($y + 24) 395 20 $fSmall $cGray))
    $y += 52
}
if (Test-Path $settings) {
    $saved = Get-Content $settings -Raw | ConvertFrom-Json
    foreach ($c in $liveChecks) { if (@($saved.LiveEscludi) -contains $c.Tag) { $c.Checked = $false } }
}

$btnLive = New-Button "ATTIVA MODALITÀ LIVE`r`n(prima di suonare)" 490 65 360 80 $fBig
$btnLive.BackColor = [Drawing.Color]::FromArgb(220, 240, 225); $btnLive.ForeColor = $cGreen
$btnNet = New-Button "MODALITÀ INTERNET`r`n(riattiva tutto)" 490 160 360 80 $fBig
$btnNet.BackColor = [Drawing.Color]::FromArgb(222, 234, 248); $btnNet.ForeColor = $cBlue
$tabLive.Controls.Add($btnLive); $tabLive.Controls.Add($btnNet)
[void]$script:actionButtons.Add($btnLive); [void]$script:actionButtons.Add($btnNet)

$checklist = "Prima di suonare:`r`n" +
    "  •  alimentatore collegato`r`n" +
    "  •  scheda audio e USB-MIDI collegate PRIMA di aprire Cantabile,`r`n     sempre nelle stesse porte (no hub)`r`n" +
    "  •  Cantabile sul driver ASIO della scheda, buffer già provato`r`n" +
    "  •  prova di qualche minuto con la patch più pesante"
$tabLive.Controls.Add((New-Label $checklist 490 260 380 120 $fNormal $cGray))

$btnLive.Add_Click({
    $esc = @($liveChecks | Where-Object { -not $_.Checked } | ForEach-Object { $_.Tag })
    @{ LiveEscludi = $esc } | ConvertTo-Json | Set-Content $settings -Encoding UTF8
    $arg = '-Modo Live'
    if ($esc.Count) { $arg += ' -Escludi ' + ($esc -join ',') }
    Start-Tool 'modalita-live.ps1' $arg { Update-LiveState }
})
$btnNet.Add_Click({ Start-Tool 'modalita-live.ps1' '-Modo Internet' { Update-LiveState } })

# ================================================================== TAB 2: OTTIMIZZAZIONE
$tabOpt = New-Object Windows.Forms.TabPage
$tabOpt.Text = 'Ottimizzazione permanente'; $tabOpt.AutoScroll = $true
$tabs.TabPages.Add($tabOpt)

$tabOpt.Controls.Add((New-Label "Scegli le sezioni da applicare. Lo stato originale viene salvato e può essere ripristinato in qualsiasi momento." 20 12 840 22 $fNormal $cGray))

$optItems = @(
    @(1, 'Telemetria e diagnostica',          'Disattiva DiagTrack, Compatibility Appraiser, CEIP, segnalazione errori e scansione proattiva dei dischi: sono i processi che partono appena il PC vede internet.'),
    @(2, 'Windows Update',                    'Niente download/installazioni automatiche e niente condivisione P2P. Puoi sempre aggiornare a mano da Impostazioni.'),
    @(3, 'Defender: esclusioni e scansioni',  'Esclude Cantabile, Camelot, Bome, cartelle dei VST e soundbank UVI. Niente scansioni pianificate; la protezione in tempo reale resta attiva.'),
    @(4, 'Servizi inutili + Bluetooth',       'Disattiva spooler di stampa, Bluetooth (servizio e scheda), SysMain, mappe, georilevazione, fax.'),
    @(5, 'Game DVR e app in background',      'Disattiva la registrazione di gioco Xbox e le app che girano in background.'),
    @(6, 'File di paging da 6 GB sull''SSD',  'Evita che Ravenscroft si chiuda di colpo se la RAM finisce. Non fa nulla se un file di paging esiste già.'),
    @(7, 'Blocco totale di Windows Update',   'Windows Update spento per sempre: un''attività all''avvio (come SYSTEM) rimette a posto servizi e attività se Windows li riattiva.'),
    @(8, 'Scelta LIVE / INTERNET all''accesso', 'A ogni accesso a Windows compare una finestra per scegliere la modalità. Senza scelta, dopo 60 secondi parte LIVE.'),
    @(9, 'Manutenzione automatica e OneDrive', 'Windows non avvia più la manutenzione (Defender, .NET) quando crede il PC inattivo: le note MIDI non contano. Toglie OneDriveSetup dall''avvio.')
)
$optChecks = @()
$y = 38
foreach ($it in $optItems) {
    $c = New-Check ("{0}.  {1}" -f $it[0], $it[1]) 20 $y 840 $it[0]
    $tabOpt.Controls.Add($c); $optChecks += $c
    $tabOpt.Controls.Add((New-Label $it[2] 42 ($y + 23) 820 22 $fSmall $cGray))
    $y += 46
}
$lblBackup = New-Label '' 20 ($y + 2) 840 20 $fSmall $cGray
$tabOpt.Controls.Add($lblBackup)
function Update-BackupState {
    if (Test-Path $backup) { $lblBackup.Text = "Backup presente (" + (Get-Item $backup).LastWriteTime.ToString('dd/MM/yyyy HH:mm') + "): le modifiche applicate si possono annullare con 'Ripristina tutto'." }
    else { $lblBackup.Text = 'Nessuna modifica applicata finora.' }
}

$chkRp = New-Check 'Crea prima un punto di ripristino di Windows (consigliato, attiva la Protezione sistema su C: se spenta)' 20 ($y + 24) 840 'rp'
$chkRp.Font = $fNormal
$tabOpt.Controls.Add($chkRp)
$y += 54
$btnApply   = New-Button 'Applica le sezioni selezionate' 20 $y 260 36 $fBold
$btnRestore = New-Button "Ripristina tutto com'era" 295 $y 220 36
$btnFolder  = New-Button 'Apri cartella backup e log' 530 $y 220 36
$tabOpt.Controls.AddRange(@($btnApply, $btnRestore, $btnFolder))
[void]$script:actionButtons.Add($btnApply); [void]$script:actionButtons.Add($btnRestore)

function Ask-Reboot($msg) {
    $r = [Windows.Forms.MessageBox]::Show("$msg`r`n`r`nVuoi riavviare adesso?", 'LiveTools', 'YesNo', 'Question')
    if ($r -eq 'Yes') { Restart-Computer -Force }
}
$btnApply.Add_Click({
    $sel = @($optChecks | Where-Object Checked | ForEach-Object { $_.Tag })
    if (-not $sel.Count) { [Windows.Forms.MessageBox]::Show('Nessuna sezione selezionata.', 'LiveTools') | Out-Null; return }
    $r = [Windows.Forms.MessageBox]::Show("Applico le sezioni: $($sel -join ', ')?", 'LiveTools', 'OKCancel', 'Question')
    if ($r -ne 'OK') { return }
    Invoke-Optimize $sel $chkRp.Checked
})
function Invoke-Optimize($sel, $withRp) {
    $script:optSel = $sel
    $a = "-Gruppi " + ($sel -join ',')
    if ($withRp) { $a += ' -PuntoRipristino' }
    Start-Tool 'ottimizza-permanente.ps1' $a {
        Update-BackupState
        if ($script:lastExit -eq 3) {
            $r = [Windows.Forms.MessageBox]::Show("Non sono riuscito a creare il punto di ripristino, quindi NON ho applicato nessuna modifica.`r`n(Il motivo è scritto nel riquadro in basso.)`r`n`r`nVuoi applicare comunque le modifiche senza punto di ripristino?`r`nIl backup di LiveTools viene creato in ogni caso.", 'LiveTools', 'YesNo', 'Warning')
            if ($r -eq 'Yes') { Invoke-Optimize $script:optSel $false }
            return
        }
        Ask-Reboot 'Ottimizzazione completata. Per rendere effettive le modifiche serve un riavvio.'
    }
}
$btnRestore.Add_Click({
    if (-not (Test-Path $backup)) { [Windows.Forms.MessageBox]::Show('Non c''è nessun backup da ripristinare.', 'LiveTools') | Out-Null; return }
    $r = [Windows.Forms.MessageBox]::Show('Riporto tutte le impostazioni allo stato originale?', 'LiveTools', 'OKCancel', 'Warning')
    if ($r -ne 'OK') { return }
    Start-Tool 'ottimizza-permanente.ps1' '-Ripristina' {
        Update-BackupState
        Ask-Reboot 'Ripristino completato.'
    }
})
$btnFolder.Add_Click({ Start-Process explorer.exe $stateDir })

# ================================================================== TAB 3: DIAGNOSTICA
$tabDiag = New-Object Windows.Forms.TabPage
$tabDiag.Text = 'Diagnostica e strumenti'; $tabDiag.AutoScroll = $true
$tabs.TabPages.Add($tabDiag)

$tabDiag.Controls.Add((New-Label 'Diagnostica (sola lettura)' 20 15 400 24 $fBold))
$tabDiag.Controls.Add((New-Label "Controlla risparmio energia, servizi, telemetria, Defender, dispositivi e programmi all'avvio. Non modifica nulla: salva un report di testo nella cartella di LiveTools." 20 40 840 40 $fNormal $cGray))
$btnDiag   = New-Button 'Esegui diagnostica' 20 85 200 36 $fBold
$btnReport = New-Button 'Apri ultimo report' 235 85 200 36
$btnLink   = New-Button 'Crea collegamento sul Desktop' 450 85 250 36
$tabDiag.Controls.AddRange(@($btnDiag, $btnReport, $btnLink))
$btnLink.Add_Click({
    $exeFile = Join-Path $root 'LiveTools.exe'
    if (-not (Test-Path $exeFile)) { [Windows.Forms.MessageBox]::Show("Non trovo LiveTools.exe in $root", 'LiveTools') | Out-Null; return }
    try {
        $sh = New-Object -ComObject WScript.Shell
        $dest = @(
            (Join-Path ([Environment]::GetFolderPath('Desktop')) 'LiveTools.lnk'),
            (Join-Path ([Environment]::GetFolderPath('CommonPrograms')) 'LiveTools.lnk')
        )
        foreach ($d in $dest) {
            $lnk = $sh.CreateShortcut($d)
            $lnk.TargetPath = $exeFile; $lnk.WorkingDirectory = $root
            $lnk.IconLocation = "$exeFile,0"; $lnk.Description = 'LiveTools - laptop per il live'
            $lnk.Save()
        }
        $msg = 'Collegamento creato sul Desktop e nel menu Start.'
        Log $msg; [Windows.Forms.MessageBox]::Show($msg, 'LiveTools') | Out-Null
    } catch { [Windows.Forms.MessageBox]::Show("Collegamento non creato: $($_.Exception.Message)", 'LiveTools', 'OK', 'Warning') | Out-Null }
})
[void]$script:actionButtons.Add($btnDiag)
$btnDiag.Add_Click({ Start-Tool 'diagnostica-live.ps1' '' $null })
$btnReport.Add_Click({
    $r = Get-ChildItem $root -Filter 'report-live-*.txt' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($r) { Start-Process notepad.exe $r.FullName } else { [Windows.Forms.MessageBox]::Show('Nessun report ancora: esegui prima la diagnostica.', 'LiveTools') | Out-Null }
})

$grpTools = New-Object Windows.Forms.GroupBox
$grpTools.Text = 'Strumenti di Windows'
$grpTools.Location = New-Object Drawing.Point(20, 140); $grpTools.Size = New-Object Drawing.Size(840, 214)
$tabDiag.Controls.Add($grpTools)
$tools = @(
    @('Monitoraggio risorse (chi usa il disco)', 'resmon.exe', ''),
    @('Gestione dispositivi',                    'devmgmt.msc', ''),
    @('Opzioni risparmio energia',               'powercfg.cpl', ''),
    @('Gestione attività / avvio',               'taskmgr.exe', ''),
    @('Sicurezza di Windows (esclusioni)',       'explorer.exe', 'windowsdefender:'),
    @('Impostazioni audio (Suoni)',              'control.exe', 'mmsys.cpl'),
    @('Ripristino configurazione di sistema',    'rstrui.exe', ''),
    @('Protezione sistema (punti di ripristino)', 'SystemPropertiesProtection.exe', '')
)
$i = 0
foreach ($t in $tools) {
    $b = New-Button $t[0] (15 + ($i % 2) * 410) (28 + [math]::Floor($i / 2) * 44) 395 36
    $b.Tag = $t
    $b.Add_Click({
        param($s, $e)
        $t = $s.Tag; if ($t[2]) { Start-Process $t[1] $t[2] } else { Start-Process $t[1] } })
    $grpTools.Controls.Add($b); $i++
}
$latMon = @("$env:ProgramFiles\LatencyMon\LatMon.exe", "${env:ProgramFiles(x86)}\LatencyMon\LatMon.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($latMon) {
    $bl = New-Button 'Apri LatencyMon' 20 370 200 36
    $bl.Add_Click({ Start-Process $latMon })
    $tabDiag.Controls.Add($bl)
} else {
    $tabDiag.Controls.Add((New-Label 'LatencyMon non installato: scaricalo da resplendence.com per misurare la latenza dei driver.' 20 372 840 22 $fSmall $cGray))
}

# ================================================================== TAB 4: CONSIGLI
$tabTips = New-Object Windows.Forms.TabPage
$tabTips.Text = 'Consigli'
$tabs.TabPages.Add($tabTips)
$tips = New-Object Windows.Forms.TextBox
$tips.Multiline = $true; $tips.ReadOnly = $true; $tips.ScrollBars = 'Vertical'; $tips.Dock = 'Fill'
$tips.Font = $fNormal; $tips.BackColor = [Drawing.Color]::White; $tips.BorderStyle = 'None'
$tips.Text = @"
SCHEDA AUDIO E BUFFER
  •  Usa sempre il driver ASIO della scheda (UMC o Soundcraft), mai l'audio integrato.
  •  Scegli il buffer più basso che regge CON MARGINE: dal vivo meglio 128 stabile che 64 al limite.
  •  Collega scheda audio e tastiera direttamente alle porte del laptop, senza hub.

CANTABILE
  •  Prepara i rack/song in modo che i plugin restino caricati: cambiare patch non deve caricare campioni dal disco.
  •  Fai una prova di almeno un'ora con tutta la scaletta prima di ogni concerto importante.

RAVENSCROFT (UVI)
  •  Il laptop ha un i5 a 2 core: riduci la polifonia e disattiva risonanze/rumori meccanici che dal vivo non si sentono.
  •  Con 16 GB di RAM puoi aumentare il preload dei campioni, così l'SSD lavora meno.

VB3-II
  •  È leggero, ma se la CPU è al limite abbassa la qualità/oversampling del Leslie interno.

LAPTOP
  •  Sempre collegato alla corrente; tienilo sollevato o su una base di raffreddamento: se scalda, la CPU rallenta.
  •  Se senti un ronzio con l'alimentatore collegato: DI box con ground lift.
  •  Quando cerchi spartiti online, imposta la rete come "connessione a consumo" (Impostazioni > Rete > Wi-Fi).
  •  Prima della serata: riavvia, attiva la Modalità Live, apri solo Cantabile.
"@
$tabTips.Controls.Add($tips)

# ------------------------------------------------------------------ avvio
Update-LiveState
Update-BackupState
Log "LiveTools pronto. Cartella: $root"
Log "Stato e backup in: $stateDir"
[void]$form.ShowDialog()
