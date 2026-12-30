// The BMC+ title bar: one look for every window, buttons on the right.
#include <KDecoration3/DecoratedWindow>
#include <KDecoration3/Decoration>
#include <KDecoration3/DecorationButton>
#include <KDecoration3/DecorationButtonGroup>
#include <KDecoration3/DecorationSettings>
#include <KDecoration3/DecorationShadow>
#include <KPluginFactory>
#include <QIcon>
#include <QPainter>
#include <QPainterPath>
#include <QSettings>

using namespace KDecoration3;

namespace {
constexpr qreal kHeight = 42, kRadius = 12;

// Settings can put the window buttons on the left. The order turns too, so Close stays at the edge.
bool onLeft()
{
    return QSettings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("BMC"), QStringLiteral("titlebar")).value(QStringLiteral("left")).toBool();
}

struct Look {
    QColor fill, top, ink, quiet, line, hover;
};

Look look(bool active)
{
    static const auto light = [] {
        return QSettings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("BMC"), QStringLiteral("titlebar"))
                   .value(QStringLiteral("look")) == QLatin1String("light");
    };
    if (light())
        return {QColor(0xf7fafe), QColor(0xffffff), QColor(active ? 0x0a1c3a : 0x6b7f9f), QColor(0x3d5070),
                QColor(16, 56, 120, 40), QColor(16, 56, 120, 33)};
    return {QColor(0x10141f), QColor(0x1a2133), QColor(active ? 0xf1f4f9 : 0x8893a7), QColor(0xabb6c8),
            QColor(255, 255, 255, active ? 60 : 34), QColor(255, 255, 255, 30)};
}
}

class Button : public DecorationButton
{
    Q_OBJECT
public:
    Button(DecorationButtonType type, Decoration *d, QObject *parent) : DecorationButton(type, d, parent)
    {
        setGeometry(QRectF(0, 0, 34, 30));
        auto *w = d->window();
        if (type == DecorationButtonType::Maximize)
            setVisible(w->isMaximizeable());
        else if (type == DecorationButtonType::Minimize)
            setVisible(w->isMinimizeable());
        else if (type == DecorationButtonType::Close)
            setVisible(w->isCloseable());
    }

    void paint(QPainter *p, const QRectF &) override
    {
        const Look l = look(decoration()->window()->isActive());
        const bool close = type() == DecorationButtonType::Close;
        const QRectF r = geometry().adjusted(2, 1, -2, -1);
        p->save();
        p->setRenderHint(QPainter::Antialiasing);
        if (isHovered() || isPressed()) {
            p->setPen(Qt::NoPen);
            p->setBrush(close ? QColor(0xd4213a) : l.hover);
            p->drawRoundedRect(r, 7, 7);
        }
        QPen pen(close && isHovered() ? QColor(Qt::white) : l.ink, 1.5);
        pen.setCapStyle(Qt::RoundCap);
        pen.setJoinStyle(Qt::RoundJoin);
        p->setPen(pen);
        p->setBrush(Qt::NoBrush);
        const QPointF c = r.center();
        switch (type()) {
        case DecorationButtonType::Minimize:
            p->drawLine(c + QPointF(-5, 4), c + QPointF(5, 4));
            break;
        case DecorationButtonType::Maximize:
            if (isChecked()) {
                p->drawRect(QRectF(c.x() - 5, c.y() - 2, 7, 7));
                p->drawPolyline(QPolygonF({c + QPointF(-2, -2), c + QPointF(-2, -5), c + QPointF(5, -5), c + QPointF(5, 2), c + QPointF(2, 2)}));
            } else {
                p->drawRect(QRectF(c.x() - 4.5, c.y() - 4.5, 9, 9));
            }
            break;
        default:
            p->drawLine(c + QPointF(-4.5, -4.5), c + QPointF(4.5, 4.5));
            p->drawLine(c + QPointF(4.5, -4.5), c + QPointF(-4.5, 4.5));
        }
        p->restore();
    }
};

class TitleBar : public Decoration
{
    Q_OBJECT
public:
    explicit TitleBar(QObject *parent = nullptr, const QVariantList &args = {}) : Decoration(parent, args) {}

    bool init() override
    {
        auto *w = window();
        const auto redraw = [this] { update(); };
        connect(w, &DecoratedWindow::activeChanged, this, redraw);
        connect(w, &DecoratedWindow::captionChanged, this, redraw);
        connect(w, &DecoratedWindow::iconChanged, this, redraw);
        connect(w, &DecoratedWindow::maximizedChanged, this, &TitleBar::layout);
        connect(w, &DecoratedWindow::widthChanged, this, &TitleBar::layout);
        connect(settings().get(), &DecorationSettings::reconfigured, this, [this] {
            if (m_left != onLeft())
                fill();
            update();
        });
        fill();
        setShadow(shadowFor());
        return true;
    }

    void paint(QPainter *p, const QRectF &) override
    {
        auto *w = window();
        const Look l = look(w->isActive());
        const QRectF bar(0, 0, size().width(), borderTop());
        const qreal rad = w->isMaximized() ? 0 : kRadius;
        p->save();
        p->setRenderHint(QPainter::Antialiasing);
        QLinearGradient g(0, 0, 0, bar.height());
        g.setColorAt(0, l.top);
        g.setColorAt(1, l.fill);
        QPainterPath path;
        path.addRoundedRect(QRectF(0, 0, size().width(), bar.height() + rad), rad, rad);
        p->setClipRect(bar);
        p->fillPath(path, g);
        const QIcon icon = w->icon();
        qreal x = m_left ? m_buttons->geometry().right() + 12 : 14;
        if (!icon.isNull()) {
            icon.paint(p, QRectF(x, (bar.height() - 22) / 2, 22, 22).toAlignedRect());
            x += 32;
        }
        QFont f(QStringLiteral("Geist"));
        f.setPixelSize(14);
        f.setWeight(QFont::DemiBold);
        p->setFont(f);
        p->setPen(l.ink);
        const QRectF text(x, 0, qMax(0., (m_left ? bar.width() : m_buttons->geometry().left()) - x - 8), bar.height());
        p->drawText(text, Qt::AlignVCenter | Qt::AlignLeft | Qt::TextSingleLine,
                    QFontMetricsF(f).elidedText(w->caption(), Qt::ElideRight, text.width()));
        p->restore();
        m_buttons->paint(p, bar);
    }

private:
    void fill()
    {
        delete m_buttons;
        m_left = onLeft();
        m_buttons = new DecorationButtonGroup(this);
        QList<DecorationButtonType> all{DecorationButtonType::Minimize, DecorationButtonType::Maximize, DecorationButtonType::Close};
        if (m_left)
            std::reverse(all.begin(), all.end());
        for (auto t : all)
            m_buttons->addButton(new Button(t, this, m_buttons));
        m_buttons->setSpacing(2);
        layout();
    }

    void layout()
    {
        const bool full = window()->isMaximized();
        setBorders(QMarginsF(0, kHeight, 0, 0));
        setResizeOnlyBorders(full ? QMarginsF() : QMarginsF(8, 4, 8, 8));
        setTitleBar(QRectF(0, 0, size().width(), kHeight));
        setBorderRadius(full ? BorderRadius() : BorderRadius(kRadius));
        setBorderOutline(full ? BorderOutline() : BorderOutline(1, look(window()->isActive()).line, BorderRadius(kRadius)));
        m_buttons->setPos(QPointF(m_left ? 8 : size().width() - m_buttons->geometry().width() - 8, (kHeight - 30) / 2));
        update();
    }

    static std::shared_ptr<DecorationShadow> shadowFor()
    {
        static std::weak_ptr<DecorationShadow> shared;
        if (auto s = shared.lock())
            return s;
        // Painted once and stretched by the window manager, so it costs nothing per frame.
        constexpr int pad = 36, side = pad * 2 + 40;
        QImage img(side, side, QImage::Format_ARGB32_Premultiplied);
        img.fill(Qt::transparent);
        QPainter p(&img);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(Qt::NoPen);
        for (int i = pad; i > 0; i -= 2) {
            p.setBrush(QColor(0, 4, 20, 5 + (pad - i) / 6));
            p.drawRoundedRect(QRectF(pad - i, pad - i + 6, 40 + 2 * i, 40 + 2 * i).intersected(QRectF(0, 0, side, side)), kRadius + i, kRadius + i);
        }
        p.setCompositionMode(QPainter::CompositionMode_Clear);
        p.drawRoundedRect(QRectF(pad, pad, 40, 40), kRadius, kRadius);
        p.end();
        auto s = std::make_shared<DecorationShadow>();
        s->setPadding(QMarginsF(pad, pad, pad, pad));
        s->setInnerShadowRect(QRectF(side / 2 - 1, side / 2 - 1, 2, 2));
        s->setShadow(img);
        shared = s;
        return s;
    }

    DecorationButtonGroup *m_buttons = nullptr;
    bool m_left = false;
};

K_PLUGIN_FACTORY_WITH_JSON(TitleBarFactory, "titlebar.json", registerPlugin<TitleBar>();)

#include "titlebar.moc"
