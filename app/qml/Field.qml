// Поле ввода ◀ значение ▶. Клик по стрелке — шаг, удержание — быстрая прокрутка.
import QtQuick

Panel {
    id: root
    property string key: ""
    property string value: ""
    property bool locked: false
    grid: false
    border.color: input.activeFocus ? "#19F0D8" : "#000000"

    onValueChanged: if (!input.activeFocus) input.text = value
    Component.onCompleted: input.text = value

    component Arrow: Text {
        id: arr
        property int dir: 1
        width: 46; height: root.height
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        text: dir < 0 ? "◀" : "▶"
        color: am.pressed ? "#FF2A2A" : "#19F0D8"; opacity: am.containsMouse || am.pressed ? 1 : .55
        font.pixelSize: 16
        visible: !root.locked
        Timer {
            id: rep; property int delay: 380
            interval: delay; repeat: false
            onTriggered: { term.stepField(root.key, arr.dir); delay = Math.max(40, delay * .82); start() }
        }
        MouseArea {
            id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onPressed: { input.focus = false; term.stepField(root.key, arr.dir); rep.delay = 380; rep.start() }
            onReleased: rep.stop()
            onCanceled: rep.stop()
        }
    }

    Arrow { dir: -1; anchors.left: parent.left }
    TextInput {
        id: input
        anchors.fill: parent; anchors.leftMargin: 46; anchors.rightMargin: 46
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        color: root.locked ? "#FFB020" : "#8DFFC4"
        selectionColor: "#1C4A36"
        font.family: "Consolas"; font.pixelSize: 28; font.bold: true
        readOnly: root.locked
        clip: true
        selectByMouse: true
        onTextEdited: term.editField(root.key, text)
        onEditingFinished: term.blurField(root.key)
        Keys.onReturnPressed: focus = false
        Keys.onEnterPressed: focus = false
    }
    Arrow { dir: 1; anchors.right: parent.right }
}
