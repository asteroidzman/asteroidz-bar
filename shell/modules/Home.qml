// Home Assistant: a thermostat to set and switches to flip.
//
//   home-assistant {
//       url "http://localhost:8123"
//       token "<long-lived access token>"
//       entities "climate.downstairs,switch.lamp"
//   }
//
// The pill is the first thermostat's indoor temperature. Its popover holds the
// thermostat's setpoint with a step either side, and a checked row per switch
// or light. The panel stays open while you act, and redraws once Home
// Assistant answers, so what is shown is the device's state, not a guess.
//
// REST, polled, rather than the websocket API: a handful of entities read
// every 30 seconds costs nothing, and a poll needs no reconnect logic.

import QtQuick
import ".."

Pill {
    id: root

    property var bar: null

    readonly property var cfg: BarConfig.groups["home-assistant"] || ({})
    readonly property string url: Cfg.str(cfg, "url", "http://localhost:8123").replace(/\/+$/, "")
    readonly property string token: Cfg.str(cfg, "token", "")
    readonly property var entities: Cfg.modules(Cfg.str(cfg, "entities", ""))

    // entity_id -> the state object Home Assistant returned.
    property var states: ({})
    property string error: ""

    readonly property var climate: {
        for (const id of entities)
            if (id.startsWith("climate.") && states[id])
                return states[id];
        return null;
    }

    // What the thermostat is DOING, not what it is set to: orange while it
    // heats, blue while it cools, a fan while only the fan runs.
    readonly property string action: climate ? climate.attributes.hvac_action || "" : ""
    icons: [action === "fan" ? "asteroidz-bar/fan.svg" : "asteroidz-bar/home.svg"]
    iconTint: action === "heating" || action === "preheating" ? "#ff9f43"
            : action === "cooling" ? "#4ea8ff"
            : Cfg.fg
    text: climate && climate.attributes.current_temperature !== undefined
          && climate.attributes.current_temperature !== null
        ? Math.round(climate.attributes.current_temperature) + "°" : "--°"

    function name(s) {
        return s.attributes.friendly_name || s.entity_id;
    }

    function request(method, path, body, ok) {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (xhr.status !== 200 && xhr.status !== 201) {
                root.error = xhr.status === 401 ? "Token rejected"
                           : xhr.status === 0 ? "Cannot reach " + root.url
                           : "Home Assistant answered " + xhr.status;
                root.redraw();
                return;
            }
            root.error = "";
            if (ok)
                ok(JSON.parse(xhr.responseText));
        };
        xhr.open(method, url + path);
        xhr.setRequestHeader("Authorization", "Bearer " + token);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(body ? JSON.stringify(body) : null);
    }

    function refresh() {
        if (token === "") {
            error = "No token in home-assistant { }";
            return;
        }
        for (const id of entities)
            request("GET", "/api/states/" + id, null, s => {
                const next = Object.assign({}, root.states);
                next[s.entity_id] = s;
                root.states = next;
                root.redraw();
            });
    }

    // A service call answers with the states it changed, so the panel shows
    // the result without waiting for the next poll.
    function call(domain, service, data) {
        request("POST", "/api/services/" + domain + "/" + service, data, changed => {
            const next = Object.assign({}, root.states);
            for (const s of changed)
                if (next[s.entity_id])
                    next[s.entity_id] = s;
            root.states = next;
            root.redraw();
        });
        return false;   // keep the panel open
    }

    // Steps from the setpoint as last ASKED for, not as last reported: three
    // quick wheel ticks are three steps, not the same step sent three times
    // before the first answer is back.
    function setpoint(s, delta) {
        s = states[s.entity_id];
        const a = Object.assign({}, s.attributes);
        const step = a.target_temp_step || 0.5;
        const clamp = t => Math.min(a.max_temp || 99, Math.max(a.min_temp || -99, t));
        const data = { entity_id: s.entity_id };
        if (a.temperature !== undefined && a.temperature !== null) {
            data.temperature = a.temperature = clamp(a.temperature + delta * step);
        } else if (a.target_temp_low !== undefined && a.target_temp_low !== null) {
            data.target_temp_low = a.target_temp_low = clamp(a.target_temp_low + delta * step);
            data.target_temp_high = a.target_temp_high = clamp(a.target_temp_high + delta * step);
        } else {
            return false;   // off: there is no setpoint to move
        }
        const next = Object.assign({}, states);
        next[s.entity_id] = Object.assign({}, s, { attributes: a });
        states = next;
        redraw();
        return call("climate", "set_temperature", data);
    }

    function rows() {
        const out = [];
        if (error !== "")
            out.push({ text: error, enabled: false, info: true });
        for (const id of entities) {
            const s = states[id];
            if (!s)
                continue;
            const a = s.attributes;
            if (id.startsWith("climate.")) {
                const single = a.temperature !== undefined && a.temperature !== null;
                const range = a.target_temp_low !== undefined && a.target_temp_low !== null;
                let target = single ? a.temperature + "°"
                           : range ? a.target_temp_low + "° – " + a.target_temp_high + "°"
                           : "";
                const action = a.hvac_action || s.state;
                out.push({ text: name(s) + "   " + a.current_temperature + "°"
                                 + (target ? "  ·  set " + target : "") + "  ·  " + action,
                           enabled: false, info: true });
                if (single || range) {
                    out.push({ text: "Warmer", act: () => root.setpoint(s, 1) });
                    out.push({ text: "Cooler", act: () => root.setpoint(s, -1) });
                }
                out.push({ separator: true });
            } else {
                const domain = id.split(".")[0];
                out.push({ text: name(s), checked: s.state === "on",
                           enabled: s.state !== "unavailable",
                           act: () => root.call(domain, "toggle", { entity_id: id }) });
            }
        }
        if (out.length > 0 && out[out.length - 1].separator)
            out.pop();
        if (out.length === 0)
            out.push({ text: "No reading yet", enabled: false });
        return out;
    }

    function redraw() {
        if (bar && bar.menuBelongsTo(root))
            bar.showRows(rows());
    }

    onClicked: button => {
        if (button !== Qt.LeftButton || !bar)
            return;
        if (bar.menuBelongsTo(root)) {
            bar.closeMenu();
            return;
        }
        bar.showMenu(root, rows());
        refresh();
    }

    // The wheel nudges the thermostat without opening anything.
    onWheel: delta => {
        if (climate)
            setpoint(climate, delta > 0 ? 1 : -1);
    }

    onTokenChanged: refresh()
    onEntitiesChanged: refresh()
    Component.onCompleted: refresh()

    Timer {
        interval: 30 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
}
