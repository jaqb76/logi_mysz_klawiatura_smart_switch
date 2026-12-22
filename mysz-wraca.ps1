# Gdy klawiatura MX Keys rozlaczy sie z tym komputerem, odsyla mysz MX Master 3S na kanal 3.
# Oba urzadzenia przez Bluetooth. Ctrl+C konczy.
$kanal = 3

Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;
public static class Mysz {
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern SafeFileHandle CreateFileW(string p, uint a, uint s, IntPtr x, uint d, uint f, IntPtr t);
    [DllImport("kernel32.dll")] static extern bool ReadFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll")] static extern bool WriteFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll")] static extern bool CancelIoEx(SafeFileHandle h, IntPtr o);

    static bool Send(SafeFileHandle h, params byte[] m) {
        int n; Array.Resize(ref m, 20);
        return WriteFile(h, m, 20, out n, IntPtr.Zero);
    }

    public static bool Wyslij(string path, int kanal) {
        using (var r = CreateFileW(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero))
        using (var w = CreateFileW(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (r.IsInvalid || w.IsInvalid) return false;
            var b = new byte[20];
            var odp = Task.Run(() => { int n; while (ReadFile(r, b, 20, out n, IntPtr.Zero)) if (b[2] == 0 && b[3] == 0x0C) return b[4]; return (byte)0; });
            // Zapytaj o numer funkcji 0x1814 (zmiana kanalu), potem jej uzyj.
            bool ok = Send(w, 0x11, 0xFF, 0, 0x0C, 0x18, 0x14) && odp.Wait(1000) && odp.Result != 0
                   && Send(w, 0x11, 0xFF, odp.Result, 0x1C, (byte)(kanal - 1));
            CancelIoEx(r, IntPtr.Zero);
            return ok;
        }
    }
}
'@

$klawiatura = (Get-PnpDevice -Class Bluetooth | Where-Object { $_.InstanceId -like 'BTHLE\DEV_*' -and $_.FriendlyName -like 'MX Keys*' }).InstanceId
$mysz = (Get-PnpDevice -Class HIDClass | Where-Object InstanceId -like 'HID\*VID&02046D_PID&B034*&COL02\*').InstanceId |
    ForEach-Object { '\\?\' + $_.Replace('\', '#') + '#{4d1e55b2-f16f-11cf-88cb-001111000030}' }
if (-not $klawiatura -or -not $mysz) { 'Nie widze klawiatury lub myszy w Bluetooth.'; exit 1 }

'Pilnuje. Ctrl+C konczy.'
$byla = $false
while ($true) {
    $jest = (Get-PnpDeviceProperty -InstanceId $klawiatura -KeyName '{83DA6326-97A6-4088-9453-A1923F573B29} 15').Data -contains $true
    if ($byla -and -not $jest) {
        $ok = $false
        foreach ($i in 1..3) { foreach ($m in $mysz) { if (-not $ok) { $ok = [Mysz]::Wyslij($m, $kanal) } } }
        "$(Get-Date -Format T) " + $(if ($ok) { 'mysz odeslana' } else { 'mysz nie odpowiada' })
    }
    $byla = $jest
    Start-Sleep -Milliseconds 500
}
