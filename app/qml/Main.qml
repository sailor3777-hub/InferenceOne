// InferenceOne — пульт локального движка в корпусе Trading Console.
// Координаты — «единицы сцены» 1840×1160, сцена масштабируется под окно.
import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import QtQuick.Dialogs
import QtQuick.Effects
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

        // карбоновые пластины на шурупах Torx (мышь проходит сквозь них — за них тоже можно таскать окно)
        component Slab: Plate {
            textureSize: Qt.size(Math.ceil(width * win.k * Screen.devicePixelRatio), Math.ceil(height * win.k * Screen.devicePixelRatio))
        }
        Slab { x: 16; y: 120; width: 388; height: 812 }      // модель и настройки
        Slab { x: 408; y: 122; width: 294; height: 930 }     // ресурсы
        Slab { x: 706; y: 26; width: 604; height: 1046 }     // лог
        Slab { x: 1314; y: 196; width: 324; height: 596 }    // скорость и управление
        Slab { x: 1644; y: 108; width: 152; height: 900 }    // контекст

        // гравировка на корпусе: заглавные, без свечения
        component Caption: Text {
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
            font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 17; font.letterSpacing: 2
        }
        // маленький дисплей под одно значение
        component Readout: Panel {
            id: ro
            property alias text: roText.text
            property alias textColor: roText.color
            property int size: 14
            property bool bold: false
            grid: false; radius: 4
            Text { id: roText; anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
                   horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideMiddle
                   color: "#8DFFC4"; font.family: "Consolas"; font.pixelSize: ro.size; font.bold: ro.bold }
        }
        // заголовок панели — выгравирован на пластине
        component Strip: Item {
            property string text
            Text { anchors.centerIn: parent; text: parent.text; color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
                   font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 22; font.letterSpacing: 3 }
            Rectangle { anchors.bottom: parent.bottom; anchors.bottomMargin: 4; anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 60; height: 1; color: "#000000"
                        Rectangle { y: 1; width: parent.width; height: 1; color: "#22AEB5BC" } }
        }
        // вертикальная шкала из сегментов (VRAM, RAM, CONTEXT)
        component SegBar: Panel {
            id: bar
            property real frac: 0
            property int segs: 34
            grid: false
            Column {
                anchors.fill: parent; anchors.margins: 12; spacing: 4
                Repeater {
                    model: bar.segs
                    Rectangle {
                        readonly property int lvl: bar.segs - 1 - index            // 0 — нижний сегмент
                        readonly property bool lit: lvl < Math.round(bar.frac * bar.segs)
                        readonly property real pos: lvl / bar.segs
                        width: parent.width; height: (parent.height - (bar.segs - 1) * 4) / bar.segs; radius: 2
                        color: !lit ? "#0E2419" : pos > .88 ? "#FF2A2A" : pos > .7 ? "#FFB020" : "#8DFFC4"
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
                    fillColor: "transparent"; strokeColor: "#123124"; strokeWidth: 9; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: dial.width / 2; centerY: dial.height / 2; radiusX: dial.r; radiusY: dial.r; startAngle: 135; sweepAngle: 270 }
                }
                ShapePath {
                    fillColor: "transparent"; strokeWidth: 9; capStyle: ShapePath.RoundCap
                    strokeColor: dial.value > 90 ? "#FF2A2A" : dial.value > 70 ? "#FFB020" : "#8DFFC4"
                    PathAngleArc { centerX: dial.width / 2; centerY: dial.height / 2; radiusX: dial.r; radiusY: dial.r; startAngle: 135
                                   sweepAngle: Math.max(.5, 270 * Math.min(100, dial.value) / 100)
                                   Behavior on sweepAngle { NumberAnimation { duration: 400 } } }
                }
            }
            Text { anchors.centerIn: parent; text: Math.round(dial.value) + "%"; color: "#8DFFC4"
                   font.family: "Consolas"; font.pixelSize: 20; font.bold: true }
        }
        // показатель IN / OUT: крупно t/s, мелко — токены
        component Meter: Item {
            id: mt
            property string label
            property string tps
            property string sub
            width: 300; height: 96
            Text { x: 0; y: 0; width: 58; height: 64; verticalAlignment: Text.AlignVCenter; text: mt.label
                   color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
                   font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 26; font.letterSpacing: 3 }
            Panel {
                x: 60; y: 0; width: 228; height: 64
                Row {
                    anchors.centerIn: parent; spacing: 8
                    Text { text: mt.tps; color: "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 30; font.bold: true }
                    Text { anchors.baseline: parent.children[0].baseline; text: "t/s"; color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 17 }
                }
            }
            Readout { x: 60; y: 70; width: 228; height: 24; text: mt.sub; textColor: "#4E9C78"; size: 15 }
        }

        /* ===== левая колонка: модель и настройки ===== */
        ConsoleButton { x: 40; y: 150; width: 340; height: 64; fontSize: 22; text: "MODEL PATH"; onClicked: folderDlg.open() }
        Readout { x: 40; y: 222; width: 340; height: 26; text: win.v.folder || ""; textColor: "#4E9C78" }
        ConsoleButton { x: 40; y: 262; width: 340; height: 64; fontSize: 22; text: "MODEL"; onClicked: openModels() }

        Caption { x: 40; y: 362; width: 340; height: 22; text: "CONTEXT" }
        Field { x: 40; y: 388; width: 340; height: 64; key: "ctx"; value: win.v.ctx || "" }
        Caption { x: 40; y: 458; width: 340; height: 22; text: "TOKENS"; font.pixelSize: 13 }

        ConsoleButton { x: 40; y: 504; width: 340; height: 64; fontSize: 22; text: "ADVANCED"; onClicked: openAdvanced() }
        ConsoleButton { x: 40; y: 600; width: 340; height: 64; fontSize: 22; text: "SERVER SETTINGS"; onClicked: openServer() }

        Strip { x: 40; y: 712; width: 340; height: 54; text: "SERVER" }
        Panel {
            x: 40; y: 770; width: 340; height: 56; radius: 0; grid: false
            TextInput {
                id: addr
                anchors.fill: parent; anchors.margins: 10
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                text: win.v.address || ""
                color: activeFocus ? "#FFB020" : "#8DFFC4"; selectionColor: "#1C4A36"
                font.family: "Consolas"; font.pixelSize: 22; font.bold: true
                selectByMouse: true; clip: true
                onEditingFinished: { term.setAddress(text); text = Qt.binding(() => win.v.address || "") }
                Keys.onReturnPressed: focus = false
                Keys.onEnterPressed: focus = false
            }
            Text { anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                   visible: !!win.v.authOn && !addr.activeFocus; text: "AUTH"; color: "#FFB020"
                   font.family: "Consolas"; font.pixelSize: 11; font.bold: true }
        }
        Panel {
            x: 40; y: 826; width: 340; height: 86; topRadius: 0; grid: false
            Column {
                anchors.centerIn: parent; width: parent.width - 28; spacing: 4
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideMiddle
                       text: win.v.modelName || ""; color: win.v.modelOk ? "#FFB020" : "#FF2A2A"
                       font.family: "Consolas"; font.pixelSize: 15; font.bold: true }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter
                       text: win.v.modelInfo || ""; color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 14 }
            }
        }

        /* ===== ресурсы ===== */
        Caption { x: 430; y: 146; width: 110; height: 24; text: "VRAM" }
        SegBar { x: 430; y: 174; width: 110; height: 590; frac: win.v.vramFrac || 0 }
        Readout { x: 420; y: 770; width: 130; height: 26; text: win.v.vramText || "" }
        Caption { x: 570; y: 146; width: 110; height: 24; text: "RAM" }
        SegBar { x: 570; y: 174; width: 110; height: 590; frac: win.v.ramFrac || 0 }
        Readout { x: 560; y: 770; width: 130; height: 26; text: win.v.ramText || "" }

        ConsoleButton {
            x: 430; y: 808; width: 250; height: 64; fontSize: 26
            text: win.v.state === "loading" ? "LOADING" : "RUN"
            on: !!win.v.running; hasLed: true
            onClicked: term.run()
        }
        Panel {
            x: 430; y: 892; width: 250; height: 112
            Row {
                anchors.centerIn: parent; spacing: 18
                Dial { width: 96; height: 96; value: win.v.gpu || 0 }
                Rectangle { width: 2; height: 80; anchors.verticalCenter: parent.verticalCenter; color: "#123124" }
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
                    color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 17; lineHeight: 1.4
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
        Meter { x: 1340; y: 230; label: "IN"; tps: win.v.inTps || "—"; sub: win.v.inTok || "" }
        Meter { x: 1340; y: 370; label: "OUT"; tps: win.v.outTps || "—"; sub: win.v.outTok || "" }

        ConsoleButton { x: 1350; y: 600; width: 200; height: 60; fontSize: 24; text: "EJECT"
                        active: !!win.v.running; onClicked: term.eject() }
        ConsoleButton { x: 1350; y: 700; width: 200; height: 60; fontSize: 24; text: "EXIT"
                        onClicked: term.exitApp() }

        Readout { x: 1668; y: 116; width: 104; height: 26; text: win.v.ctxMaxText || ""; textColor: "#4E9C78" }
        SegBar { x: 1665; y: 146; width: 110; height: 790; segs: 46; frac: win.v.ctxFrac || 0 }
        Readout { x: 1668; y: 940; width: 104; height: 26; text: win.v.ctxText || "0"; size: 16; bold: true }
        Caption { x: 1650; y: 966; width: 140; height: 24; text: "CONTEXT" }

        /* ===== статус ===== */
        Panel {
            x: 560; y: 1080; width: 720; height: 40; grid: false
            readonly property var st: win.v.status || ({})
            Row {
                x: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 14
                Item {   // LED состояния
                    width: 10; height: 10; anchors.verticalCenter: parent.verticalCenter
                    Rectangle {
                        id: stLed; anchors.fill: parent; radius: 5
                        color: parent.parent.parent.st.dot === "off" ? "#FF2A2A" : parent.parent.parent.st.dot === "warn" ? "#FFB020" : "#19F0D8"
                    }
                    MultiEffect { source: stLed; anchors.fill: stLed; shadowEnabled: true; shadowColor: stLed.color
                                  shadowHorizontalOffset: 0; shadowVerticalOffset: 0; blurMax: 16; shadowBlur: 1; shadowOpacity: 1 }
                }
                Text { text: parent.parent.st.label || ""; color: "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 15; font.bold: true; font.letterSpacing: 1.2 }
                Text { text: parent.parent.st.feed || ""; color: "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 15 }
                Text { text: parent.parent.st.clock || ""; color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 15 }
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                width: 300; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft
                text: parent.st.msg || ""; color: parent.st.msgColor || "#FFB020"
                font.family: "Consolas"; font.pixelSize: 15
            }
        }

        // уголок для изменения размера окна
        Item {
            x: 1740; y: 1006; width: 50; height: 50
            Repeater { model: 3; Rectangle { x: 44 - (index + 1) * 12; y: 40; width: (index + 1) * 12; height: 2; rotation: -45; transformOrigin: Item.Right; color: "#558A9096" } }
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
                        color: cur ? "#1C4A36" : rowMa.containsMouse ? "#0E2419" : "transparent"
                        Column {
                            x: 12; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 120
                            Text { width: parent.width; elide: Text.ElideMiddle; text: modelData.name
                                   color: cur ? "#19F0D8" : "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 16; font.bold: true }
                            Text { width: parent.width; elide: Text.ElideMiddle; text: modelData.dir
                                   color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 12 }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                               text: modelData.size; color: "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 15 }
                        MouseArea { id: rowMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { term.pickModel(modelData.path); modelDlg.close() } }
                    }
                    Text { anchors.centerIn: parent; visible: modelList.count === 0; text: "no .gguf files in this folder — use MODEL PATH"
                           color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 16 }
                }
            }
        }

        // переключатель: алюминиевые клавиши, у выбранной горит LED
        component Choice: Item {
            id: ch
            property string label
            property var options: []
            property string value
            width: parent ? parent.width : 600; height: 48
            Text { anchors.verticalCenter: parent.verticalCenter; text: ch.label; color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
                   font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 16; font.letterSpacing: 1.6 }
            Rectangle {
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 360; height: 40; radius: 6; color: "#050607"; border.color: "#000000"; border.width: 1
                Rectangle { x: 6; y: parent.height - 1; width: parent.width - 12; height: 1; color: "#30AEB5BC" }
                Row {
                    anchors.fill: parent; anchors.margins: 3; spacing: 3
                    Repeater {
                        model: ch.options
                        Rectangle {
                            id: seg
                            readonly property bool sel: ch.value === modelData
                            width: (parent.width - 3 * (ch.options.length - 1)) / ch.options.length; height: parent.height; radius: 4
                            y: segMa.pressed ? 1 : 0
                            gradient: Gradient {
                                GradientStop { position: 0; color: seg.sel ? "#5E646A" : segMa.containsMouse ? "#33383D" : "#24282C" }
                                GradientStop { position: .45; color: seg.sel ? "#3C4146" : "#1D2024" }
                                GradientStop { position: 1; color: seg.sel ? "#2A2E32" : "#141618" }
                            }
                            Rectangle { x: 1; y: 1; width: parent.width - 2; height: 1; radius: 1; color: seg.sel ? "#80AEB5BC" : "#22AEB5BC" }
                            Item {
                                id: segLed
                                anchors.fill: parent; z: 2
                                Rectangle { width: 6; height: 6; radius: 3; x: 10; anchors.verticalCenter: parent.verticalCenter
                                            color: segMa.pressed ? "#FF2A2A" : seg.sel ? "#19F0D8" : "#14201F" }
                                Text { anchors.centerIn: parent; anchors.horizontalCenterOffset: 4; text: modelData.toUpperCase()
                                       color: segMa.pressed ? "#FF2A2A" : seg.sel ? "#19F0D8" : "#809C99"
                                       font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 15; font.letterSpacing: 1.6 }
                            }
                            MultiEffect { source: segLed; anchors.fill: segLed; visible: seg.sel || segMa.pressed; z: 1
                                          shadowEnabled: true; shadowColor: segMa.pressed ? "#FF2A2A" : "#19F0D8"
                                          shadowHorizontalOffset: 0; shadowVerticalOffset: 0; blurMax: 14; shadowBlur: .7; shadowOpacity: .9 }
                            MouseArea { id: segMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ch.value = modelData }
                        }
                    }
                }
            }
        }
        Dialog {
            id: advDlg
            title: "ADVANCED"
            minWidth: 760
            buttons: [{ text: "SAVE", role: "primary" }, { text: "CANCEL", role: "cancel" }]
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
            Choice { id: advKv; label: "KV CACHE"; options: ["q8_0", "f16"] }
            Choice { id: advMoe; label: "MOE CACHE"; options: ["auto", "on", "off"] }
            Choice { id: advMtp; label: "MTP (SPECULATIVE)"; options: ["auto", "on", "off"] }
            Choice { id: advReason; label: "REASONING"; options: ["on", "off"] }
            Choice { id: advVision; label: "VISION (MMPROJ)"; options: ["on", "off"] }
            Input { id: advExtra; label: "EXTRA ARGS"; placeholder: "e.g. --temp 0.6" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: "#8A9096"; font.family: "Consolas"; font.pixelSize: 13
                   text: "auto = Unsloth Studio rules. GPU LAYERS auto: the engine fits what it can into VRAM, the rest of the MoE experts stays in RAM. " +
                         "KV CACHE q8_0: context takes half the VRAM, the rest goes to the expert cache. " +
                         "MOE CACHE auto: hot experts cached in VRAM for Qwen4 when experts spill. MTP auto: built-in draft head up to 256K context. " +
                         "Changes apply on next RUN." }
        }

        // токен: поле + GENERATE / COPY
        component TokenRow: Column {
            id: tr
            property alias label: tin.label
            property alias text: tin.text
            width: parent ? parent.width : 600; spacing: 4
            Input { id: tin; placeholder: "empty" }
            Row {
                anchors.right: parent.right; spacing: 10
                ConsoleButton { width: 130; height: 36; fontSize: 14; text: "GENERATE"; onClicked: tin.text = term.newToken() }
                ConsoleButton { width: 130; height: 36; fontSize: 14; text: "COPY"; active: tin.text !== ""
                                onClicked: { tin.input.selectAll(); tin.input.copy(); tin.input.deselect(); term.say("token copied", "#8DFFC4") } }
            }
        }
        Dialog {
            id: srvDlg
            title: "SERVER SETTINGS"
            minWidth: 760
            buttons: [{ text: "SAVE", role: "primary" }, { text: "CANCEL", role: "cancel" }]
            onButton: (i) => {
                if (i === 0) term.saveServer({ host: srvIf.host, port: srvPort.text, auth: srvAuth.value,
                                               bearerToken: srvBearer.text, accessToken: srvAccess.text })
                close()
            }
            Input { id: srvPort; label: "PORT"; placeholder: "8080" }
            Item {
                width: parent.width; height: 30
                Text { anchors.verticalCenter: parent.verticalCenter; text: "LISTEN ON"; color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
                       font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 16; font.letterSpacing: 1.6 }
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
                        color: sel ? "#1C4A36" : ifMa.containsMouse ? "#0E2419" : "transparent"
                        Rectangle {   // галочка
                            x: 10; anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 4
                            color: "#030907"; border.color: sel ? "#19F0D8" : "#2F6A50"; border.width: 2
                            Text { anchors.centerIn: parent; visible: sel; text: "✓"; color: "#19F0D8"; font.pixelSize: 17; font.bold: true }
                        }
                        Text { x: 44; width: 190; anchors.verticalCenter: parent.verticalCenter; text: modelData.ip
                               color: sel ? "#19F0D8" : "#8DFFC4"; font.family: "Consolas"; font.pixelSize: 17; font.bold: true }
                        Text { x: 240; width: parent.width - 252; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                               text: modelData.name; color: "#4E9C78"; font.family: "Consolas"; font.pixelSize: 14 }
                        MouseArea { id: ifMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: srvIf.host = modelData.ip }
                    }
                }
            }
            Choice { id: srvAuth; label: "AUTHENTICATION"; options: ["on", "off"] }
            TokenRow { id: srvBearer; label: "BEARER TOKEN" }
            TokenRow { id: srvAccess; label: "ACCESS TOKEN" }
            Text { width: parent.width; wrapMode: Text.WordWrap; color: "#8A9096"; font.family: "Consolas"; font.pixelSize: 13
                   text: "AUTHENTICATION on: the engine answers only requests carrying one of the tokens, sent as " +
                         "\"Authorization: Bearer <token>\" or \"X-Api-Key: <token>\". Both tokens are accepted the same way — " +
                         "put the ACCESS TOKEN into harnesses that insist on an \"Access token\" field. " +
                         "AUTHENTICATION off: any token (or none) is accepted. LISTEN ON: 0.0.0.0 opens the server to your network — keep AUTHENTICATION on. " +
                         "Changes apply on next RUN." }
        }
    }

    FolderDialog {
        id: folderDlg
        title: "Folder with .gguf models"
        currentFolder: "file:///" + (win.v.folder || "").replace(/\\/g, "/")
        onAccepted: term.setFolder(selectedFolder.toString())
    }
}
