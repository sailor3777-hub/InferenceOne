// Кнопка в форме корпуса консоли (тот же восьмиугольник, отмасштабированный под кнопку).
import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property string text: ""
    property color base: "#3a3f4b"
    property color textColor: "#eef0f4"
    property int fontSize: 26
    property bool on: false          // светодиод + подсветка (выбранная сторона / режим)
    property bool dim: false         // приглушённая (невыбранная сторона)
    property bool led: on
    property color onTextColor: textColor
    property bool active: true       // false — неактивна
    signal clicked()

    readonly property var pts: [[0, .0913], [.3242, 0], [.6758, 0], [1, .0913], [1, .9087], [.6758, 1], [.3242, 1], [0, .9087], [0, .0913]]
    function poly(dy) { return pts.map(p => Qt.point(p[0] * width, p[1] * height + dy)) }

    readonly property color col: !active ? Qt.hsla(base.hslHue, base.hslSaturation * .3, base.hslLightness * .55, 1)
                                 : dim ? Qt.hsla(base.hslHue, base.hslSaturation * .3, base.hslLightness * .62, 1)
                                 : on ? Qt.lighter(base, 1.15)
                                 : ma.containsMouse ? Qt.lighter(base, 1.12) : base

    // тень
    Shape {
        anchors.fill: parent
        opacity: .55
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillColor: "#000000"
            PathPolyline { path: root.poly(ma.pressed && root.active ? 2 : 6) }
        }
    }
    Item {
        id: face
        width: parent.width; height: parent.height
        y: ma.pressed && root.active ? 3 : 0
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Qt.rgba(0, 0, 0, .55)
                strokeWidth: 1.5
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: root.height
                    GradientStop { position: 0; color: Qt.lighter(root.col, 1.45) }
                    GradientStop { position: .45; color: root.col }
                    GradientStop { position: 1; color: Qt.darker(root.col, 1.5) }
                }
                PathPolyline { path: root.poly(0) }
            }
        }
        Text {
            anchors.centerIn: parent
            text: root.text
            color: root.on ? root.onTextColor : root.textColor
            opacity: root.active ? 1 : .5
            font.family: "Segoe UI"; font.pixelSize: root.fontSize; font.bold: true; font.letterSpacing: root.fontSize * .06
        }
        Rectangle {   // светодиод
            visible: root.on && root.led
            width: 9; height: 9; radius: 4.5
            x: parent.width * .86 - 4; y: parent.height * .2
            color: "#fff6c9"
            Rectangle { anchors.centerIn: parent; width: 20; height: 20; radius: 10; color: "#ffd166"; opacity: .35; z: -1 }
        }
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: root.active ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (root.active) root.clicked()
    }
}
