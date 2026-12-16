// Тёмно-зелёный «экран» (CHART, OVERVIEW, BALANCE, VOLUME, STATUS).
import QtQuick

Rectangle {
    id: root
    property string title: ""
    property int topRadius: 10
    color: "#0f1a16"
    radius: 10
    border.color: "#0a0b0d"; border.width: 3
    clip: true
    // внутренняя тень сверху
    Rectangle {
        x: 3; y: 3; width: parent.width - 6; height: 18; radius: parent.radius - 3
        gradient: Gradient { GradientStop { position: 0; color: "#90000000" } GradientStop { position: 1; color: "#00000000" } }
    }
    Text {
        visible: root.title !== ""
        x: 14; y: 9
        text: root.title
        color: "#7fd8a4"
        font.family: "Consolas"; font.pixelSize: 16; font.bold: true; font.letterSpacing: 1.3
    }
}
