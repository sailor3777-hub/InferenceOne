"""InferenceOne — пульт локального движка. Запуск: python -m app.main  (или двойной клик по InferenceOne.bat)"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if ROOT not in sys.path:
    sys.path.insert(0, ROOT)

os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtCore import QPoint, QTimer, QUrl  # noqa: E402
from PySide6.QtGui import QGuiApplication, QIcon, QPolygon, QRegion  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine, qmlRegisterType  # noqa: E402

from app.core.body import BODY, STAGE_H, STAGE_W, BodyItem, PlateItem, make_exit_image  # noqa: E402
from app.core.engine import DATA_DIR, Engine  # noqa: E402


def update_mask(win):
    """Окно повторяет форму корпуса: вне его клики уходят на рабочий стол."""
    w, h = win.width(), win.height()
    k = min(w / STAGE_W, h / STAGE_H)
    ox, oy = (w - STAGE_W * k) / 2, (h - STAGE_H * k) / 2
    region = QRegion()
    for dy in (0, 16):   # корпус + полоска тени снизу
        pts = [QPoint(round(ox + (x + (4 if x > STAGE_W / 2 else -4)) * k), round(oy + (y + dy + (4 if y > STAGE_H / 2 else -4)) * k))
               for x, y in BODY]
        region = region.united(QRegion(QPolygon(pts)))
    win.setMask(region)


def main():
    app = QGuiApplication(sys.argv)
    app.setApplicationName("InferenceOne")
    app.setWindowIcon(QIcon(os.path.join(ROOT, "assets", "exit-window.png")))
    qmlRegisterType(BodyItem, "Console", 1, 0, "Body")
    qmlRegisterType(PlateItem, "Console", 1, 0, "Plate")

    eng = Engine()
    app.aboutToQuit.connect(eng.shutdown)

    geo = app.primaryScreen().availableGeometry()
    k = min(geo.width() * .8 / STAGE_W, geo.height() * .8 / STAGE_H)
    if os.environ.get("IO_SIZE"):   # для снимков: фиксированная ширина окна
        k = int(os.environ["IO_SIZE"]) / STAGE_W

    qml = QQmlApplicationEngine()
    ctx = qml.rootContext()
    ctx.setContextProperty("term", eng)
    os.makedirs(DATA_DIR, exist_ok=True)
    exit_img = make_exit_image(os.path.join(ROOT, "assets", "exit-window.png"), os.path.join(DATA_DIR, "exit-button.png"))
    ctx.setContextProperty("exitImageUrl", QUrl.fromLocalFile(exit_img))
    ctx.setContextProperty("initialWidth", round(STAGE_W * k))
    ctx.setContextProperty("initialHeight", round(STAGE_H * k))
    qml.load(QUrl.fromLocalFile(os.path.join(ROOT, "app", "qml", "Main.qml")))
    if not qml.rootObjects():
        sys.exit(1)
    win = qml.rootObjects()[0]
    win.widthChanged.connect(lambda *_: update_mask(win))
    win.heightChanged.connect(lambda *_: update_mask(win))
    update_mask(win)

    # самопроверка: IO_SNAPSHOT=файл.png — снимок окна через пару секунд и выход
    snap = os.environ.get("IO_SNAPSHOT")
    if snap:
        def shoot():
            from PySide6.QtCore import QMetaObject
            for s in [s for s in os.environ.get("IO_STEPS", "").split(";") if s]:
                if s.startswith("@"):
                    QMetaObject.invokeMethod(win, s[1:])
                else:
                    getattr(eng, s)()
            QTimer.singleShot(int(os.environ.get("IO_AFTER", "1200")), lambda: (win.grabWindow().save(snap), app.quit()))
        QTimer.singleShot(int(os.environ.get("IO_DELAY", "2500")), shoot)
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
