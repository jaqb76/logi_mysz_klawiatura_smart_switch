# Odsyla mysz MX Master na wybrany kanal Easy-Switch. Nic nie instaluje i nie wymaga administratora.
#
#   .\mysz-wraca.ps1            tylko sprawdza, czy to moze dzialac (niczego nie zmienia)
#   .\mysz-wraca.ps1 -Powrot    od razu odsyla mysz na kanal 3
#   .\mysz-wraca.ps1 -Pilnuj    czeka i odsyla mysz, gdy klawiatura sie rozlaczy (Ctrl+C konczy)
param(
    [switch]$Powrot,
    [switch]$Pilnuj,
    [ValidateRange(1, 3)][int]$Kanal = 3
)
$ErrorActionPreference = 'Stop'

if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    Write-Host "Ten komputer ogranicza PowerShell ($($ExecutionContext.SessionState.LanguageMode)). Skrypt tu nie zadziala."
    exit 1
}

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Concurrent;
using System.Threading;
using Microsoft.Win32.SafeHandles;

public class LogiDevice : IDisposable {
    [StructLayout(LayoutKind.Sequential)] struct IfData { public int cb; public Guid g; public int flags; public IntPtr r; }
    [StructLayout(LayoutKind.Sequential)] struct Caps {
        public ushort usage, page, inLen, outLen, featLen;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 40)] public ushort[] rest;
    }
    [DllImport("hid.dll")] static extern void HidD_GetHidGuid(out Guid g);
    [DllImport("hid.dll")] static extern bool HidD_GetPreparsedData(SafeFileHandle h, out IntPtr p);
    [DllImport("hid.dll")] static extern bool HidD_FreePreparsedData(IntPtr p);
    [DllImport("hid.dll")] static extern int HidP_GetCaps(IntPtr p, out Caps c);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern IntPtr SetupDiGetClassDevsW(ref Guid g, IntPtr e, IntPtr w, int f);
    [DllImport("setupapi.dll")] static extern bool SetupDiEnumDeviceInterfaces(IntPtr s, IntPtr d, ref Guid g, int i, ref IfData o);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode)] static extern bool SetupDiGetDeviceInterfaceDetailW(IntPtr s, ref IfData d, IntPtr b, int n, out int need, IntPtr x);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr s);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string p, uint acc, uint share, IntPtr sec, uint disp, uint flags, IntPtr t);

    [DllImport("kernel32.dll", SetLastError = true)] static extern bool ReadFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool WriteFile(SafeFileHandle h, byte[] b, int n, out int got, IntPtr o);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool CancelIoEx(SafeFileHandle h, IntPtr o);

    public string Path, Name;
    public byte Index;
    SafeFileHandle rd, wr;
    BlockingCollection<byte[]> inbox = new BlockingCollection<byte[]>();

    static List<string> Paths() {
        var res = new List<string>();
        Guid g; HidD_GetHidGuid(out g);
        IntPtr set = SetupDiGetClassDevsW(ref g, IntPtr.Zero, IntPtr.Zero, 0x12);
        for (int i = 0; ; i++) {
            var d = new IfData(); d.cb = Marshal.SizeOf(typeof(IfData));
            if (!SetupDiEnumDeviceInterfaces(set, IntPtr.Zero, ref g, i, ref d)) break;
            int need; SetupDiGetDeviceInterfaceDetailW(set, ref d, IntPtr.Zero, 0, out need, IntPtr.Zero);
            if (need <= 0) continue;
            IntPtr b = Marshal.AllocHGlobal(need);
            Marshal.WriteInt32(b, IntPtr.Size == 8 ? 8 : 6);
            int n2;
            if (SetupDiGetDeviceInterfaceDetailW(set, ref d, b, need, out n2, IntPtr.Zero))
                res.Add(Marshal.PtrToStringUni(new IntPtr(b.ToInt64() + 4)));
            Marshal.FreeHGlobal(b);
        }
        SetupDiDestroyDeviceInfoList(set);
        return res;
    }

    // Logitech control channels only (20-byte vendor reports), never the typing or pointer channels.
    public static List<string> ControlPaths() {
        var res = new List<string>();
        foreach (string p in Paths()) {
            string l = p.ToLowerInvariant();
            if (!l.Contains("vid&02046d") && !l.Contains("vid_046d")) continue;
            using (var h = CreateFileW(p, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
                IntPtr pre; Caps c;
                if (h.IsInvalid || !HidD_GetPreparsedData(h, out pre)) continue;
                HidP_GetCaps(pre, out c); HidD_FreePreparsedData(pre);
                if (c.page >= 0xFF00 && c.inLen == 20 && c.outLen == 20) res.Add(p);
            }
        }
        return res;
    }

    static SafeFileHandle Open(string path) {
        var h = CreateFileW(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
        if (h.IsInvalid) throw new IOException("Brak dostepu, blad Windows " + Marshal.GetLastWin32Error());
        return h;
    }

    // Separate handles: a waiting read would otherwise block the write.
    public LogiDevice(string path, byte index) {
        Path = path; Index = index;
        rd = Open(path); wr = Open(path);
        var t = new Thread(() => {
            try {
                while (true) {
                    var b = new byte[20]; int got;
                    if (!ReadFile(rd, b, 20, out got, IntPtr.Zero)) break;
                    if (got >= 7) inbox.Add(b);
                }
            } catch (ObjectDisposedException) { }
        });
        t.IsBackground = true; t.Start();
    }

    // Returns null when the device does not answer.
    byte[] Ask(byte feature, byte func, bool reply, params byte[] args) {
        var m = new byte[20];
        m[0] = 0x11; m[1] = Index; m[2] = feature; m[3] = (byte)(func << 4 | 0x0C);
        Array.Copy(args, 0, m, 4, args.Length);
        byte[] d; int n;
        while (inbox.TryTake(out d)) { }
        if (!WriteFile(wr, m, 20, out n, IntPtr.Zero)) return null;
        if (!reply) return m;
        var t = Stopwatch.StartNew();
        while (t.ElapsedMilliseconds < 700) {
            if (!inbox.TryTake(out d, Math.Max(1, 700 - (int)t.ElapsedMilliseconds))) return null;
            if (d[1] != Index) continue;
            if (d[2] == feature && d[3] == m[3]) { var r = new byte[16]; Array.Copy(d, 4, r, 0, 16); return r; }
            if (d[2] == 0xFF && d[3] == feature && d[4] == m[3]) return null;
        }
        return null;
    }

    byte Feature(int id) {
        var r = Ask(0, 0, true, (byte)(id >> 8), (byte)id);
        return r == null ? (byte)0 : r[0];
    }

    public bool ReadName() {
        byte f = Feature(0x0005);
        if (f == 0) return false;
        var r = Ask(f, 0, true);
        if (r == null) return false;
        int n = r[0]; var sb = new StringBuilder();
        while (sb.Length < n) {
            r = Ask(f, 1, true, (byte)sb.Length);
            if (r == null) return false;
            sb.Append(Encoding.ASCII.GetString(r, 0, Math.Min(16, n - sb.Length)));
        }
        Name = sb.ToString();
        return true;
    }

    public int Channel() {
        byte f = Feature(0x1814);
        if (f == 0) return 0;
        var r = Ask(f, 0, true);
        return r == null ? 0 : r[1] + 1;
    }

    public bool GoTo(int channel) {
        byte f = Feature(0x1814);
        return f != 0 && Ask(f, 1, false, (byte)(channel - 1)) != null;
    }

    public void Dispose() { CancelIoEx(rd, IntPtr.Zero); rd.Dispose(); wr.Dispose(); }
}
'@

function Find-Once([string]$Prefix) {
    foreach ($p in [LogiDevice]::ControlPaths()) {
        # Bluetooth: one device, index 255. Bolt dongle: up to six devices.
        $indexes = if ($p -match 'pid_c548') { 1..6 } else { @(255) }
        foreach ($i in $indexes) {
            $d = $null
            try {
                $d = New-Object LogiDevice $p, ([byte]$i)
                if ($d.ReadName() -and $d.Name -like "$Prefix*") { return $d }
            } catch { Write-Verbose "$p : $_" }
            if ($d) { $d.Dispose() }
        }
    }
}

# A sleeping device may miss the first question, so ask up to three times.
function Find-Logi([string]$Prefix) {
    foreach ($try in 1..3) {
        $found = Find-Once $Prefix
        if ($found) { return $found }
    }
}

function Send-Mouse {
    $m = Find-Logi 'MX Master'
    if (-not $m) { Write-Host "$(Get-Date -Format HH:mm:ss) Mysz nie jest polaczona z tym komputerem"; return }
    try {
        if ($m.Channel() -eq $Kanal) { Write-Host "$(Get-Date -Format HH:mm:ss) Mysz jest juz na kanale $Kanal"; return }
        if ($m.GoTo($Kanal)) { Write-Host "$(Get-Date -Format HH:mm:ss) Wyslano mysz na kanal $Kanal" }
        else { Write-Host "$(Get-Date -Format HH:mm:ss) Mysz nie przyjela polecenia" }
    } finally { $m.Dispose() }
}

$connectedKey = '{83DA6326-97A6-4088-9453-A1923F573B29} 15'
function Get-KeyboardIds {
    @(Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -like 'BTHLE\DEV_*' -and $_.FriendlyName -like 'MX Keys*' } |
        ForEach-Object InstanceId)
}
function Test-Keyboard($Ids) {
    foreach ($id in $Ids) {
        if ((Get-PnpDeviceProperty -InstanceId $id -KeyName $connectedKey -ErrorAction SilentlyContinue).Data -eq $true) { return $true }
    }
    $false
}

if ($Powrot) { Send-Mouse; exit }

$ids = Get-KeyboardIds
if ($Pilnuj) {
    if (-not $ids) { Write-Host 'Nie widze klawiatury MX Keys w Bluetooth tego komputera.'; exit 1 }
    Write-Host "Pilnuje klawiatury. Gdy sie rozlaczy, mysz pojdzie na kanal $Kanal. Ctrl+C konczy."
    $was = Test-Keyboard $ids
    while ($true) {
        Start-Sleep -Milliseconds 500
        $now = Test-Keyboard $ids
        if ($was -and -not $now) { Write-Host "$(Get-Date -Format HH:mm:ss) Klawiatura sie rozlaczyla"; Send-Mouse }
        elseif ($now -and -not $was) { Write-Host "$(Get-Date -Format HH:mm:ss) Klawiatura polaczona" }
        $was = $now
    }
}

Write-Host "Kanaly sterujace Logitech: $([LogiDevice]::ControlPaths().Count)"
Write-Host "Klawiatura w Bluetooth: $(if (-not $ids) { 'brak' } elseif (Test-Keyboard $ids) { 'polaczona' } else { 'sparowana, rozlaczona' })"
$m = Find-Logi 'MX Master'
if ($m) {
    Write-Host "Mysz: $($m.Name), kanal $($m.Channel()). Skrypt moze nia sterowac."
    $m.Dispose()
} else { Write-Host 'Mysz: nie odpowiada. Porusz nia na tym komputerze i sprobuj jeszcze raz.' }
