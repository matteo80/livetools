# LiveTools

Toolkit per preparare un **laptop Windows 10 all'uso dal vivo con VST** (Cantabile, plugin, ASIO): meno attività in background, niente aggiornamenti a sorpresa, dispositivi inutili spenti sul palco. Interfaccia grafica in italiano, funziona offline e senza installare nulla.

![icona](build/anteprima-icona.png)

## Cosa fa

**Ottimizzazione permanente** (ogni sezione si sceglie a parte, tutto annullabile con "Ripristina tutto"):

1. Telemetria e diagnostica: DiagTrack, Compatibility Appraiser, CEIP, segnalazione errori
2. Windows Update: niente download automatici né condivisione P2P
3. Defender: esclusioni per Cantabile, Bome, Camelot, cartelle VST e soundbank UVI; niente scansioni pianificate (la protezione in tempo reale resta attiva)
4. Servizi inutili sul palco (stampa, Bluetooth, SysMain, mappe…)
5. Game DVR e app in background
6. File di paging fisso da 6 GB sull'SSD
7. **Blocco totale di Windows Update**: un'attività all'avvio, eseguita come SYSTEM, disattiva servizi e attività di aggiornamento anche quando Windows li riattiva
8. **Scelta LIVE / INTERNET a ogni accesso**: senza scelta, dopo 60 secondi parte la modalità LIVE
9. Manutenzione automatica disattivata (Windows la avvia quando crede il PC inattivo, e le note MIDI non contano come uso) e OneDriveSetup tolto dall'avvio

**Modalità LIVE / INTERNET**: in LIVE spegne Wi-Fi, webcam, GPU dedicata, audio integrato e batteria ACPI (solo con alimentatore collegato), mette offline l'HDD secondario e ferma i servizi di aggiornamento. INTERNET riattiva esattamente ciò che era stato spento.

**Diagnostica** in sola lettura: risparmio energia, servizi, attività pianificate, Defender, dispositivi, programmi all'avvio, memoria impegnata (con il picco dall'avvio), stato di LiveTools. Salva un report di testo.

Prima di ogni modifica viene creato un punto di ripristino di Windows; lo stato originale è salvato in `C:\ProgramData\LiveOptimizer\backup-permanente.json`.

## Installazione

1. Scarica `LiveTools.zip` dalla pagina [Releases](../../releases).
2. Estrai la cartella `LiveTools` in `C:\Program Files (x86)\` (o `C:\Program Files\`).
3. Avvia `LiveTools.exe` (chiede i permessi di Amministratore).
4. Nella scheda *Diagnostica e strumenti* premi **Crea collegamento sul Desktop**.

Se sposti la cartella dopo aver applicato la sezione 8, riapplicala.
Windows SmartScreen può avvisare perché l'eseguibile non è firmato: *Ulteriori informazioni → Esegui comunque*.

**Disinstallazione**: *Ripristina tutto* nella scheda *Ottimizzazione permanente*, riavvia, poi cancella la cartella.

## Avvertenze

- Pensato e provato su un HP 15 (i5-5200U, Windows 10 Home 22H2). Su altri PC controlla i nomi dei dispositivi in `modalita-live.ps1` prima di usarlo.
- Bloccare Windows Update e ridurre Defender ha senso su un PC dedicato alla musica e quasi sempre offline, **non** su un PC di uso quotidiano.
- Si usa a proprio rischio.

## Struttura

| File | Ruolo |
|---|---|
| `LiveTools/LiveTools.exe` | avvio della GUI senza console (`/scelta` apre la finestra di scelta all'accesso) |
| `LiveTools/LiveTools.ps1` | interfaccia grafica (WinForms) |
| `LiveTools/ottimizza-permanente.ps1` | sezioni 1-9 (`-Gruppi 1,3 -PuntoRipristino`, `-Ripristina`) |
| `LiveTools/blocca-update.ps1` | blocco di Windows Update, eseguito come SYSTEM |
| `LiveTools/modalita-live.ps1` | `-Modo Live` / `-Modo Internet` |
| `LiveTools/scelta-avvio.ps1` | finestra LIVE / INTERNET all'accesso |
| `LiveTools/diagnostica-live.ps1` | diagnostica in sola lettura |
| `LiveTools/*.bat` | alternative alla GUI |
| `build/crea-exe.ps1` | rigenera icona ed eseguibile con il compilatore C# di Windows |

## Licenza

[MIT](LICENSE)
