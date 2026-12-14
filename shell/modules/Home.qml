// Home Assistant: a thermostat to set and switches to flip.
//
//   home-assistant {
//       url "http://localhost:8123"
//       token "<long-lived access token>"
//       entities "climate.downstairs,switch.lamp"
//   }
//
// Drawn as the thermostat on the wall: a steel ring around a round face with
// the SETPOINT large in the middle, the face orange while it heats and blue
// while it cools. The pill is a small one; clicking it opens a large one that
// is used the same way -- turn the ring (drag around it, or scroll) and the
// setpoint follows. Below it are the modes and a switch per plug or light.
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

    // entity_id -> the state object Home Assistant returned. Not `states`:
    // that is Item's own list of State objects.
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

    function faceColor(a) {
        return a === "heating" || a === "preheating" ? "#f26b1d"
             : a === "cooling" ? "#2f7df6"
             : "#101010";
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

    function take(list) {
        const next = Object.assign({}, entityStates);
        for (const s of list)
            if (entities.indexOf(s.entity_id) >= 0)
                next[s.entity_id] = s;
        entityStates = next;
    }

    function refresh() {
        if (token === "") {
            error = "No token in home-assistant { }";
            return;
        }
        for (const id of entities)
            request("GET", "/api/states/" + id, null, s => root.take([s]));
    }

    // A service call answers with the states it changed, so the panel shows
    // the result without waiting for the next poll.
    function call(domain, service, data) {
        request("POST", "/api/services/" + domain + "/" + service, data, changed => root.take(changed));
    }

    // ── the thermostat, at any size ────────────────────────────────────────
    //
    // Large, it carries what the real one does: ticks around the edge, the
    // span between the room and the setpoint lit, the room temperature beside
    // its tick, and what it is doing above the number. Small, it is only the
    // ring, the face and the number -- detail at pill size is noise.
    component Dial: Rectangle {
        id: dial
        // Inline components cannot see the ids of the file around them.
        required property var home
        property bool big: false
        readonly property real d: width
        // 300 degrees of travel, open at the bottom, as on the wall.
        function angleOf(t) {
            return (-150 + 300 * (t - dial.home.minTemp) / (dial.home.maxTemp - dial.home.minTemp)) * Math.PI / 180;
        }

        height: width
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: "#ececec" }
            GradientStop { position: 0.5; color: "#b4b4b4" }
            GradientStop { position: 1; color: "#6e6e6e" }
        }

        Rectangle {
            id: face
            anchors.fill: parent
            anchors.margins: Math.max(2, Math.round(dial.d * (dial.big ? 0.06 : 0.09)))
            radius: width / 2
            color: dial.home.faceColor(dial.home.action)
            Behavior on color { ColorAnimation { duration: 400 } }

            Canvas {
                id: ticks
                visible: dial.big
                anchors.fill: parent
                readonly property var deps: [dial.home.target, dial.home.attr("current_temperature"), width]
                onDepsChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    if (dial.home.target === null && !dial.home.climate)
                        return;
                    const r = width / 2;
                    const cur = dial.home.attr("current_temperature");
                    const lo = Math.min(cur === null ? dial.home.target : cur, dial.home.target === null ? cur : dial.home.target);
                    const hi = Math.max(cur === null ? dial.home.target : cur, dial.home.target === null ? cur : dial.home.target);
                    const n = 120;
                    ctx.translate(r, r);
                    for (let i = 0; i <= n; i++) {
                        const t = dial.home.minTemp + (dial.home.maxTemp - dial.home.minTemp) * i / n;
                        const lit = dial.home.target !== null && cur !== null && t >= lo && t <= hi;
                        ctx.strokeStyle = lit ? "rgba(255,255,255,0.95)" : "rgba(255,255,255,0.28)";
                        ctx.lineWidth = Math.max(1, r * 0.012);
                        const a = dial.angleOf(t);
                        const r0 = r * 0.84, r1 = r * 0.95;
                        ctx.beginPath();
                        ctx.moveTo(Math.sin(a) * r0, -Math.cos(a) * r0);
                        ctx.lineTo(Math.sin(a) * r1, -Math.cos(a) * r1);
                        ctx.stroke();
                    }
                    // The setpoint and the room: a longer, heavier tick each.
                    for (const t of [dial.home.target, cur]) {
                        if (t === null)
                            continue;
                        const a = dial.angleOf(Math.min(dial.home.maxTemp, Math.max(dial.home.minTemp, t)));
                        ctx.strokeStyle = "#ffffff";
                        ctx.lineWidth = Math.max(2, r * 0.025);
                        ctx.beginPath();
                        ctx.moveTo(Math.sin(a) * r * 0.78, -Math.cos(a) * r * 0.78);
                        ctx.lineTo(Math.sin(a) * r * 0.97, -Math.cos(a) * r * 0.97);
                        ctx.stroke();
                    }
                }
            }

            // The room temperature, just inside its own tick.
            Text {
                readonly property var cur: dial.home.attr("current_temperature")
                readonly property real a: dial.angleOf(cur === null ? 0
                    : Math.min(dial.home.maxTemp, Math.max(dial.home.minTemp, cur)))
                visible: dial.big && cur !== null && dial.home.target !== null
                         && Math.abs(cur - dial.home.target) >= dial.home.step
                text: cur === null ? "" : cur
                color: "#ffffff"
                font.family: Cfg.fontFamily
                font.pixelSize: Math.round(dial.d * 0.055)
                x: face.width / 2 + Math.sin(a) * face.width * 0.33 - width / 2
                y: face.height / 2 - Math.cos(a) * face.width * 0.33 - height / 2
            }

            Text {
                visible: dial.big
                anchors.horizontalCenter: parent.horizontalCenter
                y: face.height * 0.24
                text: dial.home.action === "heating" || dial.home.action === "preheating" ? "HEATING"
                    : dial.home.action === "cooling" ? "COOLING"
                    : dial.home.action === "fan" ? "FAN"
                    : dial.home.eco ? "ECO"
                    : ""
                color: dial.home.eco && dial.home.action === "idle" ? "#7ed957" : "#ffffff"
                font.family: Cfg.fontFamily
                font.pixelSize: Math.round(dial.d * 0.06)
                font.letterSpacing: dial.d * 0.008
            }

            Icon {
                visible: !dial.big && dial.home.action === "fan"
                anchors.centerIn: parent
                name: "asteroidz-bar/fan.svg"
                size: Math.round(parent.width * 0.6)
                tint: "#ffffff"
            }

            Row {
                visible: dial.big || dial.home.action !== "fan"
                anchors.centerIn: parent
                Text {
                    text: !dial.home.climate ? "--"
                        : dial.home.target === null ? (dial.big ? "OFF" : "off")
                        : Math.floor(dial.home.target)
                    color: "#ffffff"
                    font.family: Cfg.fontFamily
                    font.pixelSize: Math.round(dial.d * (dial.home.target === null ? 0.18 : dial.big ? 0.3 : 0.42))
                    font.weight: Font.Light
                }
                // A half degree is a small raised 5, the way the Nest writes it.
                Text {
                    visible: dial.home.target !== null && dial.home.target % 1 !== 0
                    text: "5"
                    color: "#ffffff"
                    font.family: Cfg.fontFamily
                    font.pixelSize: Math.round(dial.d * (dial.big ? 0.1 : 0.2))
                    font.weight: Font.Light
                }
            }
        }

        // Turned like the ring on the wall: clockwise is warmer, one tick per
        // step. The angle is accumulated, so a slow turn still gets there.
        MouseArea {
            enabled: dial.big
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            property real last: 0
            property real turned: 0
            function angleAt(m) {
                return Math.atan2(m.x - width / 2, -(m.y - height / 2)) * 180 / Math.PI;
            }
            onPressed: m => { last = angleAt(m); turned = 0; }
            onPositionChanged: m => {
                const a = angleAt(m);
                let delta = a - last;
                if (delta > 180) delta -= 360;
                if (delta < -180) delta += 360;
                last = a;
                turned += delta;
                const per = 300 / ((dial.home.maxTemp - dial.home.minTemp) / dial.home.step);
                while (turned >= per) { dial.home.nudge(1); turned -= per; }
                while (turned <= -per) { dial.home.nudge(-1); turned += per; }
            }
            onWheel: w => dial.home.nudge(w.angleDelta.y > 0 ? 1 : -1)
        }
    }

    leadingSpace: iconSize
    paddingX: 0

    Dial {
        home: root
        parent: root.leadingSlot
        width: parent.width
    }

    Component {
        id: panel

        Item {
            implicitWidth: Math.max(Cfg.em(17), Cfg.popoverWidth)
            implicitHeight: col.implicitHeight

            Column {
                id: col
                width: parent.width
                spacing: Cfg.em(0.6)

                Text {
                    visible: root.error !== ""
                    width: parent.width
                    text: root.error
                    color: Cfg.urgent
                    font.family: Cfg.fontFamily
                    font.pixelSize: Cfg.fontPixelSize
                    wrapMode: Text.Wrap
                }

                Dial {
                    home: root
                    visible: root.climate !== null
                    big: true
                    width: Cfg.em(14)
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Text {
                    visible: root.climate !== null
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.climate ? root.name(root.climate)
                          + (root.attr("current_humidity") !== null
                             ? "   ·   " + root.attr("current_humidity") + "% humidity" : "")
                          : ""
                    color: Cfg.fg
                    opacity: 0.7
                    font.family: Cfg.fontFamily
                    font.pixelSize: Math.round(Cfg.fontPixelSize * 0.85)
                }

                // The modes the thermostat offers, and Eco, which on a Nest is
                // a preset rather than a mode.
                Row {
                    visible: root.climate !== null
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Cfg.em(0.3)
                    Repeater {
                        model: (root.attr("hvac_modes") || []).concat(
                            (root.attr("preset_modes") || []).indexOf("eco") >= 0 ? ["eco"] : [])
                        Rectangle {
                            required property string modelData
                            readonly property bool active: modelData === "eco" ? root.eco
                                : root.climate && root.climate.state === modelData
                            width: label.implicitWidth + Cfg.em(0.9)
                            height: label.implicitHeight + Cfg.em(0.35)
                            radius: height / 2
                            color: active ? (modelData === "heat" ? "#f26b1d"
                                           : modelData === "cool" ? "#2f7df6"
                                           : modelData === "eco" ? "#3f8f2f"
                                           : Cfg.focusBg)
                                          : Qt.rgba(1, 1, 1, 0.08)
                            Text {
                                id: label
                                anchors.centerIn: parent
                                text: ({ heat: "Heat", cool: "Cool", heat_cool: "Heat·Cool",
                                         off: "Off", eco: "Eco", auto: "Auto",
                                         dry: "Dry", fan_only: "Fan" })[modelData] || modelData
                                color: parent.active ? "#ffffff" : Cfg.fg
                                font.family: Cfg.fontFamily
                                font.pixelSize: Math.round(Cfg.fontPixelSize * 0.85)
                            }
                            TapHandler {
                                onTapped: {
                                    if (modelData === "eco")
                                        root.call("climate", "set_preset_mode",
                                                  { entity_id: root.climate.entity_id,
                                                    preset_mode: root.eco ? "none" : "eco" });
                                    else
                                        root.call("climate", "set_hvac_mode",
                                                  { entity_id: root.climate.entity_id,
                                                    hvac_mode: modelData });
                                }
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }

                Rectangle {
                    visible: root.climate !== null && root.switches.length > 0
                    width: parent.width
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.1)
                }

                Repeater {
                    model: root.switches
                    Item {
                        required property var modelData
                        width: col.width
                        height: Math.max(sw.implicitHeight, swName.implicitHeight)
                        Text {
                            id: swName
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.name(modelData)
                            color: Cfg.fg
                            opacity: modelData.state === "unavailable" ? 0.4 : 1
                            font.family: Cfg.fontFamily
                            font.pixelSize: Cfg.fontPixelSize
                        }
                        Toggle {
                            id: sw
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            on: modelData.state === "on"
                            enabled: modelData.state !== "unavailable"
                            onToggled: root.call(modelData.entity_id.split(".")[0], "toggle",
                                                 { entity_id: modelData.entity_id })
                        }
                    }
                }
            }
        }
    }

    onClicked: button => {
        if (button !== Qt.LeftButton || !bar)
            return;
        if (bar.menuBelongsTo(root)) {
            bar.closeMenu();
            return;
        }
        bar.showPanel(root, panel);
        refresh();
    }

    // The wheel turns the thermostat without opening anything.
    onWheel: delta => nudge(delta > 0 ? 1 : -1)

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
