Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;
public class Logi {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern SafeFileHandle CreateFileW(string p, uint a, uint s, IntPtr x, uint d, uint f, IntPtr t);
    [DllImport("kernel32.dll")] static extern bool ReadFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll")] static extern bool WriteFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    static Logi mysz;
    SafeFileHandle w;
    byte f;
    static SafeFileHandle Open(string p) { return CreateFileW(p, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero); }
    bool Send(params byte[] m) {
        int n; Array.Resize(ref m, 20);
        try { return WriteFile(w, m, 20, out n, IntPtr.Zero); } catch (ObjectDisposedException) { return false; }
    }
    public static void Start(string p, byte dev, bool klawiatura) {
        var l = new Logi(); int n; var b = new byte[20];
        new Thread(() => {
            for (;; Thread.Sleep(300))
                using (var r = Open(p)) using (l.w = Open(p))
                using (new Timer(x => { if (l.f == 0) l.Send(0x11, dev, 0, 0x0C, 0x18, 0x14); }, null, 0, 1000))
                    while (ReadFile(r, b, 20, out n, IntPtr.Zero)) {
                        if (b[1] != dev) continue;
                        if (b[2] == 0 && b[3] == 0x0C && b[4] != 0) {
                            l.f = b[4]; if (!klawiatura) mysz = l;
                            Console.WriteLine(klawiatura ? "Klawiatura gotowa" : "Mysz gotowa");
                        } else if (klawiatura && l.f != 0 && b[2] == l.f && b[3] == 0 && b[4] != b[5])
                            Console.WriteLine("Kanal {0}: {1}", b[5] + 1, mysz != null && mysz.Send(0x11, dev, mysz.f, 0x1C, b[5]) ? "mysz odeslana" : "mysz nie odpowiada");
                    }
        }) { IsBackground = true }.Start();
    }
}
'@
foreach ($id in (Get-PnpDevice -Class HIDClass).InstanceId -match '^HID\\.*VID&02046D_PID&(B378|B034).*&COL') {
    [Logi]::Start('\\?\' + $id.Replace('\', '#') + '#{4d1e55b2-f16f-11cf-88cb-001111000030}', 0xFF, $id -match 'B378')
}
while ($true) { Start-Sleep 1 }
