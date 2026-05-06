#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
# NomadNet dynamic weather page
# Place in ~/.nomadnetwork/storage/pages/  and chmod +x weather.mu
#
# Reads a "city" field from the request (passed via the link on index.mu),
# geocodes it via Open-Meteo, then fetches and renders the weather.
#

import sys
import os
import json
from datetime import datetime
from urllib.request import urlopen, Request
from urllib.parse import urlencode

# ---------- DEFAULT ----------
DEFAULT_CITY = "Lviv"
# -----------------------------

WMO_CODES = {
    0:  "Clear sky",                1:  "Mainly clear",
    2:  "Partly cloudy",            3:  "Overcast",
    45: "Fog",                      48: "Rime fog",
    51: "Light drizzle",            53: "Moderate drizzle",
    55: "Dense drizzle",            56: "Freezing drizzle",
    57: "Freezing drizzle",         61: "Slight rain",
    63: "Moderate rain",            65: "Heavy rain",
    66: "Freezing rain",            67: "Freezing rain",
    71: "Light snow",               73: "Moderate snow",
    75: "Heavy snow",               77: "Snow grains",
    80: "Rain showers",             81: "Rain showers",
    82: "Violent showers",          85: "Snow showers",
    86: "Snow showers",             95: "Thunderstorm",
    96: "Thunderstorm + hail",      99: "Thunderstorm + hail",
}

def wind_dir(deg):
    if deg is None:
        return "?"
    dirs = ["N","NNE","NE","ENE","E","ESE","SE","SSE",
            "S","SSW","SW","WSW","W","WNW","NW","NNW"]
    return dirs[int((deg + 11.25) // 22.5) % 16]

def get_field(name):
    """
    Read a form/link field from the environment.
    NomadNet passes field values as env vars; the prefix can vary by version
    so we check the common ones plus the bare name.
    """
    for key in (f"var_{name}", f"field_{name}", name.upper(), name):
        v = os.environ.get(key)
        if v is not None and v.strip():
            return v.strip()
    return None

def geocode(city):
    """Resolve a city name -> (display_label, lat, lon, timezone)."""
    url = ("https://geocoding-api.open-meteo.com/v1/search?"
           + urlencode({"name": city, "count": 1, "language": "en", "format": "json"}))
    req = Request(url, headers={"User-Agent": "nomadnet-weather/1.0"})
    with urlopen(req, timeout=10) as r:
        data = json.loads(r.read().decode("utf-8"))
    results = data.get("results") or []
    if not results:
        raise ValueError(f"City not found: {city}")
    g = results[0]
    label = g["name"]
    if g.get("country"):
        label += f", {g['country']}"
    return label, g["latitude"], g["longitude"], g.get("timezone", "auto")

def fetch_weather(latitude, longitude, timezone):
    params = {
        "latitude": latitude,
        "longitude": longitude,
        "current": ",".join([
            "temperature_2m","relative_humidity_2m","apparent_temperature",
            "precipitation","weather_code","wind_speed_10m",
            "wind_direction_10m","pressure_msl","cloud_cover"
        ]),
        "daily": ",".join([
            "weather_code","temperature_2m_max","temperature_2m_min",
            "precipitation_sum",
        ]),
        "timezone": timezone,
        "forecast_days": 4,
        "wind_speed_unit": "ms",
    }
    url = "https://api.open-meteo.com/v1/forecast?" + urlencode(params)
    req = Request(url, headers={"User-Agent": "nomadnet-weather/1.0"})
    with urlopen(req, timeout=10) as r:
        return json.loads(r.read().decode("utf-8"))

def lpad(s, w):
    s = str(s)
    return s[:w] if len(s) >= w else s + " " * (w - len(s))

def rpad(s, w):
    s = str(s)
    return s[:w] if len(s) >= w else " " * (w - len(s)) + s

def render(data, city_label):
    cur   = data["current"]
    cu    = data["current_units"]
    daily = data["daily"]
    du    = data["daily_units"]

    desc = WMO_CODES.get(cur["weather_code"], "Unknown")

    out = []
    out.append("`c Weather in " + city_label)
    out.append("`c" + "\u2500" * 40)
    out.append("")
    out.append("`c`B226`F                  `b`f")
    out.append("`c`B226`F     " + desc + "  `b`f")
    out.append("`c`B226`F                  `b`f")
    out.append("")

    # ---------- Current conditions table ----------
    LW, VW = 18, 14
    rows = [
        ("Temperature",   f"{cur['temperature_2m']:.1f} {cu['temperature_2m']}"),
        ("Feels like",    f"{cur['apparent_temperature']:.1f} {cu['apparent_temperature']}"),
        ("Humidity",      f"{cur['relative_humidity_2m']} {cu['relative_humidity_2m']}"),
        ("Cloud cover",   f"{cur['cloud_cover']} {cu['cloud_cover']}"),
        ("Precipitation", f"{cur['precipitation']} {cu['precipitation']}"),
        ("Wind",          f"{cur['wind_speed_10m']:.1f} {cu['wind_speed_10m']} {wind_dir(cur['wind_direction_10m'])}"),
        ("Pressure",      f"{cur['pressure_msl']:.0f} {cu['pressure_msl']}"),
    ]

    out.append(">>Now")
    out.append("`a")
    out.append(f" \u250C{'\u2500'*(LW+2)}\u252C{'\u2500'*(VW+2)}\u2510")
    for label, value in rows:
        out.append(f" \u2502 {lpad(label, LW)} \u2502 {rpad(value, VW)} \u2502")
    out.append(f" \u2514{'\u2500'*(LW+2)}\u2534{'\u2500'*(VW+2)}\u2518")
    out.append("")

    # ---------- Forecast table ----------
    DW, NW, XW, PW, CW = 8, 7, 7, 8, 20
    out.append(">>Forecast")
    out.append("`a")
    out.append(f" \u250C{'\u2500'*(DW+2)}\u252C{'\u2500'*(NW+2)}\u252C{'\u2500'*(XW+2)}\u252C{'\u2500'*(PW+2)}\u252C{'\u2500'*(CW+2)}\u2510")
    out.append(f" \u2502 {lpad('Day', DW)} \u2502 {rpad('Min', NW)} \u2502 {rpad('Max', XW)} \u2502 {rpad('Precip', PW)} \u2502 {lpad('Conditions', CW)} \u2502")
    out.append(f" \u251C{'\u2500'*(DW+2)}\u253C{'\u2500'*(NW+2)}\u253C{'\u2500'*(XW+2)}\u253C{'\u2500'*(PW+2)}\u253C{'\u2500'*(CW+2)}\u2524")
    days = daily["time"]
    tunit = du.get("temperature_2m_max", "")
    punit = du.get("precipitation_sum", "")
    for i in range(len(days)):
        d = datetime.fromisoformat(days[i])
        label = "Today" if i == 0 else d.strftime("%a %d")
        ddesc = WMO_CODES.get(daily["weather_code"][i], "Unknown")
        tmin = f"{daily['temperature_2m_min'][i]:.1f}{tunit}"
        tmax = f"{daily['temperature_2m_max'][i]:.1f}{tunit}"
        prcp = f"{daily['precipitation_sum'][i]:.1f}{punit}"
        out.append(f" \u2502 {lpad(label, DW)} \u2502 {rpad(tmin, NW)} \u2502 {rpad(tmax, XW)} \u2502 {rpad(prcp, PW)} \u2502 {lpad(ddesc, CW)} \u2502")
    out.append(f" \u2514{'\u2500'*(DW+2)}\u2534{'\u2500'*(NW+2)}\u2534{'\u2500'*(XW+2)}\u2534{'\u2500'*(PW+2)}\u2534{'\u2500'*(CW+2)}\u2518")
    out.append("")

    out.append("`c`[\U0001F3E0 Back home`:/page/index.mu]")
    out.append("")
    out.append("`c`F888- Source: open-meteo.com -`f")
    out.append(f"`c`F666Updated: {datetime.now().strftime('%Y-%m-%d %H:%M')}`f")
    out.append("`a")
    return "\n".join(out)

def error_page(city, msg):
    return ("`c>Weather in " + city + "\n"
            "`c" + "\u2500" * 40 + "\n\n"
            "`Fa00 Could not fetch weather:\n`f\n"
            " " + str(msg) + "\n\n"
            "`c`F666Try a different city name, or refresh in a moment.`f\n\n"
            "`c`[\U0001F3E0 Back home`:/page/index.mu]\n`a")

def main():
    city = get_field("city") or DEFAULT_CITY
    try:
        label, lat, lon, tz = geocode(city)
        data = fetch_weather(lat, lon, tz)
        sys.stdout.write(render(data, label))
    except Exception as e:
        sys.stdout.write(error_page(city, e))
    sys.stdout.write("\n")

if __name__ == "__main__":
    main()
