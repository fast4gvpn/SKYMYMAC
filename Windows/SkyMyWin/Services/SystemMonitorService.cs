using System.Diagnostics;
using System.IO;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace SkyMyWin.Services;

public sealed class DiskVolumeStatus
{
    public string Name { get; set; } = "";
    public string RootPath { get; set; } = "";
    public string Format { get; set; } = "";
    public double FreeGb { get; set; }
    public double TotalGb { get; set; }
    public string Summary => $"{Name} ({Format}) — Trống {FreeGb:F1} GB / {TotalGb:F1} GB";
}

public sealed class SystemSnapshot
{
    public double CpuPercent { get; set; }
    public double RamUsedGb { get; set; }
    public double RamTotalGb { get; set; }
    public double RamPercent { get; set; }
    public string NetDownFormatted { get; set; } = "0 KB/s";
    public string NetUpFormatted { get; set; } = "0 KB/s";
    public string BatterySummary { get; set; } = "Máy bàn (AC Power)";
    public List<DiskVolumeStatus> Drives { get; set; } = new();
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
            BatterySummary = ReadBatterySummary()
        };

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

        foreach (var d in DriveInfo.GetDrives())
        {
            try
            {
                if (!d.IsReady) continue;
                string label = string.IsNullOrWhiteSpace(d.VolumeLabel) ? d.Name.TrimEnd('\\') : $"{d.VolumeLabel} ({d.Name.TrimEnd('\\')})";
                snap.Drives.Add(new DiskVolumeStatus
                {
                    Name = label,
                    RootPath = d.RootDirectory.FullName,
                    Format = d.DriveFormat,
                    FreeGb = d.AvailableFreeSpace / (1024.0 * 1024 * 1024),
                    TotalGb = d.TotalSize / (1024.0 * 1024 * 1024)
                });
            }
            catch { }
        }
        return snap;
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

    private static string ReadBatterySummary()
    {
        try
        {
            var ps = System.Windows.Forms.SystemInformation.PowerStatus;
            if ((ps.BatteryChargeStatus & System.Windows.Forms.BatteryChargeStatus.NoSystemBattery) != 0)
                return "Máy bàn • Nguồn điện trực tiếp";

            int pct = (int)Math.Round(ps.BatteryLifePercent * 100);
            bool plugged = ps.PowerLineStatus == System.Windows.Forms.PowerLineStatus.Online;
            bool charging = (ps.BatteryChargeStatus & System.Windows.Forms.BatteryChargeStatus.Charging) != 0;
            string state = plugged ? (charging ? "Đang sạc" : "Đang dùng nguồn AC") : "Đang dùng Pin";
            return $"Pin {pct}% • {state}";
        }
        catch { return "Không rõ trạng thái pin"; }
    }

    private static string FormatRate(double bytesPerSec)
    {
        if (bytesPerSec >= 1024 * 1024)
            return $"{bytesPerSec / (1024 * 1024):F1} MB/s";
        return $"{bytesPerSec / 1024.0:F0} KB/s";
    }
}
