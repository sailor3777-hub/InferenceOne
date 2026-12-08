// «Выход» — окно: трейдер уходит из терминала. Картинка заранее обрезана формой корпуса (см. items.make_exit_image).
import QtQuick

Item {
    id: root
    signal clicked()
    scale: ma.pressed ? .95 : ma.containsMouse ? 1.05 : 1
    Behavior on scale { NumberAnimation { duration: 80 } }
    Image {
        // в картинке есть поле 14 px под тень: растягиваем так, чтобы сама форма совпала с кнопкой
        x: -width * 14 / 268; y: -height * 14 / 348
        width: root.width * 268 / 240; height: root.height * 348 / 320
        source: exitImageUrl
        smooth: true; mipmap: true
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clicked() }
}
