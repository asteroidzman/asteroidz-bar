// Current conditions: one glyph and a temperature.
//
// open-meteo, the same source and the same WMO-to-artwork mapping the waybar
// plugin used, so the pill is indistinguishable from the one it replaces. No
// API key, no account, and it answers in a single request.
// `weather-feed` swaps it for an Environment Canada feed; see refreshFeed().
//
// XMLHttpRequest rather than a curl subprocess: this is a client now, so a
// slow DNS lookup costs only this pill's next refresh instead of a frame.

import Quickshell
import QtQuick
import ".."

Pill {
    id: root

    property int code: 3
    property bool isDay: true
    property int tempC: 0
    property bool valid: false
    property real lat: 0
    property real lon: 0
    property var bar: null
    // Where the reading is from, for the popover: a temperature with no place
    // attached is only half an answer, and the IP fallback can be wrong.
    property string place: ""
    // [{ day, text, icon }] -- today first.
    property var forecast: []
    // Set from an Environment Canada feed, which describes the weather in
    // words rather than WMO codes; they take precedence over `code` when set.
    property string condition: ""
    property string conditionIcon: ""
    // An active watch or warning, from the same feed.
    property string alert: ""

    readonly property var wmoIcons: ({
        0: "sunny", 1: "sunny", 2: "pcloudy", 3: "cloud",
        45: "fog", 48: "fog",
        51: "rain", 53: "rain", 55: "rain", 56: "rain", 57: "rain",
        61: "rain", 63: "rain", 66: "rain", 80: "rain", 81: "rain",
        65: "pour", 67: "pour", 82: "pour",
        71: "snow", 73: "snow", 77: "snow", 85: "snow",
        75: "heavy-snow", 86: "heavy-snow",
        95: "tstorm", 96: "tstorm", 99: "tstorm"
    })

    // WMO codes in words, for the popover. The pill shows artwork; a list of
    // days needs something readable beside each one.
    readonly property var wmoText: ({
        0: "Clear", 1: "Mainly clear", 2: "Partly cloudy", 3: "Overcast",
        45: "Fog", 48: "Rime fog",
        51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle",
        56: "Freezing drizzle", 57: "Freezing drizzle",
        61: "Light rain", 63: "Rain", 65: "Heavy rain",
        66: "Freezing rain", 67: "Freezing rain",
        71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
        80: "Showers", 81: "Showers", 82: "Violent showers",
        85: "Snow showers", 86: "Snow showers",
        95: "Thunderstorm", 96: "Thunderstorm, hail", 99: "Thunderstorm, hail"
    })

    // Environment Canada's wording onto the same artwork. Order matters:
    // "rain showers or flurries" is snow by the time it reaches the ground
    // here more often than not, and "partly cloudy" is not "cloudy".
    function ecIcon(s) {
        s = s.toLowerCase();
        if (/thunder/.test(s)) return "tstorm";
        if (/heavy snow|blowing snow|blizzard/.test(s)) return "heavy-snow";
        if (/snow|flurr|ice pellet/.test(s)) return "snow";
        if (/heavy rain|freezing rain/.test(s)) return "pour";
        if (/rain|drizzle|shower/.test(s)) return "rain";
        if (/fog|mist|haze/.test(s)) return "fog";
        if (/partly|mainly sunny|mainly clear|a few clouds|mix of sun/.test(s)) return "pcloudy";
        if (/sunny|clear/.test(s)) return "sunny";
        return "cloud";
    }

    // The worst weather wins the icon: a cloudy day under a night of
    // flurries is a day to expect snow.
    readonly property var severity: ["sunny", "pcloudy", "cloud", "fog", "rain",
                                     "snow", "pour", "heavy-snow", "tstorm"]

    // "Rain. High plus 2. POP 60%" -> condition, temperature, chance.
    function ecPeriod(name, text) {
        const t = /\b(?:High|Low|near)\s+(plus |minus )?(\d+|zero)/i.exec(text);
        const pop = /POP (\d+)%/.exec(text);
        const cond = text.split(". ")[0].replace(/\.$/, "");
        return {
            name: name,
            night: /night/i.test(name),
            cond: cond,
            pop: pop ? parseInt(pop[1]) : 0,
            temp: t ? (t[2] === "zero" ? 0 : (t[1] === "minus " ? -1 : 1) * parseInt(t[2]))
                    : null,
            icon: ecIcon(cond)
        };
    }

    // Half-day periods into days: "Monday" and "Monday night" become one
    // row with a high and a low. "Tonight" pairs with "Today"; the first and
    // last periods may stand alone.
    function ecDays(periods) {
        const base = p => p.name === "Tonight" ? "Today" : p.name.replace(/ night$/, "");
        // The feed only changes when a forecast is issued, so past midnight
        // its first period is still named for yesterday: "Sunday night" read
        // on Monday at 3 AM is the night being lived through, and "Tonight"
        // already means the coming one.
        const names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday",
                       "Friday", "Saturday"];
        const now = new Date().getDay();
        const label = (b, night) => b === names[(now + 6) % 7] ? "Overnight"
                                  : b === names[now] || b === "Today"
                                    ? (night ? "Tonight" : "Today")
                                  : b + (night ? " night" : "");
        const deg = v => v === null ? "–" : v + "°";
        const days = [];
        for (let i = 0; i < periods.length; i++) {
            const a = periods[i];
            const b = !a.night && i + 1 < periods.length && periods[i + 1].night
                      && base(periods[i + 1]) === base(a) ? periods[++i] : null;
            const day = a.night ? null : a;
            const night = a.night ? a : b;
            const both = [day, night].filter(p => p);
            const said = p => p.cond + (p.pop ? " " + p.pop + "%" : "");
            const icons = both.map(p => p.icon);
            // Said once when both halves agree, with the higher chance.
            const words = both.length === 2 && both[0].cond === both[1].cond
                ? said({ cond: both[0].cond, pop: Math.max(both[0].pop, both[1].pop) })
                : both.map((p, k) => k === 0 ? said(p)
                                    : said(p).charAt(0).toLowerCase() + said(p).slice(1))
                      .join(", then ");
            days.push({
                day: label(base(a), !day),
                text: (day ? deg(day.temp) + " / " : "") + deg(night ? night.temp : null)
                      + "   " + words,
                icon: icons.reduce((x, y) => severity.indexOf(y) > severity.indexOf(x) ? y : x)
            });
        }
        return days;
    }

    function art() {
        let name = conditionIcon || wmoIcons[code] || "cloud";
        // Only the clear and partly-cloudy glyphs have a night variant; rain
        // at night is still rain.
        if (!isDay && (name === "sunny" || name === "pcloudy"))
            name = name === "sunny" ? "night" : "npcloudy";
        return "asteroidz-bar/weather/" + name + ".svg";
    }

    icons: [art()]
    text: valid ? tempC + "°" : "--°"

    // Pinned to the widest reading the pill can ever show, so a temperature
    // crossing zero or going double-digit does not shove the section.
    //
    // widthForText, which keeps the icon's advance: pinning to the label
    // alone left this pill ~28px narrow, so the temperature overflowed its
    // box and sat 3px from the idle glyph beside it.
    fixedWidth: widthForText(widest.width)
    TextMetrics { id: widest; font: root.textFont; text: "-99°" }

    // The pill said the temperature and nothing else, and clicking it did
    // nothing at all -- which for a pill that is visibly a button is worse
    // than not being one.
    onClicked: button => {
        if (button !== Qt.LeftButton || !bar)
            return;
        if (!valid) {
            bar.showMenu(root, [
                { text: "No reading yet", enabled: false }
            ]);
            return;
        }

        const rows = [
            { text: (condition || wmoText[code] || "Unknown") + "  ·  " + tempC + "°C",
              icon: art(), enabled: false, info: true }
        ];
        if (alert !== "")
            rows.push({ text: alert, enabled: false, info: true });
        if (place !== "")
            rows.push({ text: place, enabled: false, info: true });
        if (forecast.length > 0) {
            rows.push({ separator: true });
            for (const d of forecast) {
                rows.push({
                    text: d.day + "   " + d.text,
                    icon: "asteroidz-bar/weather/" + d.icon + ".svg",
                    enabled: false, info: true
                });
            }
        }
        bar.showMenu(root, rows);
    }

    function fetch(url, ok, raw) {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr.status !== 200)
                return;
            try {
                ok(raw ? xhr.responseText : JSON.parse(xhr.responseText));
            } catch (e) {
                // A bad body is a bad body; the next tick tries again.
            }
        };
        xhr.open("GET", url);
        xhr.send();
    }

    // Where we are comes from the shell's Location singleton now, not from
    // here. Two things need it -- this and a solar dynamic wallpaper -- and two
    // resolvers would mean two IP lookups a session and two chances to disagree
    // about where you are. Plugins are told as well; see Location.qml.
    Connections {
        target: Location
        function onChanged() {
            root.lat = Location.lat;
            root.lon = Location.lon;
            if (Cfg.weatherFeed !== "")
                return;
            root.place = Location.place;
            root.refresh();
        }
    }

    Connections {
        target: Cfg
        function onWeatherFeedChanged() {
            root.condition = "";
            root.conditionIcon = "";
            root.alert = "";
            root.place = Location.place;
            root.refresh();
        }
    }

    // An Atom feed of <entry>s: one "Current Conditions: Rain, 6.7°C", one
    // watches-and-warnings, then a title per half-day period ("Monday night:
    // Rain. Low plus 1."). Regexes rather than an XML parser: QML has none
    // worth the name, and every field wanted is in a title.
    function refreshFeed() {
        fetch(Cfg.weatherFeed, xml => {
            const decode = t => t.replace(/&deg;/g, "°").replace(/&amp;/g, "&");
            const feedTitle = /<title>([^<]*)<\/title>/.exec(xml);
            const periods = [];
            let alertText = "";
            const entries = /<entry>([\s\S]*?)<\/entry>/g;
            let m;
            while ((m = entries.exec(xml)) !== null) {
                const title = decode((/<title>([^<]*)<\/title>/.exec(m[1]) || ["", ""])[1]);
                const term = (/<category term="([^"]*)"/.exec(m[1]) || ["", ""])[1];
                if (term === "Current Conditions") {
                    const c = /^Current Conditions:\s*(?:(.*),\s*)?(-?[\d.]+)°C/.exec(title);
                    if (!c)
                        continue;
                    root.tempC = Math.round(parseFloat(c[2]));
                    root.condition = c[1] || "";
                    root.conditionIcon = ecIcon(root.condition);
                    root.valid = true;
                } else if (term === "Warnings and Watches") {
                    if (!/^No watches or warnings/.test(title))
                        alertText = title;
                } else if (term === "Weather Forecasts") {
                    const i = title.indexOf(": ");
                    if (i > 0)
                        periods.push(ecPeriod(title.slice(0, i), title.slice(i + 2)));
                }
            }
            root.alert = alertText;
            // The first period is the one being lived through, so a night
            // there means it is night now; the feed has no other clock.
            if (periods.length > 0)
                root.isDay = !/night/i.test(periods[0].day);
            root.forecast = ecDays(periods);
            if (feedTitle)
                root.place = decode(feedTitle[1]).split(" - ")[0];
        }, true);
    }

    function refresh() {
        if (Cfg.weatherFeed !== "") {
            refreshFeed();
            return;
        }
        if (lat === 0 && lon === 0)
            return;
        // The daily block rides along on the request that was already being
        // made: one round trip, and the popover has something to show the
        // moment it is opened rather than starting a fetch on click.
        fetch("https://api.open-meteo.com/v1/forecast?latitude=" + lat.toFixed(4)
              + "&longitude=" + lon.toFixed(4)
              + "&current=temperature_2m,is_day,weather_code"
              + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
              + "&forecast_days=4&timezone=auto",
              data => {
                  if (!data.current)
                      return;
                  root.tempC = Math.round(data.current.temperature_2m);
                  root.code = data.current.weather_code;
                  root.isDay = data.current.is_day === 1;
                  root.valid = true;

                  const d = data.daily;
                  if (!d || !d.time)
                      return;
                  const days = [];
                  for (let i = 0; i < d.time.length; i++) {
                      days.push({
                          day: i === 0 ? "Today"
                             : Qt.formatDate(new Date(d.time[i]), "ddd"),
                          text: Math.round(d.temperature_2m_max[i]) + "°  /  "
                                + Math.round(d.temperature_2m_min[i]) + "°   "
                                + (wmoText[d.weather_code[i]] || ""),
                          icon: wmoIcons[d.weather_code[i]] || "cloud"
                      });
                  }
                  root.forecast = days;
              });
    }

    // The singleton may have answered already -- it resolves once for the whole
    // shell, and this pill can be built long afterwards on a config reload --
    // so take what it holds rather than waiting for a signal that has been and
    // gone.
    Component.onCompleted: {
        if (Cfg.weatherFeed !== "") {
            root.refresh();
        } else if (Location.known) {
            root.lat = Location.lat;
            root.lon = Location.lon;
            root.place = Location.place;
            root.refresh();
        }
    }

    Timer {
        interval: Math.max(1, Cfg.weatherInterval) * 60 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
}
