# Finestra all'accesso a Windows: scegli modalita LIVE o INTERNET.
# Lanciata dall'attivita "LiveTools-SceltaAvvio" (con privilegi elevati, senza richiesta UAC).
# Se non si sceglie nulla entro 60 secondi parte la modalita LIVE.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$root      = $PSScriptRoot
$stateDir  = Join-Path $env:ProgramData 'LiveOptimizer'
$liveState = Join-Path $stateDir 'stato-live.json'
$settings  = Join-Path $stateDir 'gui-impostazioni.json'
$oemEnc    = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
$secondi   = 60

$form = New-Object Windows.Forms.Form
$form.Text = 'LiveTools - avvio'
$form.ClientSize = New-Object Drawing.Size(520, 330)
$form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false; $form.MinimizeBox = $false
$form.StartPosition = 'CenterScreen'; $form.TopMost = $true
$form.Font = New-Object Drawing.Font('Segoe UI', 10)
$icoFile = Join-Path $root 'LiveTools.ico'
if (Test-Path $icoFile) { try { $form.Icon = New-Object Drawing.Icon($icoFile) } catch {} }

$lblTitle = New-Object Windows.Forms.Label
$lblTitle.Text = 'Come usi il computer adesso?'
$lblTitle.Font = New-Object Drawing.Font('Segoe UI', 13, [Drawing.FontStyle]::Bold)
$lblTitle.Location = New-Object Drawing.Point(20, 15); $lblTitle.Size = New-Object Drawing.Size(480, 28)

$lblState = New-Object Windows.Forms.Label
$lblState.Location = New-Object Drawing.Point(20, 48); $lblState.Size = New-Object Drawing.Size(480, 22)
$lblState.ForeColor = [Drawing.Color]::FromArgb(95, 95, 95)
$lblState.Text = if (Test-Path $liveState) { 'Stato attuale: modalita LIVE gia attiva' } else { 'Stato attuale: modalita normale (Wi-Fi e dispositivi attivi)' }

function New-Btn($text, $x, $y, $w, $h, $bold) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, $h)
    if ($bold) { $b.Font = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold) }
    return $b
}
$btnLive = New-Btn "LIVE`r`n(suono)" 20 80 230 70 $true
$btnLive.BackColor = [Drawing.Color]::FromArgb(25, 120, 60); $btnLive.ForeColor = [Drawing.Color]::White
$btnNet  = New-Btn "INTERNET`r`n(Wi-Fi e dispositivi)" 270 80 230 70 $true
$btnNone = New-Btn 'Non cambiare nulla' 20 160 480 32 $false

$lblCount = New-Object Windows.Forms.Label
$lblCount.Location = New-Object Drawing.Point(20, 198); $lblCount.Size = New-Object Drawing.Size(480, 22)

$box = New-Object Windows.Forms.TextBox
$box.Multiline = $true; $box.ReadOnly = $true; $box.ScrollBars = 'Vertical'
$box.Location = New-Object Drawing.Point(20, 222); $box.Size = New-Object Drawing.Size(480, 95)
$box.Font = New-Object Drawing.Font('Consolas', 8.5)

$form.Controls.AddRange(@($lblTitle, $lblState, $btnLive, $btnNet, $btnNone, $lblCount, $box))

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 1000
$script:left = $secondi
$script:closing = $false
$lblCount.Text = "Tra $script:left secondi parte la modalita LIVE."

function Invoke-Mode($modo) {
    $timer.Stop()
    $btnLive.Enabled = $false; $btnNet.Enabled = $false; $btnNone.Enabled = $false
    $lblCount.Text = "Attivo la modalita $($modo.ToUpper())... attendi"
    $form.Cursor = [Windows.Forms.Cursors]::WaitCursor
    [Windows.Forms.Application]::DoEvents()
    $script_ = Join-Path $root 'modalita-live.ps1'
    if (-not (Test-Path $script_)) { $box.Text = "File non trovato: $script_`r`nLa cartella LiveTools e' stata spostata? Reinstalla la sezione 8 dalla GUI."; $form.Cursor = 'Default'; return }
    $arg = "-NoProfile -ExecutionPolicy Bypass -File `"$script_`" -Modo $modo"
    if ($modo -eq 'Live' -and (Test-Path $settings)) {
        $esc = @((Get-Content $settings -Raw | ConvertFrom-Json).LiveEscludi | Where-Object { $_ })
        if ($esc.Count) { $arg += ' -Escludi ' + ($esc -join ',') }
    }
    $out = [IO.Path]::GetTempFileName()
    $p = Start-Process powershell.exe -ArgumentList $arg -RedirectStandardOutput $out -WindowStyle Hidden -PassThru
    while (-not $p.HasExited) { Start-Sleep -Milliseconds 200; [Windows.Forms.Application]::DoEvents() }
    $txt = $oemEnc.GetString([IO.File]::ReadAllBytes($out)) -replace "(?<!`r)`n", "`r`n"
    Remove-Item $out -ErrorAction SilentlyContinue
    $box.Text = $txt; $box.SelectionStart = $box.Text.Length; $box.ScrollToCaret()
    $form.Cursor = [Windows.Forms.Cursors]::Default
    $btnNone.Text = 'Chiudi'; $btnNone.Enabled = $true
    $script:closing = $true; $script:left = 20
    $timer.Start()
}

$timer.Add_Tick({
    $script:left--
    if ($script:closing) {
        $lblCount.Text = "Fatto. La finestra si chiude tra $script:left secondi."
        if ($script:left -le 0) { $timer.Stop(); $form.Close() }
    } else {
        $lblCount.Text = "Tra $script:left secondi parte la modalita LIVE."
        if ($script:left -le 0) { Invoke-Mode 'Live' }
    }
})
$btnLive.Add_Click({ Invoke-Mode 'Live' })
$btnNet.Add_Click({ Invoke-Mode 'Internet' })
$btnNone.Add_Click({ $timer.Stop(); $form.Close() })
$form.Add_Shown({ $form.Activate(); $timer.Start() })
[void]$form.ShowDialog()
