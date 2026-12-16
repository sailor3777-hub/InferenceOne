// Строка «подпись — поле» для окон.
import QtQuick

Item {
    id: root
    property string label: ""
    property alias text: field.text
    property bool password: false
    property string placeholder: ""
    property alias input: field
    signal accepted()
    width: parent ? parent.width : 600
    height: 48
    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: root.label; color: "#9aa1ad"
        font.family: "Segoe UI"; font.pixelSize: 16; font.letterSpacing: 1
    }
    Rectangle {
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 360; height: 44; radius: 8
        color: "#0f1a16"; border.color: field.activeFocus ? "#3f7a5a" : "#0a0b0d"; border.width: 2
        TextInput {
            id: field
            anchors.fill: parent; anchors.margins: 10
            verticalAlignment: Text.AlignVCenter
            color: "#9ff0bf"; selectionColor: "#2c5a43"
            font.family: "Consolas"; font.pixelSize: 20; font.bold: true
            echoMode: root.password ? TextInput.Password : TextInput.Normal
            clip: true; selectByMouse: true
            onAccepted: root.accepted()
            Text { visible: !field.text && !field.activeFocus; text: root.placeholder; color: "#3d5f4d"; font: field.font; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
