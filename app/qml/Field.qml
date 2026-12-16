// Поле ввода ◀ значение ▶. Клик по стрелке — шаг, удержание — быстрая прокрутка.
import QtQuick

Rectangle {
    id: root
    property string key: ""
    property string value: ""
    property bool locked: false
    color: "#0f1a16"; radius: 10
    border.color: input.activeFocus ? "#3f7a5a" : "#0a0b0d"; border.width: 3

    onValueChanged: if (!input.activeFocus) input.text = value
    Component.onCompleted: input.text = value

    Rectangle {
        x: 3; y: 3; width: parent.width - 6; height: 14; radius: 7
        gradient: Gradient { GradientStop { position: 0; color: "#80000000" } GradientStop { position: 1; color: "#00000000" } }
    }

    component Arrow: Text {
        id: arr
        property int dir: 1
        width: 46; height: root.height
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        text: dir < 0 ? "◀" : "▶"
        color: "#9ff0bf"; opacity: am.containsMouse ? 1 : .5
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
        color: root.locked ? "#ffd166" : "#9ff0bf"
        selectionColor: "#2c5a43"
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
