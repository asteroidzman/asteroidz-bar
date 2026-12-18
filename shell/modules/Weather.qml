// Current conditions: one glyph and a temperature. What they are is
// WeatherService's; this file only draws them.

import Quickshell
import QtQuick
import ".."

Pill {
    id: root

    property var bar: null

    icons: [WeatherService.art()]
    text: WeatherService.valid ? WeatherService.tempC + "°" : "--°"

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
        if (!WeatherService.valid) {
            bar.showMenu(root, [
                { text: "No reading yet", enabled: false }
            ]);
            return;
        }

        const rows = [
            { text: (WeatherService.condition || WeatherService.wmoText[WeatherService.code] || "Unknown") + "  ·  " + WeatherService.tempC + "°C",
              icon: WeatherService.art(), enabled: false, info: true }
        ];
        if (WeatherService.alert !== "")
            rows.push({ text: WeatherService.alert, enabled: false, info: true });
        if (WeatherService.place !== "")
            rows.push({ text: WeatherService.place, enabled: false, info: true });
        if (WeatherService.forecast.length > 0) {
            rows.push({ separator: true });
            for (const d of WeatherService.forecast) {
                rows.push({
                    text: d.day + "   " + d.text,
                    icon: "asteroidz-bar/weather/" + d.icon + ".svg",
                    enabled: false, info: true
                });
            }
        }
        bar.showMenu(root, rows);
    }
}
