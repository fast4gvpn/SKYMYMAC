using System.IO;
using System.Net.Http;
using System.Text.Json;

namespace SkyMyWin.Services;

public enum NotchMascotKind
{
    Off = 0,
    Bolitas = 1,
    Neko = 2,
    Pixel = 3,
    Kitsune = 4,
    Mochi = 5
}

public sealed record VietnameseLunarDate(
    int Day,
    int Month,
    int Year,
    bool IsLeapMonth,
    string CanChiYear,
    string CanChiDay,
    string? SpecialDayLabel)
{
    public string ShortLabel => $"{Day}/{Month}{(IsLeapMonth ? "N" : "")} ÂL";
}

/// <summary>
/// Offline Vietnamese Lunar Calendar (GMT+7, Ho Ngoc Duc astronomical algorithm)
/// matching NotchNeik & SkyMyMac macOS.
/// </summary>
public static class VietnameseLunarCalendar
{
    private static readonly string[] Can = { "Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý" };
    private static readonly string[] Chi = { "Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi" };

    public static VietnameseLunarDate FromDate(DateTime date, double timeZoneHours = 7.0) =>
        FromSolar(date.Day, date.Month, date.Year, timeZoneHours);

    public static VietnameseLunarDate FromSolar(int day, int month, int year, double timeZoneHours = 7.0)
    {
        int dayNumber = JdFromDate(day, month, year);
        int k = (int)Math.Floor((dayNumber - 2415021.076998695) / 29.530588853);
        int monthStart = GetNewMoonDay(k + 1, timeZoneHours);
        if (monthStart > dayNumber)
            monthStart = GetNewMoonDay(k, timeZoneHours);

        int a11 = GetLunarMonth11(year, timeZoneHours);
        int b11 = a11;
        int lunarYear;
        if (a11 >= monthStart)
        {
            lunarYear = year;
            a11 = GetLunarMonth11(year - 1, timeZoneHours);
        }
        else
        {
            lunarYear = year + 1;
            b11 = GetLunarMonth11(year + 1, timeZoneHours);
        }

        int lunarDay = dayNumber - monthStart + 1;
        int diff = (int)Math.Floor((monthStart - a11) / 29.0);
        bool lunarLeap = false;
        int lunarMonth = diff + 11;
        if (b11 - a11 > 365)
        {
            int leapMonthDiff = GetLeapMonthOffset(a11, timeZoneHours);
            if (diff >= leapMonthDiff)
            {
                lunarMonth = diff + 10;
                if (diff == leapMonthDiff)
                    lunarLeap = true;
            }
        }
        if (lunarMonth > 12) lunarMonth -= 12;
        if (lunarMonth >= 11 && diff < 4) lunarYear -= 1;

        string yearCan = Can[(lunarYear + 6) % 10];
        string yearChi = Chi[(lunarYear + 8) % 12];
        string dayCan = Can[(dayNumber + 9) % 10];
        string dayChi = Chi[(dayNumber + 1) % 12];
        string? special = GetSpecialLabel(lunarDay, lunarMonth, lunarLeap);

        return new VietnameseLunarDate(
            lunarDay,
            lunarMonth,
            lunarYear,
            lunarLeap,
            $"{yearCan} {yearChi}",
            $"{dayCan} {dayChi}",
            special);
    }

    private static string? GetSpecialLabel(int lunarDay, int lunarMonth, bool isLeap)
    {
        if (!isLeap)
        {
            return (lunarMonth, lunarDay) switch
            {
                (1, 1) => "Mùng 1 Tết",
                (1, 2) => "Mùng 2 Tết",
                (1, 3) => "Mùng 3 Tết",
                (1, 15) => "Rằm Tháng Giêng",
                (3, 10) => "Giỗ Tổ Hùng Vương",
                (4, 15) => "Lễ Phật Đản",
                (5, 5) => "Tết Đoan Ngọ",
                (7, 15) => "Lễ Vu Lan",
                (8, 15) => "Tết Trung Thu",
                (12, 23) => "Ông Công Ông Táo",
                _ => lunarDay == 1 ? "Mùng 1" : (lunarDay == 15 ? "Ngày Rằm" : null)
            };
        }
        if (lunarDay == 1) return "Mùng 1";
        if (lunarDay == 15) return "Ngày Rằm";
        return null;
    }

    private static int JdFromDate(int dd, int mm, int yy)
    {
        int a = (14 - mm) / 12;
        int y = yy + 4800 - a;
        int m = mm + 12 * a - 3;
        int jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045;
        if (jd < 2299161)
            jd = dd + (153 * m + 2) / 5 + 365 * y + y / 4 - 32083;
        return jd;
    }

    private static double NewMoon(int k)
    {
        double T = k / 1236.85;
        double T2 = T * T;
        double T3 = T2 * T;
        double dr = Math.PI / 180.0;
        double jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * T2 - 0.000000155 * T3;
        jd1 += 0.00033 * Math.Sin((166.56 + 132.87 * T - 0.009173 * T2) * dr);
        double M = 359.2242 + 29.10535608 * k - 0.0000333 * T2 - 0.00000347 * T3;
        double Mpr = 306.0253 + 385.81691806 * k + 0.0107306 * T2 + 0.00001236 * T3;
        double F = 21.2964 + 390.67050646 * k - 0.0016528 * T2 - 0.00000239 * T3;
        double c1 = (0.1734 - 0.000393 * T) * Math.Sin(M * dr) + 0.0021 * Math.Sin(2 * dr * M);
        c1 -= 0.4068 * Math.Sin(Mpr * dr) + 0.0161 * Math.Sin(dr * 2 * Mpr);
        c1 -= 0.0004 * Math.Sin(dr * 3 * Mpr);
        c1 += 0.0104 * Math.Sin(dr * 2 * F) - 0.0051 * Math.Sin(dr * (M + Mpr));
        c1 -= 0.0074 * Math.Sin(dr * (M - Mpr)) + 0.0004 * Math.Sin(dr * (2 * F + M));
        c1 -= 0.0004 * Math.Sin(dr * (2 * F - M)) - 0.0006 * Math.Sin(dr * (2 * F + Mpr));
        c1 += 0.0010 * Math.Sin(dr * (2 * F - Mpr)) + 0.0005 * Math.Sin(dr * (2 * Mpr + M));
        double deltaT = T < -11
            ? 0.001 + 0.000839 * T + 0.0002261 * T2 - 0.00000845 * T3 - 0.000000081 * T * T3
            : -0.000278 + 0.000265 * T + 0.000262 * T2;
        return jd1 + c1 - deltaT;
    }

    private static int GetNewMoonDay(int k, double timeZone) =>
        (int)Math.Floor(NewMoon(k) + 0.5 + timeZone / 24.0);

    private static double SunLongitude(double jdn)
    {
        double T = (jdn - 2451545.0) / 36525.0;
        double T2 = T * T;
        double dr = Math.PI / 180.0;
        double M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2;
        double L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2;
        double dl = (1.914600 - 0.004817 * T - 0.000014 * T2) * Math.Sin(dr * M);
        dl += (0.019993 - 0.000101 * T) * Math.Sin(dr * 2 * M) + 0.000290 * Math.Sin(dr * 3 * M);
        double L = (L0 + dl) * dr;
        L -= Math.PI * 2.0 * Math.Floor(L / (Math.PI * 2.0));
        return L;
    }

    private static int GetSunLongitude(int dayNumber, double timeZone) =>
        (int)Math.Floor(SunLongitude(dayNumber - 0.5 - timeZone / 24.0) / Math.PI * 6.0);

    private static int GetLunarMonth11(int yy, double timeZone)
    {
        int off = JdFromDate(31, 12, yy) - 2415021;
        int k = (int)Math.Floor(off / 29.530588853);
        int nm = GetNewMoonDay(k, timeZone);
        int sunLong = GetSunLongitude(nm, timeZone);
        if (sunLong >= 9)
            nm = GetNewMoonDay(k - 1, timeZone);
        return nm;
    }

    private static int GetLeapMonthOffset(int a11, double timeZone)
    {
        int k = (int)Math.Floor((a11 - 2415021.076998695) / 29.530588853 + 0.5);
        int last = 0;
        int i = 1;
        int arc = GetSunLongitude(GetNewMoonDay(k + i, timeZone), timeZone);
        do
        {
            last = arc;
            i++;
            arc = GetSunLongitude(GetNewMoonDay(k + i, timeZone), timeZone);
        } while (arc != last && i < 14);
        return i - 1;
    }
}

public sealed record NotchWeatherSnapshot(
    string City,
    double TempC,
    double MinC,
    double MaxC,
    int Humidity,
    int WeatherCode,
    bool IsDay)
{
    public string ConditionText => WeatherCode switch
    {
        0 => "Trời quang",
        1 or 2 => "Ít mây",
        3 => "Nhiều mây",
        45 or 48 => "Sương mù",
        51 or 53 or 55 => "Mưa phùn",
        61 or 63 or 65 => "Mưa rào",
        71 or 73 or 75 or 77 => "Tuyết rơi",
        80 or 81 or 82 => "Mưa lớn",
        95 or 96 or 99 => "Dông sét",
        _ => "Ổn định"
    };

    public string IconGlyph => WeatherCode switch
    {
        0 => IsDay ? "☀" : "🌙",
        1 or 2 => IsDay ? "⛅" : "☁",
        3 => "☁",
        45 or 48 => "🌫",
        51 or 53 or 55 or 61 or 63 or 65 or 80 or 81 or 82 => "🌧",
        71 or 73 or 75 or 77 => "❄",
        95 or 96 or 99 => "⛈",
        _ => "⛅"
    };
}

public sealed class NotchExtrasService
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(5) };
    private static readonly string StorePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "SkyMyMac", "notch_extras.json");

    public int WaterConsumedMl { get; private set; }
    public int WaterGoalMl { get; private set; } = 2000;
    public string CustomCity { get; set; } = "";
    public NotchMascotKind Mascot { get; set; } = NotchMascotKind.Bolitas;
    public NotchWeatherSnapshot? Weather { get; private set; }

    private DateTime _lastWeatherFetch = DateTime.MinValue;
    private string _waterDate = DateTime.Now.ToString("yyyy-MM-dd");

    public double WaterProgress => WaterGoalMl <= 0 ? 0 : Math.Clamp((double)WaterConsumedMl / WaterGoalMl, 0, 1);
    public int CupsConsumed => WaterConsumedMl / 250;
    public int CupsGoal => Math.Max(1, WaterGoalMl / 250);

    private sealed class ExtrasState
    {
        public string WaterDate { get; set; } = "";
        public int WaterConsumedMl { get; set; }
        public int WaterGoalMl { get; set; } = 2000;
        public string CustomCity { get; set; } = "";
        public int Mascot { get; set; } = 1;
    }

    public NotchExtrasService()
    {
        Load();
        ResetWaterIfNewDay();
    }

    public void ResetWaterIfNewDay()
    {
        string today = DateTime.Now.ToString("yyyy-MM-dd");
        if (!string.Equals(_waterDate, today, StringComparison.Ordinal))
        {
            _waterDate = today;
            WaterConsumedMl = 0;
            Save();
        }
    }

    public void AddWaterCup(int ml = 250)
    {
        ResetWaterIfNewDay();
        WaterConsumedMl = Math.Min(6000, WaterConsumedMl + Math.Max(50, ml));
        Save();
    }

    public void RemoveWaterCup(int ml = 250)
    {
        ResetWaterIfNewDay();
        WaterConsumedMl = Math.Max(0, WaterConsumedMl - Math.Max(50, ml));
        Save();
    }

    public void SetMascot(NotchMascotKind kind)
    {
        Mascot = kind;
        Save();
    }

    public void SetCustomCity(string city)
    {
        CustomCity = (city ?? "").Trim();
        Save();
    }

    public async Task<NotchWeatherSnapshot?> RefreshWeatherAsync(bool force = false)
    {
        if (!force && Weather != null && (DateTime.UtcNow - _lastWeatherFetch).TotalMinutes < 25)
            return Weather;

        try
        {
            double lat = 21.0285;
            double lon = 105.8542;
            string city = "Hà Nội";

            if (!string.IsNullOrWhiteSpace(CustomCity))
            {
                string geoUrl = $"https://geocoding-api.open-meteo.com/v1/search?name={Uri.EscapeDataString(CustomCity)}&count=1&language=vi&format=json";
                string geoJson = await Http.GetStringAsync(geoUrl);
                using var gDoc = JsonDocument.Parse(geoJson);
                if (gDoc.RootElement.TryGetProperty("results", out var res) && res.GetArrayLength() > 0)
                {
                    var first = res[0];
                    lat = first.GetProperty("latitude").GetDouble();
                    lon = first.GetProperty("longitude").GetDouble();
                    if (first.TryGetProperty("name", out var nEl) && nEl.ValueKind == JsonValueKind.String)
                        city = nEl.GetString() ?? CustomCity;
                }
            }
            else
            {
                try
                {
                    string ipJson = await Http.GetStringAsync("https://ipwho.is/");
                    using var ipDoc = JsonDocument.Parse(ipJson);
                    if (ipDoc.RootElement.TryGetProperty("latitude", out var laEl) &&
                        ipDoc.RootElement.TryGetProperty("longitude", out var loEl))
                    {
                        lat = laEl.GetDouble();
                        lon = loEl.GetDouble();
                        if (ipDoc.RootElement.TryGetProperty("city", out var cEl) && cEl.ValueKind == JsonValueKind.String)
                        {
                            string? c = cEl.GetString();
                            if (!string.IsNullOrWhiteSpace(c)) city = c;
                        }
                    }
                }
                catch { }
            }

            string invLat = lat.ToString(System.Globalization.CultureInfo.InvariantCulture);
            string invLon = lon.ToString(System.Globalization.CultureInfo.InvariantCulture);
            string wUrl = $"https://api.open-meteo.com/v1/forecast?latitude={invLat}&longitude={invLon}&current=temperature_2m,relative_humidity_2m,is_day,weather_code&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1";
            string wJson = await Http.GetStringAsync(wUrl);
            using var wDoc = JsonDocument.Parse(wJson);
            var cur = wDoc.RootElement.GetProperty("current");
            double temp = cur.GetProperty("temperature_2m").GetDouble();
            int hum = cur.TryGetProperty("relative_humidity_2m", out var hEl) ? (int)Math.Round(hEl.GetDouble()) : 65;
            int wmo = cur.TryGetProperty("weather_code", out var wEl) ? wEl.GetInt32() : 1;
            bool isDay = !cur.TryGetProperty("is_day", out var dEl) || dEl.GetInt32() == 1;

            double minT = temp - 3;
            double maxT = temp + 3;
            if (wDoc.RootElement.TryGetProperty("daily", out var daily))
            {
                if (daily.TryGetProperty("temperature_2m_min", out var mins) && mins.GetArrayLength() > 0)
                    minT = mins[0].GetDouble();
                if (daily.TryGetProperty("temperature_2m_max", out var maxs) && maxs.GetArrayLength() > 0)
                    maxT = maxs[0].GetDouble();
            }

            Weather = new NotchWeatherSnapshot(city, temp, minT, maxT, hum, wmo, isDay);
            _lastWeatherFetch = DateTime.UtcNow;
            return Weather;
        }
        catch
        {
            return Weather;
        }
    }

    private void Load()
    {
        try
        {
            if (!File.Exists(StorePath)) return;
            var s = JsonSerializer.Deserialize<ExtrasState>(File.ReadAllText(StorePath));
            if (s == null) return;
            _waterDate = string.IsNullOrEmpty(s.WaterDate) ? DateTime.Now.ToString("yyyy-MM-dd") : s.WaterDate;
            WaterConsumedMl = Math.Max(0, s.WaterConsumedMl);
            WaterGoalMl = s.WaterGoalMl >= 1000 ? Math.Min(5000, s.WaterGoalMl) : 2000;
            CustomCity = s.CustomCity ?? "";
            Mascot = Enum.IsDefined(typeof(NotchMascotKind), s.Mascot) ? (NotchMascotKind)s.Mascot : NotchMascotKind.Bolitas;
        }
        catch { }
    }

    private void Save()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(StorePath)!);
            var s = new ExtrasState
            {
                WaterDate = _waterDate,
                WaterConsumedMl = WaterConsumedMl,
                WaterGoalMl = WaterGoalMl,
                CustomCity = CustomCity,
                Mascot = (int)Mascot
            };
            File.WriteAllText(StorePath, JsonSerializer.Serialize(s));
        }
        catch { }
    }
}
