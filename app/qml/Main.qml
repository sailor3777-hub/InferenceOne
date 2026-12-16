// InferenceOne — пульт локального движка в корпусе Trading Console.
// Координаты — «единицы сцены» 1840×1160, сцена масштабируется под окно.
import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import QtQuick.Dialogs
import Console 1.0

Window {
    id: win
    visible: true
    width: initialWidth; height: initialHeight
    minimumWidth: 640; minimumHeight: 404
    flags: Qt.Window | Qt.FramelessWindowHint
    color: "transparent"
    title: "InferenceOne"

    readonly property var v: term.v
    readonly property real k: Math.min(width / 1840, height / 1160)

    function openModels() { modelList.model = term.modelList(); modelDlg.open() }
    function openAdvanced() {
        const a = win.v.adv || {}
        advEngine.text = a.engine || ""; advThreads.text = a.threads || ""; advLayers.text = a.gpuLayers || "auto"
        advExtra.text = a.extra || ""; advFa.value = a.flashAttn || "on"; advVision.value = a.vision || "off"
        advMoe.value = a.moeCache || "auto"; advMtp.value = a.mtp || "auto"; advReason.value = a.reasoning || "on"
        advKv.value = a.kvCache || "q8_0"
        advDlg.open()
    }
    function openServer() {
        const s = win.v.srv || {}
        srvPort.text = s.port || ""; srvAuth.value = s.auth || "off"
        srvIf.host = s.host || "127.0.0.1"; srvIf.model = term.interfaces()
        srvBearer.text = s.bearerToken || ""; srvAccess.text = s.accessToken || ""
        srvDlg.open()
    }

    Item {
        id: stage
        width: 1840; height: 1160
        transformOrigin: Item.TopLeft
        scale: win.k
        x: (win.width - 1840 * win.k) / 2
        y: (win.height - 1160 * win.k) / 2

        Body {
            anchors.fill: parent
            textureSize: Qt.size(Math.ceil(width * win.k * Screen.devicePixelRatio), Math.ceil(height * win.k * Screen.devicePixelRatio))
        }
        MouseArea { anchors.fill: parent; onPressed: win.startSystemMove() }   // перетаскивание за корпус

        component Caption: Text {
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            color: "#cfd3dc"; font.family: "Segoe UI"; font.pixelSize: 17; font.bold: true; font.letterSpacing: 1.5
        }
        component Strip: Rectangle {
            property string text
            color: "#262a33"; radius: 10
            Rectangle { y: parent.height - 10; width: parent.width; height: 10; color: parent.color }
            Rectangle { x: 6; y: 1; width: parent.width - 12; height: 2; radius: 1; color: "#1affffff" }
            Text { anchors.centerIn: parent; text: parent.text; color: "#cfd3dc"; font.family: "Segoe UI"; font.pixelSize: 22; font.bold: true; font.letterSpacing: 1.3 }
        }
        // вертикальная шкала из сегментов (VRAM, RAM, CONTEXT)
        component SegBar: Rectangle {
            id: bar
            property real frac: 0
            property int segs: 34
            color: "#0f1a16"; radius: 10
            border.color: "#0a0b0d"; border.width: 3
            Rectangle {
                x: 3; y: 3; width: parent.width - 6; height: 18; radius: 7
                gradient: Gradient { GradientStop { position: 0; color: "#90000000" } GradientStop { position: 1; color: "#00000000" } }
            }
            Column {
                anchors.fill: parent; anchors.margins: 12; spacing: 4
                Repeater {
                    model: bar.segs
                    Rectangle {
                        readonly property int lvl: bar.segs - 1 - index            // 0 — нижний сегмент
                        readonly property bool lit: lvl < Math.round(bar.frac * bar.segs)
                        readonly property real pos: lvl / bar.segs
                        width: parent.width; height: (parent.height - (bar.segs - 1) * 4) / bar.segs; radius: 2
                        color: !lit ? "#16271f" : pos > .88 ? "#d9474f" : pos > .7 ? "#ffd166" : "#7fd8a4"
                        Behavior on color { ColorAnimation { duration: 250 } }
                    }
                }
            }
        }
        // круглый индикатор загрузки (GPU, CPU)
        component Dial: Item {
            id: dial
            property real value: 0      // 0..100
            readonly property real r: width / 2 - 8
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"; strokeColor: "#16271f"; strokeWidth: 9; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: dial.width / 2; centerY: dial.height / 2; radiusX: dial.r; radiusY: dial.r; startAngle: 135; sweepAngle: 270 }
                }
                ShapePath {
                    fillColor: "transparent"; strokeWidth: 9; capStyle: ShapePath.RoundCap
                    strokeColor: dial.value > 90 ? "#d9474f" : dial.value > 70 ? "#ffd166" : "#7fd8a4"
                    PathAngleArc { centerX: dial.width / 2; centerY: dial.height / 2; radiusX: dial.r; radiusY: dial.r; startAngle: 135
                                   sweepAngle: Math.max(.5, 270 * Math.min(100, dial.value) / 100)
                                   Behavior on sweepAngle { NumberAnimation { duration: 400 } } }
                }
            }
            Text { anchors.centerIn: parent; text: Math.round(dial.value) + "%"; color: "#9ff0bf"
                   font.family: "Consolas"; font.pixelSize: 20; font.bold: true }
        }
        // показатель IN / OUT: крупно t/s, мелко — токены
        component Meter: Item {
            id: mt
            property string label
            property string tps
            property string sub
            width: 300; height: 96
            Text { x: 0; y: 0; width: 64; height: 64; verticalAlignment: Text.AlignVCenter; text: mt.label
                   color: "#cfd3dc"; font.family: "Segoe UI"; font.pixelSize: 26; font.bold: true; font.letterSpacing: 2 }
            Panel {
                x: 70; y: 0; width: 230; height: 64
                Row {
                    anchors.centerIn: parent; spacing: 8
                    Text { text: mt.tps; color: "#9ff0bf"; font.family: "Consolas"; font.pixelSize: 30; font.bold: true }
                    Text { anchors.baseline: parent.children[0].baseline; text: "t/s"; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 17 }
                }
            }
            Text { x: 70; y: 70; width: 230; horizontalAlignment: Text.AlignHCenter; text: mt.sub
                   color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 15 }
        }

        /* ===== левая колонка: модель и настройки ===== */
        ConsoleButton { x: 40; y: 150; width: 340; height: 64; fontSize: 22; text: "MODEL PATH"; onClicked: folderDlg.open() }
        Text { x: 40; y: 222; width: 340; height: 22; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
               text: win.v.folder || ""; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 14 }
        ConsoleButton { x: 40; y: 262; width: 340; height: 64; fontSize: 22; text: "MODEL"; onClicked: openModels() }

        Caption { x: 40; y: 362; width: 340; height: 22; text: "CONTEXT" }
        Field { x: 40; y: 388; width: 340; height: 64; key: "ctx"; value: win.v.ctx || "" }
        Text { x: 40; y: 458; width: 340; horizontalAlignment: Text.AlignHCenter; text: "tokens"
               color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 14 }

        ConsoleButton { x: 40; y: 504; width: 340; height: 64; fontSize: 22; text: "ADVANCED"; onClicked: openAdvanced() }
        ConsoleButton { x: 40; y: 600; width: 340; height: 64; fontSize: 22; text: "SERVER SETTINGS"; onClicked: openServer() }

        Strip { x: 40; y: 716; width: 340; height: 54; text: "SERVER" }
        Panel {
            x: 40; y: 770; width: 340; height: 56; radius: 0
            TextInput {
                id: addr
                anchors.fill: parent; anchors.margins: 10
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: win.v.address || ""
                color: activeFocus ? "#ffd166" : "#9ff0bf"; selectionColor: "#2c5a43"
                font.family: "Consolas"; font.pixelSize: 22; font.bold: true
                selectByMouse: true; clip: true
                onEditingFinished: { term.setAddress(text); text = Qt.binding(() => win.v.address || "") }
                Keys.onReturnPressed: focus = false
                Keys.onEnterPressed: focus = false
            }
            Text { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                   visible: (!!win.v.authOn || !!win.v.authOpen) && !addr.activeFocus
                   text: win.v.authOn ? "AUTH" : "OPEN"; color: win.v.authOn ? "#ffd166" : "#d9474f"
                   font.family: "Consolas"; font.pixelSize: 11; font.bold: true }
        }
        Panel {
            x: 40; y: 826; width: 340; height: 86; topRadius: 0
            Column {
                anchors.centerIn: parent; width: parent.width - 28; spacing: 4
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
                       text: win.v.modelName || ""; color: win.v.modelOk ? "#ffd166" : "#d9474f"
                       font.family: "Consolas"; font.pixelSize: 15; font.bold: true }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter
                       text: win.v.modelInfo || ""; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 14 }
            }
        }

        /* ===== ресурсы ===== */
        Caption { x: 430; y: 146; width: 110; height: 24; text: "VRAM" }
        SegBar { x: 430; y: 174; width: 110; height: 590; frac: win.v.vramFrac || 0 }
        Text { x: 410; y: 770; width: 150; horizontalAlignment: Text.AlignHCenter; text: win.v.vramText || ""
               color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 14 }
        Caption { x: 570; y: 146; width: 110; height: 24; text: "RAM" }
        SegBar { x: 570; y: 174; width: 110; height: 590; frac: win.v.ramFrac || 0 }
        Text { x: 550; y: 770; width: 150; horizontalAlignment: Text.AlignHCenter; text: win.v.ramText || ""
               color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 14 }

        ConsoleButton {
            x: 430; y: 808; width: 250; height: 64; fontSize: 26
            text: win.v.state === "loading" ? "LOADING" : "RUN"
            base: "#2fa866"; on: !!win.v.running; onTextColor: "#ffffff"
            onClicked: term.run()
        }
        Panel {
            x: 430; y: 892; width: 250; height: 112
            Row {
                anchors.centerIn: parent; spacing: 18
                Dial { width: 96; height: 96; value: win.v.gpu || 0 }
                Rectangle { width: 2; height: 80; anchors.verticalCenter: parent.verticalCenter; color: "#22402f" }
                Dial { width: 96; height: 96; value: win.v.cpu || 0 }
            }
        }
        Caption { x: 430; y: 1010; width: 125; height: 24; text: "GPU" }
        Caption { x: 555; y: 1010; width: 125; height: 24; text: "CPU" }

        /* ===== центр: лог движка ===== */
        Strip { x: 730; y: 46; width: 560; height: 54; text: "LOG" }
        Panel {
            x: 730; y: 100; width: 560; height: 958; radius: 10
            ListView {
                id: logView
                x: 12; y: 10; width: parent.width - 24; height: parent.height - 20
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: ListModel { id: logModel }
                property bool follow: true
                onMovementEnded: follow = atYEnd
                delegate: Text {
                    width: logView.width; wrapMode: Text.WrapAnywhere
                    text: model.t; color: model.c
                    font.family: "Consolas"; font.pixelSize: 13; lineHeight: 1.15
                }
                Text {
                    anchors.centerIn: parent; visible: logModel.count === 0
                    text: "engine is idle\npick a model and press RUN"; horizontalAlignment: Text.AlignHCenter
                    color: "#3d5f4d"; font.family: "Consolas"; font.pixelSize: 17; lineHeight: 1.4
                }
            }
            Connections {
                target: term
                function onLogLines(lines) {
                    for (const l of lines) logModel.append(l)
                    if (logModel.count > 4000) logModel.remove(0, logModel.count - 4000)
                    if (logView.follow) logView.positionViewAtEnd()
                }
            }
        }

        /* ===== правая колонка: скорость, управление, контекст ===== */
        Meter { x: 1320; y: 230; label: "IN"; tps: win.v.inTps || "—"; sub: win.v.inTok || "" }
        Meter { x: 1320; y: 370; label: "OUT"; tps: win.v.outTps || "—"; sub: win.v.outTok || "" }

        ConsoleButton { x: 1350; y: 600; width: 200; height: 60; fontSize: 24; text: "EJECT"
                        active: !!win.v.running; onClicked: term.eject() }
        ConsoleButton { x: 1350; y: 700; width: 200; height: 60; fontSize: 24; text: "EXIT"
                        base: "#b8323b"; onClicked: term.exitApp() }

        Text { x: 1650; y: 120; width: 140; horizontalAlignment: Text.AlignHCenter; text: win.v.ctxMaxText || ""
               color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 14 }
        SegBar { x: 1665; y: 146; width: 110; height: 790; segs: 46; frac: win.v.ctxFrac || 0 }
        Text { x: 1650; y: 942; width: 140; horizontalAlignment: Text.AlignHCenter; text: win.v.ctxText || "0"
               color: "#9ff0bf"; font.family: "Consolas"; font.pixelSize: 16; font.bold: true }
        Caption { x: 1650; y: 966; width: 140; height: 24; text: "CONTEXT" }

        /* ===== статус ===== */
        Panel {
            x: 560; y: 1080; width: 720; height: 40
            readonly property var st: win.v.status || ({})
            Row {
                x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 14
                Rectangle {
                    width: 10; height: 10; radius: 5; anchors.verticalCenter: parent.verticalCenter
                    color: parent.parent.st.dot === "off" ? "#d9474f" : parent.parent.st.dot === "warn" ? "#f0a020" : "#2fa866"
                    Rectangle { anchors.centerIn: parent; width: 20; height: 20; radius: 10; color: parent.color; opacity: .3; z: -1 }
                }
                Text { text: parent.parent.st.label || ""; color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 15; font.bold: true; font.letterSpacing: 1.2 }
                Text { text: parent.parent.st.feed || ""; color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 15 }
                Text { text: parent.parent.st.clock || ""; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 15 }
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                width: 300; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft
                text: parent.st.msg || ""; color: parent.st.msgColor || "#ffd166"
                font.family: "Consolas"; font.pixelSize: 15
            }
        }

        // уголок для изменения размера окна
        Item {
            x: 1760; y: 985; width: 50; height: 50
            Repeater { model: 3; Rectangle { x: 44 - (index + 1) * 12; y: 40; width: (index + 1) * 12; height: 2; rotation: -45; transformOrigin: Item.Right; color: "#55ffffff" } }
            MouseArea { anchors.fill: parent; cursorShape: Qt.SizeFDiagCursor; onPressed: win.startSystemResize(Qt.RightEdge | Qt.BottomEdge) }
        }

        /* ===== окна ===== */
        Dialog {
            id: modelDlg
            title: "MODEL"
            minWidth: 900
            buttons: [{ text: "CLOSE", role: "cancel" }]
            onButton: close()
            Panel {
                width: parent.width; height: 460
                ListView {
                    id: modelList
                    x: 10; y: 10; width: parent.width - 20; height: parent.height - 20
                    clip: true; boundsBehavior: Flickable.StopAtBounds; spacing: 2
                    delegate: Rectangle {
                        readonly property bool cur: modelData.name === win.v.modelName
                        width: modelList.width; height: 46; radius: 6
                        color: cur ? "#2c5a43" : rowMa.containsMouse ? "#16271f" : "transparent"
                        Column {
                            x: 12; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 120
                            Text { width: parent.width; elide: Text.ElideMiddle; text: modelData.name
                                   color: cur ? "#ffd166" : "#9ff0bf"; font.family: "Consolas"; font.pixelSize: 16; font.bold: true }
                            Text { width: parent.width; elide: Text.ElideMiddle; text: modelData.dir
                                   color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 12 }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                               text: modelData.size; color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 15 }
                        MouseArea { id: rowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { term.pickModel(modelData.path); modelDlg.close() } }
                    }
                    Text { anchors.centerIn: parent; visible: modelList.count === 0; text: "no .gguf files in this folder — use MODEL PATH"
                           color: "#3d5f4d"; font.family: "Consolas"; font.pixelSize: 16 }
                }
            }
        }

        component Choice: Item {
            id: ch
            property string label
            property var options: []
            property string value
            width: parent ? parent.width : 600; height: 48
            Text { anchors.verticalCenter: parent.verticalCenter; text: ch.label; color: "#9aa1ad"
                   font.family: "Segoe UI"; font.pixelSize: 16; font.letterSpacing: 1 }
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 360; height: 40; radius: 20; color: "#262a33"; border.color: "#14161b"; border.width: 1
                Row {
                    anchors.fill: parent; anchors.margins: 3; spacing: 3
                    Repeater {
                        model: ch.options
                        Rectangle {
                            width: (parent.width - 3 * (ch.options.length - 1)) / ch.options.length; height: parent.height; radius: height / 2
                            color: ch.value === modelData ? "#33ffffff" : "transparent"
                            Text { anchors.centerIn: parent; text: modelData.toUpperCase(); color: "#cfd3dc"; opacity: ch.value === modelData ? 1 : .5
                                   font.family: "Segoe UI"; font.pixelSize: 15; font.bold: true; font.letterSpacing: 1.2 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ch.value = modelData }
                        }
                    }
                }
            }
        }
        Dialog {
            id: advDlg
            title: "ADVANCED"
            minWidth: 760
            buttons: [{ text: "SAVE", color: "#2fa866", role: "primary" }, { text: "CANCEL", role: "cancel" }]
            onButton: (i) => {
                if (i === 0) term.saveAdvanced({ engine: advEngine.text, threads: advThreads.text, gpuLayers: advLayers.text,
                                                 flashAttn: advFa.value, vision: advVision.value, moeCache: advMoe.value,
                                                 mtp: advMtp.value, kvCache: advKv.value, reasoning: advReason.value, extra: advExtra.text })
                close()
            }
            Input { id: advEngine; label: "ENGINE"; placeholder: "llama-server.exe" }
            Input { id: advLayers; label: "GPU LAYERS"; placeholder: "auto" }
            Input { id: advThreads; label: "CPU THREADS"; placeholder: "auto" }
            Choice { id: advFa; label: "FLASH ATTENTION"; options: ["on", "auto", "off"] }
            Choice { id: advKv; label: "KV CACHE"; options: ["q8_0", "q4_0", "f16"] }
            Choice { id: advMoe; label: "MOE CACHE"; options: ["auto", "on", "off"] }
            Choice { id: advMtp; label: "MTP (SPECULATIVE)"; options: ["auto", "on", "off"] }
            Choice { id: advReason; label: "REASONING"; options: ["on", "off"] }
            Choice { id: advVision; label: "VISION (MMPROJ)"; options: ["on", "off"] }
            Input { id: advExtra; label: "EXTRA ARGS"; placeholder: "e.g. --temp 0.6" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 13
                   text: "auto = Unsloth Studio rules. GPU LAYERS auto: the engine fits what it can into VRAM, the rest of the MoE experts stays in RAM. " +
                         "KV CACHE q8_0: context takes half the VRAM, the rest goes to the expert cache; q4_0 halves it again (1M context on MSI Claw). " +
                         "MOE CACHE auto: hot experts cached in VRAM for Qwen4 when experts spill. MTP auto: built-in draft head up to 256K context. " +
                         "Changes apply on next RUN." }
        }

        // токен: поле + GENERATE / COPY
        component TokenRow: Column {
            id: tr
            property alias label: tin.label
            property alias text: tin.text
            signal edited()   // изменил пользователь, а не openServer()
            width: parent ? parent.width : 600; spacing: 4
            Input { id: tin; placeholder: "empty" }
            Connections { target: tin.input; function onTextEdited() { tr.edited() } }
            Row {
                anchors.right: parent.right; spacing: 10
                ConsoleButton { width: 130; height: 36; fontSize: 14; text: "GENERATE"; onClicked: { tin.text = term.newToken(); tr.edited() } }
                ConsoleButton { width: 130; height: 36; fontSize: 14; text: "COPY"; active: tin.text !== ""
                                onClicked: { tin.input.selectAll(); tin.input.copy(); tin.input.deselect(); term.say("token copied", "#7fd8a4") } }
            }
        }
        Dialog {
            id: srvDlg
            title: "SERVER SETTINGS"
            minWidth: 760
            buttons: [{ text: "SAVE", color: "#2fa866", role: "primary" }, { text: "CANCEL", role: "cancel" }]
            onButton: (i) => {
                if (i === 0) term.saveServer({ host: srvIf.host, port: srvPort.text, auth: srvAuth.value,
                                               bearerToken: srvBearer.text, accessToken: srvAccess.text })
                close()
            }
            Input { id: srvPort; label: "PORT"; placeholder: "8080" }
            Item {
                width: parent.width; height: 30
                Text { anchors.verticalCenter: parent.verticalCenter; text: "LISTEN ON"; color: "#9aa1ad"
                       font.family: "Segoe UI"; font.pixelSize: 16; font.letterSpacing: 1 }
                ConsoleButton { anchors.right: parent.right; width: 130; height: 30; fontSize: 14; text: "REFRESH"
                                onClicked: srvIf.model = term.interfaces() }
            }
            Panel {
                width: parent.width; height: Math.min(6, Math.max(2, srvIf.count)) * 40 + 16
                ListView {
                    id: srvIf
                    property string host: ""
                    x: 8; y: 8; width: parent.width - 16; height: parent.height - 16
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    delegate: Rectangle {
                        readonly property bool sel: modelData.ip === srvIf.host
                        width: srvIf.width; height: 40; radius: 6
                        color: sel ? "#2c5a43" : ifMa.containsMouse ? "#16271f" : "transparent"
                        Rectangle {   // галочка
                            x: 10; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 4
                            color: "#0a0f0d"; border.color: sel ? "#9ff0bf" : "#3d5f4d"; border.width: 2
                            Text { anchors.centerIn: parent; visible: sel; text: "✓"; color: "#9ff0bf"; font.pixelSize: 17; font.bold: true }
                        }
                        Text { x: 44; width: 190; anchors.verticalCenter: parent.verticalCenter; text: modelData.ip
                               color: sel ? "#ffd166" : "#9ff0bf"; font.family: "Consolas"; font.pixelSize: 17; font.bold: true }
                        Text { x: 240; width: parent.width - 252; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                               text: modelData.name; color: "#7fd8a4"; font.family: "Consolas"; font.pixelSize: 14 }
                        MouseArea { id: ifMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: srvIf.host = modelData.ip }
                    }
                }
            }
            Choice { id: srvAuth; label: "AUTHENTICATION"; options: ["on", "off"] }
            // ввели токен — значит, нужна проверка: включаем её сами (выключить можно вручную)
            TokenRow { id: srvBearer; label: "BEARER TOKEN"; onEdited: if (text !== "") srvAuth.value = "on" }
            TokenRow { id: srvAccess; label: "ACCESS TOKEN"; onEdited: if (text !== "") srvAuth.value = "on" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: "#4f8a69"; font.family: "Consolas"; font.pixelSize: 13
                   text: "AUTHENTICATION on: the engine answers only requests carrying one of the tokens, sent as " +
                         "\"Authorization: Bearer <token>\" or \"X-Api-Key: <token>\". Both tokens are accepted the same way — " +
                         "put the ACCESS TOKEN into harnesses that insist on an \"Access token\" field. " +
                         "Entering a token turns AUTHENTICATION on. Off: any token (or none) is accepted — allowed only on 127.0.0.1; " +
                         "on a network address the engine will not start without a token. Changes apply on next RUN (EJECT first)." }
        }
    }

    FolderDialog {
        id: folderDlg
        title: "Folder with .gguf models"
        currentFolder: "file:///" + (win.v.folder || "").replace(/\\/g, "/")
        onAccepted: term.setFolder(selectedFolder.toString())
    }
}
