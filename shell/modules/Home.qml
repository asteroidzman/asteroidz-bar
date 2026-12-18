// The Home Assistant pill: the thermostat on the wall, and a panel to use it.
//
// Drawn as the thermostat: a steel ring around a round face with the SETPOINT
// large in the middle, the face orange while it heats and blue while it
// cools. The pill is a small one; clicking it opens a large one that is used
// the same way -- turn the ring (drag around it, or scroll) and the setpoint
// follows. Below it are the modes and a switch per plug or light.
//
// Everything it shows and every request it makes is HomeAssistant's, the
// singleton; this file only draws.

import QtQuick
import ".."

Pill {
    id: root

    property var bar: null

    function faceColor(a) {
        return a === "heating" || a === "preheating" ? "#f26b1d"
             : a === "cooling" ? "#2f7df6"
             : "#101010";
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
        required property var pill
        property bool big: false
        readonly property real d: width
        // 300 degrees of travel, open at the bottom, as on the wall.
        function angleOf(t) {
            return (-150 + 300 * (t - HomeAssistant.minTemp) / (HomeAssistant.maxTemp - HomeAssistant.minTemp)) * Math.PI / 180;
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
            color: dial.pill.faceColor(HomeAssistant.action)
            Behavior on color { ColorAnimation { duration: 400 } }

            Canvas {
                id: ticks
                visible: dial.big
                anchors.fill: parent
                readonly property var deps: [HomeAssistant.target, HomeAssistant.current, width]
                onDepsChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    if (HomeAssistant.target === null && !HomeAssistant.climate)
                        return;
                    const r = width / 2;
                    const cur = HomeAssistant.current;
                    const lo = Math.min(cur === null ? HomeAssistant.target : cur, HomeAssistant.target === null ? cur : HomeAssistant.target);
                    const hi = Math.max(cur === null ? HomeAssistant.target : cur, HomeAssistant.target === null ? cur : HomeAssistant.target);
                    const n = 120;
                    ctx.translate(r, r);
                    for (let i = 0; i <= n; i++) {
                        const t = HomeAssistant.minTemp + (HomeAssistant.maxTemp - HomeAssistant.minTemp) * i / n;
                        const lit = HomeAssistant.target !== null && cur !== null && t >= lo && t <= hi;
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
                    for (const t of [HomeAssistant.target, cur]) {
                        if (t === null)
                            continue;
                        const a = dial.angleOf(Math.min(HomeAssistant.maxTemp, Math.max(HomeAssistant.minTemp, t)));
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
                readonly property var cur: HomeAssistant.current
                readonly property real a: dial.angleOf(cur === null ? 0
                    : Math.min(HomeAssistant.maxTemp, Math.max(HomeAssistant.minTemp, cur)))
                visible: dial.big && cur !== null && HomeAssistant.target !== null
                         && Math.abs(cur - HomeAssistant.target) >= HomeAssistant.step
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
                text: HomeAssistant.action === "heating" || HomeAssistant.action === "preheating" ? "HEATING"
                    : HomeAssistant.action === "cooling" ? "COOLING"
                    : HomeAssistant.action === "fan" ? "FAN"
                    : HomeAssistant.eco ? "ECO"
                    : ""
                color: HomeAssistant.eco && HomeAssistant.action === "idle" ? "#7ed957" : "#ffffff"
                font.family: Cfg.fontFamily
                font.pixelSize: Math.round(dial.d * 0.06)
                font.letterSpacing: dial.d * 0.008
            }

            Icon {
                visible: !dial.big && HomeAssistant.action === "fan"
                anchors.centerIn: parent
                name: "asteroidz-bar/fan.svg"
                size: Math.round(parent.width * 0.6)
                tint: "#ffffff"
            }

            Row {
                visible: dial.big || HomeAssistant.action !== "fan"
                anchors.centerIn: parent
                Text {
                    text: !HomeAssistant.climate ? "--"
                        : HomeAssistant.target === null ? (dial.big ? "OFF" : "off")
                        : Math.floor(HomeAssistant.target)
                    color: "#ffffff"
                    font.family: Cfg.fontFamily
                    font.pixelSize: Math.round(dial.d * (HomeAssistant.target === null ? 0.18 : dial.big ? 0.3 : 0.42))
                    font.weight: Font.Light
                }
                // A half degree is a small raised 5, the way the Nest writes it.
                Text {
                    visible: HomeAssistant.target !== null && HomeAssistant.target % 1 !== 0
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
                const per = 300 / ((HomeAssistant.maxTemp - HomeAssistant.minTemp) / HomeAssistant.step);
                while (turned >= per) { HomeAssistant.nudge(1); turned -= per; }
                while (turned <= -per) { HomeAssistant.nudge(-1); turned += per; }
            }
            onWheel: w => HomeAssistant.nudge(w.angleDelta.y > 0 ? 1 : -1)
        }
    }

    leadingSpace: iconSize
    paddingX: 0

    Dial {
        pill: root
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
                    visible: HomeAssistant.error !== ""
                    width: parent.width
                    text: HomeAssistant.error
                    color: Cfg.urgent
                    font.family: Cfg.fontFamily
                    font.pixelSize: Cfg.fontPixelSize
                    wrapMode: Text.Wrap
                }

                Dial {
                    pill: root
                    visible: HomeAssistant.climate !== null
                    big: true
                    width: Cfg.em(14)
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                Text {
                    visible: HomeAssistant.climate !== null
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: HomeAssistant.climate ? HomeAssistant.name(HomeAssistant.climate)
                          + (HomeAssistant.attr("current_humidity") !== null
                             ? "   ·   " + HomeAssistant.attr("current_humidity") + "% humidity" : "")
                          : ""
                    color: Cfg.fg
                    opacity: 0.7
                    font.family: Cfg.fontFamily
                    font.pixelSize: Math.round(Cfg.fontPixelSize * 0.85)
                }

                // The modes the thermostat offers, and Eco, which on a Nest is
                // a preset rather than a mode.
                Row {
                    visible: HomeAssistant.climate !== null
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Cfg.em(0.3)
                    Repeater {
                        model: (HomeAssistant.attr("hvac_modes") || []).concat(
                            (HomeAssistant.attr("preset_modes") || []).indexOf("eco") >= 0 ? ["eco"] : [])
                        Rectangle {
                            required property string modelData
                            readonly property bool active: modelData === "eco" ? HomeAssistant.eco
                                : HomeAssistant.climate && HomeAssistant.climate.state === modelData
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
                                onTapped: modelData === "eco" ? HomeAssistant.toggleEco()
                                                              : HomeAssistant.setMode(modelData)
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }

                Rectangle {
                    visible: HomeAssistant.climate !== null && HomeAssistant.switches.length > 0
                    width: parent.width
                    height: 1
                    color: Qt.rgba(1, 1, 1, 0.1)
                }

                Repeater {
                    model: HomeAssistant.switches
                    Item {
                        required property var modelData
                        width: col.width
                        height: Math.max(sw.implicitHeight, swName.implicitHeight)
                        Text {
                            id: swName
                            anchors.verticalCenter: parent.verticalCenter
                            text: HomeAssistant.name(modelData)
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
                            onToggled: HomeAssistant.toggle(modelData.entity_id)
                        }
                    }
                }
            }
        }
    }

    onClicked: button => {
        if (button !== Qt.LeftButton || !bar)
            return;
        bar.showPanel(root, panel);
        HomeAssistant.refresh();
    }

    // The wheel turns the thermostat without opening anything.
    onWheel: delta => HomeAssistant.nudge(delta > 0 ? 1 : -1)
}
