"""Карбоновый корпус в фирменном стиле Trading Console (та же форма и текстура)."""
from PySide6.QtCore import QPointF, QRectF, Qt
from PySide6.QtGui import QBrush, QColor, QImage, QLinearGradient, QPainter, QPainterPath, QPen, QPolygonF, QTransform
from PySide6.QtQuick import QQuickPaintedItem

# Корпус симметричен по обеим осям (сцена 1840×1160) — как у терминала
BODY = [(10, 110), (600, 5), (1240, 5), (1830, 110), (1830, 1050), (1240, 1155), (600, 1155), (10, 1050)]
STAGE_W, STAGE_H = 1840, 1160


def body_polygon(scale=1.0, dx=0.0, dy=0.0):
    return QPolygonF([QPointF(x * scale + dx, y * scale + dy) for x, y in BODY])


def _carbon_tile():
    """Плитка саржевого плетения 2×2: соседние «нити» с перпендикулярным бликом."""
    img = QImage(22, 22, QImage.Format_ARGB32_Premultiplied)
    img.fill(QColor("#050506"))
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing)
    for (x, y, horiz) in ((0.5, 0.5, True), (11.5, 11.5, True), (11.5, 0.5, False), (0.5, 11.5, False)):
        g = QLinearGradient(x, y, x + 10, y) if horiz else QLinearGradient(x, y, x, y + 10)
        a, b = ("#0d0e10", "#33373e") if horiz else ("#08090a", "#1b1d21")
        g.setColorAt(0, QColor(a)); g.setColorAt(.5, QColor(b)); g.setColorAt(1, QColor(a))
        p.setPen(Qt.NoPen); p.setBrush(g)
        p.drawRoundedRect(QRectF(x, y, 10, 10), 1, 1)
    p.end()
    return img


def make_exit_image(src, dst, w=240, h=320):
    """Картинка «окна» для кнопки Выход, обрезанная формой корпуса (с тенью). Возвращает путь."""
    xs, ys = [x for x, _ in BODY], [y for _, y in BODY]
    x0, y0, bw, bh = min(xs), min(ys), max(xs) - min(xs), max(ys) - min(ys)
    pad = 14
    out = QImage(w + pad * 2, h + pad * 2, QImage.Format_ARGB32_Premultiplied)
    out.fill(Qt.transparent)
    poly = QPolygonF([QPointF(pad + (x - x0) / bw * w, pad + (y - y0) / bh * h) for x, y in BODY])
    p = QPainter(out)
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    for dy, a in ((10, 50), (6, 60), (3, 70)):   # тень
        p.setPen(Qt.NoPen); p.setBrush(QColor(0, 0, 0, a))
        p.drawPolygon(poly.translated(0, dy))
    path = QPainterPath(); path.addPolygon(poly); path.closeSubpath()
    p.setClipPath(path)
    p.drawImage(QRectF(pad, pad, w, h), QImage(src))
    p.setClipping(False)
    p.setBrush(Qt.NoBrush); p.setPen(QPen(QColor(0, 0, 0, 140), 2))
    p.drawPolygon(poly)
    p.end()
    out.save(dst)
    return dst


class BodyItem(QQuickPaintedItem):
    """Корпус консоли из чёрного карбона. Рисуется в координатах сцены 1840×1160."""

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setAntialiasing(True)
        self.tile = _carbon_tile()

    def paint(self, p: QPainter):
        p.setRenderHint(QPainter.Antialiasing)
        k = self.width() / STAGE_W
        poly = body_polygon(k)
        for i, a in ((16, 40), (10, 50), (5, 60)):   # мягкая тень под корпусом
            p.setPen(Qt.NoPen); p.setBrush(QColor(0, 0, 0, a))
            p.drawPolygon(body_polygon(k, 0, i * k))
        brush = QBrush(self.tile)
        brush.setTransform(QTransform().scale(k, k).rotate(45))
        p.setBrush(brush)
        p.setPen(QPen(QColor(0, 0, 0, 204), 5 * k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        p.drawPolygon(poly)
        g = QLinearGradient(0, 0, self.width(), self.height())   # лаковый блик
        for pos, c in ((0, QColor(255, 255, 255, 26)), (.35, QColor(255, 255, 255, 5)), (.42, QColor(255, 255, 255, 23)),
                       (.5, QColor(255, 255, 255, 0)), (1, QColor(0, 0, 0, 51))):
            g.setColorAt(pos, c)
        p.setPen(Qt.NoPen); p.setBrush(g)
        p.drawPolygon(poly)
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(255, 255, 255, 36), 2 * k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        p.drawPolygon(poly)
