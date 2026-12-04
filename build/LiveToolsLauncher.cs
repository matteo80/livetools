// Avvio di LiveTools: lancia LiveTools.ps1 (nella stessa cartella dell'exe) con PowerShell,
// senza finestra della console. I permessi di Amministratore li chiede il manifest (UAC).
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("LiveTools")]
[assembly: AssemblyDescription("Ottimizzazione del laptop per il live")]
[assembly: AssemblyProduct("LiveTools")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

static class LiveToolsLauncher
{
    [STAThread]
    static int Main(string[] args)
    {
        // "/scelta": finestra LIVE/INTERNET all'accesso (attivita LiveTools-SceltaAvvio)
        bool scelta = args.Length > 0 && args[0].Equals("/scelta", StringComparison.OrdinalIgnoreCase);
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, scelta ? "scelta-avvio.ps1" : "LiveTools.ps1");
        if (!File.Exists(script))
        {
            MessageBox.Show("Non trovo " + Path.GetFileName(script) + " nella cartella:\n" + dir +
                "\n\nLiveTools.exe deve stare nella stessa cartella degli script.",
                "LiveTools", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
        string ps = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
            @"WindowsPowerShell\v1.0\powershell.exe");
        var psi = new ProcessStartInfo(ps,
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"");
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        try { Process.Start(psi); }
        catch (Exception e)
        {
            MessageBox.Show("Impossibile avviare PowerShell:\n" + e.Message, "LiveTools",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 2;
        }
        return 0;
    }
}
