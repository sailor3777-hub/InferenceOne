// Модальное окно в стиле консоли. buttons: [{text, color, enabled, role: "primary"|"cancel"}]
import QtQuick
import Console 1.0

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

    // карбоновая пластина на шурупах
    Plate {
        id: panel
        anchors.centerIn: parent
        width: Math.max(dlg.minWidth, col.implicitWidth + 80)
        height: col.implicitHeight + 74
        Column {
            id: col
            x: 40; y: 30
            width: panel.width - 80
            spacing: 18
            Text { text: dlg.title.toUpperCase(); color: "#8A9096"; style: Text.Sunken; styleColor: "#000000"
                   font.family: "Bahnschrift"; font.weight: Font.DemiBold; font.pixelSize: 26; font.letterSpacing: 3.5 }
            Column { id: body; width: parent.width; spacing: 10 }
            Row {
                anchors.right: parent.right
                spacing: 14
                Repeater {
                    model: dlg.buttons
                    ConsoleButton {
                        width: 160; height: 52
                        text: modelData.text
                        fontSize: 20
                        active: modelData.enabled !== false
                        onClicked: dlg.button(index)
                    }
                }
            }
        }
    }
}
