pragma Singleton

// Home Assistant: a thermostat to set and switches to flip.
//
//   home-assistant {
//       url "http://localhost:8123"
//       token "<long-lived access token>"
//       entities "climate.downstairs,switch.lamp"
//   }
//
// A singleton rather than part of the pill: the pill is built once per bar,
// and a bar is built once per monitor, so on two screens there were two
// pollers, and a setpoint dialled on one screen stayed stale on the other
// until its own next poll. modules/Home.qml only draws what is here.
//
// REST, polled, rather than the websocket API: a handful of entities read
// every 30 seconds costs nothing, and a poll needs no reconnect logic.

import Quickshell
import QtQuick
import "."

Singleton {
    id: root

    readonly property var cfg: BarConfig.groups["home-assistant"] || ({})
    readonly property string url: Cfg.str(cfg, "url", "http://localhost:8123").replace(/\/+$/, "")
    readonly property string token: Cfg.str(cfg, "token", "")
    readonly property var entities: Cfg.modules(Cfg.str(cfg, "entities", ""))

    // entity_id -> the state object Home Assistant returned.
    property var entityStates: ({})
    property string error: ""

    readonly property var climate: {
        for (const id of entities)
            if (id.startsWith("climate.") && entityStates[id])
                return entityStates[id];
        return null;
    }
    readonly property var switches: {
        const out = [];
        for (const id of entities)
            if (!id.startsWith("climate.") && entityStates[id])
                out.push(entityStates[id]);
        return out;
    }

    function attr(key) {
        const v = climate ? climate.attributes[key] : null;
        return v === undefined ? null : v;
    }

    readonly property string action: attr("hvac_action") || ""
    readonly property bool eco: attr("preset_mode") === "eco"
    readonly property var current: attr("current_temperature")
    // A heat-cool range is dialled by its low end; the high end moves with it.
    readonly property var reported: attr("temperature") !== null ? attr("temperature")
                                  : attr("target_temp_low")
    // The setpoint being dialled, ahead of Home Assistant: a Nest answers
    // through Google's cloud, and a dial that snapped back to the old value
    // until it did would be unusable. Held until the device reports it.
    property var wanted: null
    readonly property var target: wanted !== null ? wanted : reported
    readonly property real step: attr("target_temp_step") || 0.5
    readonly property real minTemp: attr("min_temp") || 10
    readonly property real maxTemp: attr("max_temp") || 32

    onReportedChanged: if (reported === wanted) wanted = null

    function name(s) {
        return s.attributes.friendly_name || s.entity_id;
    }

    // One step is one tick on the dial.
    function nudge(steps) {
        if (target === null)
            return;     // off: there is no setpoint to move
        const t = Math.round((target + steps * step) / step) * step;
        wanted = Math.min(maxTemp, Math.max(minTemp, t));
        send.restart();
        hold.restart();
    }

    function setMode(mode) {
        if (climate)
            call("climate", "set_hvac_mode", { entity_id: climate.entity_id, hvac_mode: mode });
    }

    // Eco is a preset on a Nest, not a mode.
    function toggleEco() {
        if (climate)
            call("climate", "set_preset_mode",
                 { entity_id: climate.entity_id, preset_mode: eco ? "none" : "eco" });
    }

    function toggle(entityId) {
        call(entityId.split(".")[0], "toggle", { entity_id: entityId });
    }

    function refresh() {
        if (token === "") {
            error = "No token in home-assistant { }";
            return;
        }
        for (const id of entities)
            request("GET", "/api/states/" + id, null, s => root.take([s]));
    }

    // Sent once the ring stops moving, not on every tick it passes.
    Timer {
        id: send
        interval: 600
        onTriggered: {
            if (!root.climate || root.wanted === null)
                return;
            const data = { entity_id: root.climate.entity_id };
            if (root.attr("temperature") !== null) {
                data.temperature = root.wanted;
            } else {
                data.target_temp_low = root.wanted;
                data.target_temp_high = root.attr("target_temp_high")
                                        + root.wanted - root.attr("target_temp_low");
            }
            root.call("climate", "set_temperature", data);
        }
    }
    // A request that never lands should not leave the dial lying forever.
    Timer {
        id: hold
        interval: 30 * 1000
        onTriggered: root.wanted = null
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
                return;
            }
            let v;
            try {
                v = JSON.parse(xhr.responseText);
            } catch (e) {
                root.error = "Home Assistant sent something that is not JSON";
                return;
            }
            root.error = "";
            if (ok)
                ok(v);
        };
        xhr.open(method, url + path);
        xhr.setRequestHeader("Authorization", "Bearer " + token);
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.send(body ? JSON.stringify(body) : null);
    }

    function take(list) {
        const next = Object.assign({}, entityStates);
        for (const s of list)
            if (entities.indexOf(s.entity_id) >= 0)
                next[s.entity_id] = s;
        entityStates = next;
    }

    // A service call answers with the states it changed, so the panel shows
    // the result without waiting for the next poll.
    function call(domain, service, data) {
        request("POST", "/api/services/" + domain + "/" + service, data, changed => root.take(changed));
    }

    // Called later, once: the config arrives a property at a time, and each
    // would otherwise be its own round of requests.
    onTokenChanged: Qt.callLater(refresh)
    onEntitiesChanged: Qt.callLater(refresh)
    Component.onCompleted: Qt.callLater(refresh)

    Timer {
        interval: 30 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
}
