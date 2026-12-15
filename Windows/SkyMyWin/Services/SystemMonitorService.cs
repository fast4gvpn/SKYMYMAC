using System.Diagnostics;
using System.Management;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace SkyMyWin.Services;

public sealed class BtBatteryItem
{
    public string Name { get; set; } = "";
    public int BatteryPercent { get; set; }
    public string PercentLabel => $"{BatteryPercent}%";
    public bool IsLow => BatteryPercent <= 15;
}

public sealed class ProcessEntryModel
{
    public int Pid { get; set; }
    public string Name { get; set; } = "";
    public double MemoryMb { get; set; }
    public string MemoryLabel => MemoryMb >= 1024 ? $"{MemoryMb / 1024.0:F1} GB" : $"{MemoryMb:F0} MB";
}

public sealed class SystemSnapshot
{
    public double CpuPercent { get; set; }
    public double RamUsedGb { get; set; }
    public double RamTotalGb { get; set; }
    public double RamPercent { get; set; }
    public double? CpuTempCelsius { get; set; }
    public double? PowerWatts { get; set; }
    public string NetDownFormatted { get; set; } = "0 KB/s";
    public string NetUpFormatted { get; set; } = "0 KB/s";
    public string LocalLanIp { get; set; } = "127.0.0.1";

    public bool HasBattery { get; set; }
    public int BatteryPercent { get; set; }
    public bool IsPluggedIn { get; set; }
    public bool IsCharging { get; set; }
    public string BatterySummary { get; set; } = "Máy bàn (Desktop PC)";
}

public sealed class SystemMonitorService
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    private sealed class MEMORYSTATUSEX
    {
        public uint dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FILETIME { public uint dwLowDateTime; public uint dwHighDateTime; }

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX lpBuffer);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetSystemTimes(out FILETIME lpIdleTime, out FILETIME lpKernelTime, out FILETIME lpUserTime);

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    private static extern uint SetThreadExecutionState(uint esFlags);

    private const uint ES_CONTINUOUS = 0x80000000;
    private const uint ES_SYSTEM_REQUIRED = 0x00000001;
    private const uint ES_DISPLAY_REQUIRED = 0x00000002;

    private ulong _prevIdle;
    private ulong _prevTotal;
    private long _prevRxBytes = -1;
    private long _prevTxBytes = -1;
    private DateTime _prevNetTime = DateTime.UtcNow;

    public bool IsCaffeinateActive { get; private set; }

    public void SetCaffeinate(bool enable)
    {
        IsCaffeinateActive = enable;
        if (enable)
            SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED);
        else
            SetThreadExecutionState(ES_CONTINUOUS);
    }

    public static bool IsLaunchAtStartupEnabled()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", false);
            return key?.GetValue("SkyMyMac") != null;
        }
        catch { return false; }
    }

    public static void SetLaunchAtStartup(bool enable)
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Run", true);
            if (key == null) return;
            if (enable)
            {
                string exe = Environment.ProcessPath ?? Process.GetCurrentProcess().MainModule?.FileName ?? "";
                if (!string.IsNullOrEmpty(exe))
                    key.SetValue("SkyMyMac", $"\"{exe}\"");
            }
            else
            {
                key.DeleteValue("SkyMyMac", false);
            }
        }
        catch { }
    }

    public SystemSnapshot Sample()
    {
        var snap = new SystemSnapshot
        {
            CpuPercent = ReadCpuPercent(),
            LocalLanIp = GetLocalLanIp(),
            CpuTempCelsius = ReadCpuTemperature(),
            PowerWatts = ReadPowerWatts()
        };

        PopulateBatteryInfo(snap);

        var mem = new MEMORYSTATUSEX();
        if (GlobalMemoryStatusEx(mem))
        {
            snap.RamTotalGb = mem.ullTotalPhys / (1024.0 * 1024 * 1024);
            snap.RamUsedGb = (mem.ullTotalPhys - mem.ullAvailPhys) / (1024.0 * 1024 * 1024);
            snap.RamPercent = mem.dwMemoryLoad;
        }

        var (downRate, upRate) = ReadNetworkThroughput();
        snap.NetDownFormatted = FormatRate(downRate);
        snap.NetUpFormatted = FormatRate(upRate);
        return snap;
    }

    public static List<ProcessEntryModel> GetTopProcesses(int limit = 30)
    {
        var list = new List<ProcessEntryModel>();
        foreach (var proc in Process.GetProcesses())
        {
            try
            {
                if (proc.Id <= 4) continue;
                list.Add(new ProcessEntryModel
                {
                    Pid = proc.Id,
                    Name = proc.ProcessName,
                    MemoryMb = proc.WorkingSet64 / (1024.0 * 1024.0)
                });
            }
            catch { }
            finally { proc.Dispose(); }
        }
        return list.OrderByDescending(p => p.MemoryMb).Take(limit).ToList();
    }

    public static bool KillProcess(int pid)
    {
        try
        {
            using var p = Process.GetProcessById(pid);
            p.Kill();
            return true;
        }
        catch { return false; }
    }

    public static bool SetPowerPlan(string mode)
    {
        // Balanced / High performance / Power saver standard GUIDs
        string guid = mode switch
        {
            "high" => "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c",
            "saver" => "a1841308-3541-4fab-bc81-f71556f20b4a",
            _ => "381b4222-f694-41f0-9685-ff5bb260df2e"
        };
        try
        {
            var psi = new ProcessStartInfo("powercfg", $"/setactive {guid}")
            {
                CreateNoWindow = true,
                UseShellExecute = false
            };
            using var p = Process.Start(psi);
            p?.WaitForExit(2000);
            return p?.ExitCode == 0;
        }
        catch { return false; }
    }

    private double ReadCpuPercent()
    {
        if (!GetSystemTimes(out var idleFt, out var kernelFt, out var userFt)) return 0;
        ulong idle = ((ulong)idleFt.dwHighDateTime << 32) | idleFt.dwLowDateTime;
        ulong kernel = ((ulong)kernelFt.dwHighDateTime << 32) | kernelFt.dwLowDateTime;
        ulong user = ((ulong)userFt.dwHighDateTime << 32) | userFt.dwLowDateTime;
        ulong total = kernel + user;

        ulong diffIdle = idle - _prevIdle;
        ulong diffTotal = total - _prevTotal;
        _prevIdle = idle;
        _prevTotal = total;

        if (diffTotal == 0) return 0;
        double busy = (1.0 - (double)diffIdle / diffTotal) * 100.0;
        return Math.Clamp(busy, 0, 100);
    }

    private static double? ReadCpuTemperature()
    {
        try
        {
            using var searcher = new ManagementObjectSearcher(@"root\WMI", "SELECT CurrentTemperature FROM MSAcpi_ThermalZoneTemperature");
            foreach (ManagementObject obj in searcher.Get())
            {
                double kelvinTenths = Convert.ToDouble(obj["CurrentTemperature"]);
                double c = (kelvinTenths / 10.0) - 273.15;
                if (c > 10 && c < 120) return c;
            }
        }
        catch { }
        return null;
    }

    private static double? ReadPowerWatts()
    {
        try
        {
            using var s1 = new ManagementObjectSearcher(@"root\WMI", "SELECT ChargeRate, DischargeRate FROM BatteryStatus");
            foreach (ManagementObject obj in s1.Get())
            {
                double cr = Convert.ToDouble(obj["ChargeRate"] ?? 0);
                double dr = Convert.ToDouble(obj["DischargeRate"] ?? 0);
                double mw = Math.Max(cr, dr);
                if (mw > 0 && mw < 500000) return mw / 1000.0;
            }
        }
        catch { }

        try
        {
            using var s2 = new ManagementObjectSearcher(@"root\CIMV2", "SELECT CurrentReading FROM Win32_PowerMeter");
            foreach (ManagementObject obj in s2.Get())
            {
                double mw = Convert.ToDouble(obj["CurrentReading"] ?? 0);
                if (mw > 0 && mw < 2000000) return mw / 1000.0;
            }
        }
        catch { }
        return null;
    }

    private static void PopulateBatteryInfo(SystemSnapshot snap)
    {
        try
        {
            var ps = System.Windows.Forms.SystemInformation.PowerStatus;
            bool noBattery = (ps.BatteryChargeStatus & System.Windows.Forms.BatteryChargeStatus.NoSystemBattery) != 0
                || ps.BatteryLifePercent > 1.0f;
            if (noBattery)
            {
                snap.HasBattery = false;
                snap.BatterySummary = "Máy bàn (Desktop PC) • Nguồn trực tiếp";
                return;
            }

            snap.HasBattery = true;
            snap.BatteryPercent = Math.Clamp((int)Math.Round(ps.BatteryLifePercent * 100), 0, 100);
            snap.IsPluggedIn = ps.PowerLineStatus == System.Windows.Forms.PowerLineStatus.Online;
            snap.IsCharging = (ps.BatteryChargeStatus & System.Windows.Forms.BatteryChargeStatus.Charging) != 0;
            string state = snap.IsPluggedIn ? (snap.IsCharging ? "Đang sạc" : "Đã cắm nguồn AC") : "Đang dùng Pin";
            snap.BatterySummary = $"Laptop • Pin {snap.BatteryPercent}% • {state}";
        }
        catch
        {
            snap.HasBattery = false;
            snap.BatterySummary = "Không xác định nguồn";
        }
    }

    private (double DownBps, double UpBps) ReadNetworkThroughput()
    {
        long rx = 0, tx = 0;
        foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
        {
            if (ni.OperationalStatus != OperationalStatus.Up ||
                ni.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
            var stats = ni.GetIPv4Statistics();
            rx += stats.BytesReceived;
            tx += stats.BytesSent;
        }
        var now = DateTime.UtcNow;
        double dt = (now - _prevNetTime).TotalSeconds;
        _prevNetTime = now;

        if (_prevRxBytes < 0 || dt <= 0.1)
        {
            _prevRxBytes = rx;
            _prevTxBytes = tx;
            return (0, 0);
        }
        double down = Math.Max(0, (rx - _prevRxBytes) / dt);
        double up = Math.Max(0, (tx - _prevTxBytes) / dt);
        _prevRxBytes = rx;
        _prevTxBytes = tx;
        return (down, up);
    }

    public static string GetLocalLanIp()
    {
        try
        {
            using var socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, 0);
            socket.Connect("8.8.8.8", 65530);
            if (socket.LocalEndPoint is IPEndPoint ep)
                return ep.Address.ToString();
        }
        catch { }
        return "127.0.0.1";
    }

    public static async Task<List<BtBatteryItem>> GetBluetoothBatteryDevicesAsync()
    {
        var results = new List<BtBatteryItem>();
        try
        {
            string cmd = "-NoProfile -Command \"Get-PnpDevice -Class Bluetooth -Status OK -ErrorAction SilentlyContinue | ForEach-Object { $p = Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2' -ErrorAction SilentlyContinue; if ($p -and $p.Data -ne $null) { Write-Output ($_.FriendlyName + '|||' + $p.Data) } }\"";
            var psi = new ProcessStartInfo("powershell.exe", cmd)
            {
                RedirectStandardOutput = true,
                StandardOutputEncoding = System.Text.Encoding.UTF8,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            using var proc = Process.Start(psi);
            if (proc == null) return results;
            string output = await proc.StandardOutput.ReadToEndAsync();
            await proc.WaitForExitAsync();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var rawLine in output.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                var parts = rawLine.Split("|||", 2);
                if (parts.Length == 2 && int.TryParse(parts[1].Trim(), out int pct) && pct is >= 0 and <= 100)
                {
                    string name = parts[0].Trim();
                    if (!string.IsNullOrEmpty(name) && seen.Add(name))
                    {
                        results.Add(new BtBatteryItem { Name = name, BatteryPercent = pct });
                    }
                }
            }
        }
        catch { }
        return results.OrderBy(r => r.BatteryPercent).ToList();
    }

    private static string FormatRate(double bytesPerSec)
    {
        if (bytesPerSec >= 1024 * 1024)
            return $"{bytesPerSec / (1024 * 1024):F1} MB/s";
        return $"{bytesPerSec / 1024.0:F0} KB/s";
    }
}
