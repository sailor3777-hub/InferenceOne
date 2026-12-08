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
        text: root.label.toUpperCase(); color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
        font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 16; font.letterSpacing: 1.6
    }
    Panel {
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 360; height: 44; radius: 6; grid: false
        border.color: field.activeFocus ? "#19F0D8" : "#000000"
        TextInput {
            id: field
            anchors.fill: parent; anchors.margins: 10
            verticalAlignment: Text.AlignVCenter
            color: "#8DFFC4"; selectionColor: "#1C4A36"
            font.family: "Consolas"; font.pixelSize: 20; font.bold: true
            echoMode: root.password ? TextInput.Password : TextInput.Normal
            clip: true; selectByMouse: true
            onAccepted: root.accepted()
            Text { visible: !field.text && !field.activeFocus; text: root.placeholder; color: "#2F6A50"; font: field.font; anchors.verticalCenter: parent.verticalCenter }
        }
    }
}
