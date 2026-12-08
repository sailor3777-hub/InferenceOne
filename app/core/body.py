"""Карбоновый корпус и пластины в стиле Carbon GUI: twill 2×2, лак, шурупы Torx."""
import math
import random

from PySide6.QtCore import Property, QPointF, QRectF, Qt, Signal
from PySide6.QtGui import (QBrush, QColor, QImage, QLinearGradient, QPainter, QPainterPath, QPen, QPolygonF,
                           QRadialGradient)
from PySide6.QtQuick import QQuickPaintedItem

# Корпус симметричен по обеим осям (сцена 1840×1160) — как у терминала
BODY = [(10, 110), (600, 5), (1240, 5), (1830, 110), (1830, 1050), (1240, 1155), (600, 1155), (10, 1050)]
STAGE_W, STAGE_H = 1840, 1160

CARBON_DARK, CARBON_FIBER, CARBON_SHINE = QColor("#0A0B0C"), QColor("#202327"), QColor("#2A2E32")
CELL = 7   # ячейка плетения в единицах сцены (≈5 px при обычном размере окна)

_tiles = {}


def body_polygon(scale=1.0, dx=0.0, dy=0.0):
    return QPolygonF([QPointF(x * scale + dx, y * scale + dy) for x, y in BODY])


def carbon_tile(shade=1.0):
    """Плитка twill 2×2, 4×4 ячейки: (i + j) % 4 < 2 — горизонтальная нить. Генерируется один раз."""
    if shade in _tiles:
        return _tiles[shade]
    s = 8   # внутреннее разрешение на ячейку; кисть потом масштабируется до CELL
    img = QImage(4 * s, 4 * s, QImage.Format_ARGB32_Premultiplied)
    img.fill(CARBON_DARK)
    p = QPainter(img)

    def tone(c):
        return QColor(round(c.red() * shade), round(c.green() * shade), round(c.blue() * shade))

    for i in range(4):
        for j in range(4):
            horiz = (i + j) % 4 < 2
            r = QRectF(i * s, j * s, s, s)
            # градиент поперёк волокна: тень → блик → тень
            g = QLinearGradient(r.left(), r.top(), r.left(), r.bottom()) if horiz else \
                QLinearGradient(r.left(), r.top(), r.right(), r.top())
            g.setColorAt(0, tone(CARBON_DARK))
            g.setColorAt(.5, tone(CARBON_SHINE if horiz else CARBON_FIBER))
            g.setColorAt(1, tone(CARBON_DARK))
            p.fillRect(r, g)
    p.end()
    _tiles[shade] = img
    return img


def carbon_brush(shade=1.0, dx=0.0, dy=0.0):
    b = QBrush(carbon_tile(shade))
    t = b.transform()
    t.translate(dx, dy)
    t.scale(CELL / 8, CELL / 8)
    b.setTransform(t)
    return b


def draw_torx(p: QPainter, cx, cy, r, angle):
    """Чёрный шуруп Torx: круглая головка, блик по верхней кромке, шестилучевая звезда."""
    p.save()
    p.setPen(Qt.NoPen)
    p.setBrush(QColor(0, 0, 0, 150))
    p.drawEllipse(QPointF(cx, cy + r * .3), r, r)          # тень вниз — свет сверху
    g = QRadialGradient(cx - r * .3, cy - r * .45, r * 1.6)
    g.setColorAt(0, QColor("#5A6068"))
    g.setColorAt(.6, QColor("#1C1F23"))
    g.setColorAt(1, QColor("#050506"))
    p.setBrush(g)
    p.drawEllipse(QPointF(cx, cy), r, r)
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(190, 196, 204, 110), r * .14))
    p.drawArc(QRectF(cx - r + r * .1, cy - r + r * .1, 2 * r - r * .2, 2 * r - r * .2), 30 * 16, 120 * 16)
    star = QPolygonF()
    for i in range(60):
        t = i * 2 * math.pi / 60
        rr = r * .66 * (.80 + .20 * math.cos(6 * t))
        star.append(QPointF(cx + rr * math.cos(t + angle), cy + rr * math.sin(t + angle)))
    p.setPen(QPen(QColor(170, 176, 184, 120), r * .1))
    p.setBrush(QColor("#000000"))
    p.drawPolygon(star)
    p.restore()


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

    def paint(self, p: QPainter):
        p.setRenderHint(QPainter.Antialiasing)
        k = self.width() / STAGE_W
        poly = body_polygon(k)
        for i, a in ((16, 40), (10, 50), (5, 60)):   # мягкая тень под корпусом
            p.setPen(Qt.NoPen); p.setBrush(QColor(0, 0, 0, a))
            p.drawPolygon(body_polygon(k, 0, i * k))
        p.setBrush(carbon_brush(.85))                 # корпус чуть темнее пластин
        p.setPen(QPen(QColor(0, 0, 0, 220), 5 * k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        p.drawPolygon(poly)
        g = QLinearGradient(0, 0, self.width() * .7, self.height())   # лак: мягкий диагональный блик
        for pos, c in ((0, QColor(255, 255, 255, 22)), (.3, QColor(255, 255, 255, 4)), (.38, QColor(255, 255, 255, 16)),
                       (.48, QColor(255, 255, 255, 0)), (1, QColor(0, 0, 0, 60))):
            g.setColorAt(pos, c)
        p.setPen(Qt.NoPen); p.setBrush(g)
        p.drawPolygon(poly)
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(174, 181, 188, 40), 2 * k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
        p.drawPolygon(poly)


class PlateItem(QQuickPaintedItem):
    """Карбоновая пластина с фаской (свет сверху) и четырьмя шурупами Torx по углам."""
    screwsChanged = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setAntialiasing(True)
        self._screws = True

    def _get_screws(self):
        return self._screws

    def _set_screws(self, v):
        if v != self._screws:
            self._screws = v
            self.screwsChanged.emit()
            self.update()

    screws = Property(bool, _get_screws, _set_screws, notify=screwsChanged)

    def paint(self, p: QPainter):
        p.setRenderHint(QPainter.Antialiasing)
        w, h, rad = self.width(), self.height(), 6.0
        body = QRectF(0, 0, w, h - 4)
        path = QPainterPath(); path.addRoundedRect(body, rad, rad)
        p.setPen(Qt.NoPen)
        for dy, a in ((4, 70), (2, 90)):                       # тень пластины на корпус
            p.setBrush(QColor(0, 0, 0, a)); p.drawRoundedRect(body.translated(0, dy), rad, rad)
        # плетение пластины сдвинуто относительно корпуса — это отдельная деталь
        p.setBrush(carbon_brush(1.0, -self.x() + 3, -self.y() + 2))
        p.drawPath(path)
        g = QLinearGradient(0, 0, w * .6, h)                   # лак
        g.setColorAt(0, QColor(255, 255, 255, 26)); g.setColorAt(.4, QColor(255, 255, 255, 6))
        g.setColorAt(.46, QColor(255, 255, 255, 14)); g.setColorAt(.55, QColor(255, 255, 255, 0))
        g.setColorAt(1, QColor(0, 0, 0, 50))
        p.setBrush(g); p.drawPath(path)
        # фаска: светлая кромка сверху, тёмная снизу
        p.setBrush(Qt.NoBrush)
        p.setPen(QPen(QColor(0, 0, 0, 230), 2)); p.drawPath(path)
        edge = QLinearGradient(0, 0, 0, h)
        edge.setColorAt(0, QColor(174, 181, 188, 120)); edge.setColorAt(.08, QColor(174, 181, 188, 30))
        edge.setColorAt(.9, QColor(0, 0, 0, 0)); edge.setColorAt(1, QColor(18, 20, 22, 255))
        p.setPen(QPen(QBrush(edge), 1.6)); p.drawRoundedRect(body.adjusted(1.5, 1.5, -1.5, -1.5), rad - 1, rad - 1)
        if self._screws:
            rnd = random.Random(int(self.x() * 7 + self.y() * 13 + w))   # у каждого шурупа свой поворот
            m, r = 13.0, 7.5
            for cx, cy in ((m, m), (w - m, m), (m, h - 4 - m), (w - m, h - 4 - m)):
                draw_torx(p, cx, cy, r, rnd.uniform(0, math.pi / 3))
