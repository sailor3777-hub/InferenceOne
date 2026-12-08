// Утопленный тёмный дисплей (Carbon GUI): фон #06120D, рамка с тенью сверху и бликом снизу,
// еле заметные сетка и scanlines, слабый стеклянный блик по верху.
import QtQuick

Rectangle {
    id: root
    property string title: ""
    property int topRadius: 8
    property bool grid: true
    color: "#06120D"
    radius: 8
    border.color: "#000000"; border.width: 2
    clip: true

    // сетка + scanlines (рисуются один раз при изменении размера)
    Canvas {
        anchors.fill: parent; anchors.margins: 2
        visible: root.grid
        onWidthChanged: requestPaint(); onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"); c.reset()
            c.fillStyle = Qt.rgba(0, 0, 0, .22)
            for (let y = 0; y < height; y += 3) c.fillRect(0, y, width, 1)
            c.strokeStyle = Qt.rgba(18 / 255, 49 / 255, 36 / 255, .55); c.lineWidth = 1
            c.beginPath()
            for (let x = 24.5; x < width; x += 24) { c.moveTo(x, 0); c.lineTo(x, height) }
            for (let y = 24.5; y < height; y += 24) { c.moveTo(0, y); c.lineTo(width, y) }
            c.stroke()
        }
    }
    // утопленность: тень сверху
    Rectangle {
        x: 2; y: 2; width: parent.width - 4; height: Math.min(16, parent.height / 3); radius: Math.max(0, parent.radius - 2)
        gradient: Gradient { GradientStop { position: 0; color: "#b0000000" } GradientStop { position: 1; color: "#00000000" } }
    }
    // блик нижней кромки
    Rectangle { x: parent.radius; y: parent.height - 1.5; width: parent.width - 2 * parent.radius; height: 1; color: "#30AEB5BC" }
    // стекло
    Rectangle {
        z: 20
        x: 2; y: 2; width: parent.width - 4; height: parent.height * .42; radius: Math.max(0, parent.radius - 2)
        gradient: Gradient { GradientStop { position: 0; color: "#0dffffff" } GradientStop { position: 1; color: "#00ffffff" } }
    }
    Text {
        visible: root.title !== ""
        x: 14; y: 9
        text: root.title
        color: "#4E9C78"
        font.family: "Consolas"; font.pixelSize: 16; font.bold: true; font.letterSpacing: 1.3
    }
}
