# Gdy klawiatura MX Keys S przelacza sie na inny kanal (Easy-Switch), wysyla tam tez mysz MX Master 3S.
# Oba urzadzenia przez Bluetooth. Ctrl+C konczy.

Add-Type @'
using System;
using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
public static class Logi {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern SafeFileHandle CreateFileW(string p, uint a, uint s, IntPtr x, uint d, uint f, IntPtr t);
    [DllImport("kernel32.dll")] static extern bool ReadFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll")] static extern bool WriteFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll")] static extern bool CancelIoEx(SafeFileHandle h, IntPtr o);

    // Kanaly (1-3), na ktore przechodzi klawiatura.
    public static BlockingCollection<int> Cele = new BlockingCollection<int>();
    public static volatile bool Gotowe;

    static SafeFileHandle Open(string p) { return CreateFileW(p, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero); }

    static bool Send(SafeFileHandle h, params byte[] m) {
        int n; Array.Resize(ref m, 20);
        return WriteFile(h, m, 20, out n, IntPtr.Zero);
    }

    // Pytanie o numer funkcji 0x1814 (zmiana kanalu) i rozpoznanie odpowiedzi.
    static bool Ask(SafeFileHandle h, byte dev) { return Send(h, 0x11, dev, 0, 0x0C, 0x18, 0x14); }
    static bool IsAnswer(byte[] b, byte dev) { return b[1] == dev && b[2] == 0 && b[3] == 0x0C; }

    public static void Sluchaj(string path, byte dev) {
        byte f = 0;
        var t = new Thread(() => {
            for (;; Thread.Sleep(300)) {
                using (var r = Open(path)) using (var w = Open(path)) {
                    if (r.IsInvalid || w.IsInvalid) continue;
                    // Uspiona klawiatura gubi pytania, wiec pytaj co sekunde az do odpowiedzi.
                    using (new Timer(x => { try { if (f == 0) Ask(w, dev); } catch (ObjectDisposedException) { } }, null, 0, 1000)) {
                        int n; var b = new byte[20];
                        while (ReadFile(r, b, 20, out n, IntPtr.Zero)) {
                            if (IsAnswer(b, dev) && b[4] != 0) { f = b[4]; Gotowe = true; }
                            // Klawiatura oglasza: [kanal obecny, kanal docelowy], liczone od zera.
                            else if (f != 0 && b[1] == dev && b[2] == f && b[3] == 0 && b[4] != b[5]) Cele.Add(b[5] + 1);
                        }
                    }
                }
            }
        });
        t.IsBackground = true; t.Start();
    }

    public static bool Wyslij(string path, byte dev, int kanal) {
        using (var r = Open(path)) using (var w = Open(path)) {
            if (r.IsInvalid || w.IsInvalid) return false;
            var odp = Task.Run(() => { int n; var b = new byte[20]; while (ReadFile(r, b, 20, out n, IntPtr.Zero)) if (IsAnswer(b, dev)) return b[4]; return (byte)0; });
            bool ok = Ask(w, dev) && odp.Wait(1000) && odp.Result != 0 && Send(w, 0x11, dev, odp.Result, 0x1C, (byte)(kanal - 1));
            CancelIoEx(r, IntPtr.Zero);
            return ok;
        }
    }
}
'@

function Get-Kanaly($Pid_) {
    Get-PnpDevice -Class HIDClass | Where-Object InstanceId -like "HID\*VID&02046D_PID&$Pid_*&COL*" |
        ForEach-Object { '\\?\' + $_.InstanceId.Replace('\', '#') + '#{4d1e55b2-f16f-11cf-88cb-001111000030}' }
}
$klawiatura = @(Get-Kanaly 'B378')
$mysz = @(Get-Kanaly 'B034')
if (-not $klawiatura -or -not $mysz) { 'Nie widze klawiatury lub myszy w Bluetooth.'; exit 1 }

foreach ($k in $klawiatura) { [Logi]::Sluchaj($k, 0xFF) }
'Czekam na klawiature. Ctrl+C konczy.'
$gotowe = $false
while ($true) {
    if (-not $gotowe -and [Logi]::Gotowe) { $gotowe = $true; 'Slysze klawiature, mysz bedzie szla za nia.' }
    $kanal = 0
    if (-not [Logi]::Cele.TryTake([ref]$kanal, 300)) { continue }
    $ok = $false
    foreach ($i in 1..3) { foreach ($m in $mysz) { if (-not $ok) { $ok = [Logi]::Wyslij($m, 0xFF, $kanal) } } }
    "$(Get-Date -Format T) kanal $kanal, " + $(if ($ok) { 'mysz odeslana' } else { 'mysz nie odpowiada' })
}
