// Алюминиевая кнопка с бирюзовой LED-подсветкой (Carbon GUI).
// Покой — светится бирюзовым; наведение/фокус — ярче; нажатие — уходит на 1 и горит красным,
// красный держится 180 мс после клика. Действие запускается сразу.
import QtQuick
import QtQuick.Effects

Item {
    id: root
    property string text: ""
    property int fontSize: 26
    property bool on: false          // LED-индикатор горит (режим включён)
    property bool hasLed: on         // показывать индикатор (погашенный, пока on = false)
    property bool active: true       // false — LED погашен, кнопка не нажимается
    // совместимость со старым API (цвет теперь задаёт LED, а не краска)
    property color base: "#3C4146"
    property color textColor: "#19F0D8"
    property color onTextColor: textColor
    property bool dim: false
    property bool led: on
    signal clicked()

    activeFocusOnTab: active

    readonly property bool red: active && (ma.pressed || flash.running)
    readonly property bool bright: ma.containsMouse || activeFocus
    readonly property color ledColor: !active ? "#809C99" : red ? "#FF2A2A" : "#19F0D8"

    function press() {
        if (!active) return
        flash.restart()
        root.clicked()
    }
    Timer { id: flash; interval: 180 }
    Keys.onSpacePressed: press()
    Keys.onReturnPressed: press()
    Keys.onEnterPressed: press()

    Item {
        id: face
        width: parent.width; height: parent.height
        y: ma.pressed && root.active ? 1 : 0

        // тень на карбон
        Rectangle { x: 0; y: 3; width: parent.width; height: parent.height; radius: 6; color: "#a0000000" }
        // фаска: светлая сверху, тёмная снизу
        Rectangle {
            anchors.fill: parent; radius: 6
            gradient: Gradient { GradientStop { position: 0; color: "#AEB5BC" } GradientStop { position: .5; color: "#3C4146" } GradientStop { position: 1; color: "#121416" } }
        }
        // шлифованный анодированный алюминий
        Rectangle {
            id: alu
            anchors.fill: parent; anchors.margins: 1.2; radius: 5
            gradient: Gradient { GradientStop { position: 0; color: "#5E646A" } GradientStop { position: .45; color: "#3C4146" } GradientStop { position: 1; color: "#2A2E32" } }
            Canvas {
                anchors.fill: parent; anchors.margins: 2
                onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d"); c.reset()
                    let s = 7
                    for (let yy = 0.5; yy < height; yy += 1.6) {
                        s = (s * 1103515245 + 12345) % 2147483648
                        c.strokeStyle = Qt.rgba(1, 1, 1, .015 + (s % 1000) / 1000 * .06)
                        c.beginPath(); c.moveTo(0, yy); c.lineTo(width, yy); c.stroke()
                    }
                }
            }
        }

        // светящийся слой: рамка + надпись + индикатор (рисуется чётко, поверх ореола);
        // ореол — MultiEffect-тень того же цвета без сдвига
        Item {
            id: ledLayer
            anchors.fill: parent
            z: 2
            opacity: root.active ? 1 : .75
            Rectangle { anchors.fill: parent; anchors.margins: 1.5; radius: 5; color: "transparent"; border.color: root.ledColor; border.width: 1.6 }
            Text {
                anchors.centerIn: parent; anchors.horizontalCenterOffset: root.hasLed ? -8 : 0
                text: root.text.toUpperCase(); color: root.ledColor
                font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: root.fontSize; font.letterSpacing: root.fontSize * .08
            }
            Rectangle {
                visible: root.hasLed && root.on
                width: 9; height: 9; radius: 4.5
                anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
                color: root.ledColor
            }
        }
        // погашенный индикатор
        Rectangle {
            visible: root.hasLed && !root.on
            width: 9; height: 9; radius: 4.5
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter
            color: "#14201F"; border.color: "#0A0B0C"; border.width: 1
        }
        MultiEffect {
            source: ledLayer
            anchors.fill: ledLayer
            visible: root.active
            shadowEnabled: true
            shadowColor: root.ledColor
            shadowHorizontalOffset: 0; shadowVerticalOffset: 0
            blurMax: 32
            shadowBlur: root.bright || root.red ? 1.0 : .6
            shadowOpacity: 1.0
            shadowScale: root.bright || root.red ? 1.04 : 1.0
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.active ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.press()
    }
}
