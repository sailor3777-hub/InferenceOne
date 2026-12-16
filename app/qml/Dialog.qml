// Модальное окно в стиле консоли. buttons: [{text, color, enabled, role: "primary"|"cancel"}]
import QtQuick

FocusScope {
    id: dlg
    property string title: ""
    property var buttons: []
    property int minWidth: 600
    default property alias content: body.data
    signal button(int index)
    anchors.fill: parent
    visible: false
    z: 50

    function open() { visible = true; forceActiveFocus() }
    function close() { visible = false }
    function trigger(role) {
        for (let i = 0; i < buttons.length; i++)
            if (buttons[i].role === role && buttons[i].enabled !== false) { button(i); return }
        if (role === "cancel") close()
    }
    Keys.onEscapePressed: trigger("cancel")
    Keys.onReturnPressed: trigger("primary")
    Keys.onEnterPressed: trigger("primary")

    Rectangle { anchors.fill: parent; color: "#a6050608"; MouseArea { anchors.fill: parent } }

    Rectangle {
        id: panel
        anchors.centerIn: parent
        width: Math.max(dlg.minWidth, col.implicitWidth + 64)
        height: col.implicitHeight + 54
        radius: 18
        color: "#16181c"
        border.color: "#2b2f38"; border.width: 3
        Rectangle { anchors.fill: parent; anchors.margins: -3; radius: 21; color: "transparent"; border.color: "#000"; border.width: 3 }
        Column {
            id: col
            x: 32; y: 26
            width: panel.width - 64
            spacing: 18
            Text { text: dlg.title; color: "#ffd166"; font.family: "Segoe UI"; font.pixelSize: 26; font.bold: true; font.letterSpacing: 2.6 }
            Column { id: body; width: parent.width; spacing: 10 }
            Row {
                anchors.right: parent.right
                spacing: 14
                Repeater {
                    model: dlg.buttons
                    ConsoleButton {
                        width: 160; height: 52
                        text: modelData.text
                        base: modelData.color || "#3a3f4b"
                        fontSize: 20
                        active: modelData.enabled !== false
                        onClicked: dlg.button(index)
                    }
                }
            }
        }
    }
}
