#include "RuntimeCaptureObserver.h"
#include "LanistaEventLog.h"
#include <QCryptographicHash>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTouchEvent>
#include <cstdio>
#include <cstdlib>
#include <mutex>

namespace {
QtMessageHandler previousHandler = nullptr;
void diaryMessage(QtMsgType type, const QMessageLogContext &context, const QString &message) {
    static thread_local bool forwarding = false;
    if (forwarding) return; // do not recursively enter either handler
    forwarding = true;
    if (type == QtWarningMsg || type == QtCriticalMsg || type == QtFatalMsg) {
        // Never keep warning text: providers routinely put titles, URLs or tokens in it.
        const auto digest = QCryptographicHash::hash(message.left(4096).toUtf8(),QCryptographicHash::Sha256).toHex();
        LanistaEventLog::diary().record(QStringLiteral("error"),{
            {QStringLiteral("state"),type == QtWarningMsg ? QStringLiteral("warning") : QStringLiteral("critical")},
            {QStringLiteral("category"),QString::fromLatin1(context.category ? context.category : "default")},
            {QStringLiteral("fingerprint"),QString::fromLatin1(digest)}});
    }
    if (previousHandler) previousHandler(type,context,message);
    else {
        const QByteArray bytes = qFormatLogMessage(type,context,message).toLocal8Bit();
        std::fputs(bytes.constData(),stderr); std::fputc('\n',stderr);
        if (type == QtFatalMsg) std::abort();
    }
    forwarding = false;
}
QString namedAncestor(QQuickItem *item) {
    for (int depth=0; item && depth<64; ++depth, item=item->parentItem())
        if (!item->objectName().isEmpty()) return item->objectName();
    return {};
}
}
RuntimeCaptureObserver::RuntimeCaptureObserver(QObject *parent) : QObject(parent) {}
void RuntimeCaptureObserver::installMessageHandler() {
    static std::once_flag once;
    std::call_once(once,[] { previousHandler=qInstallMessageHandler(diaryMessage); });
}
void RuntimeCaptureObserver::setPerformanceRecording(bool recording)
{
    if (m_performanceRecording == recording) return;
    m_performanceRecording = recording;
    emit performanceRecordingChanged();
}

qint64 RuntimeCaptureObserver::nowMs() const
{
    return LanistaEventLog::diary().nowMs();
}

void RuntimeCaptureObserver::record(const QString &kind, const QVariantMap &fields) {
    if (kind == QLatin1String("navigation")) {
        const QString world=fields.value(QStringLiteral("world")).toString();
        const QString surface=fields.value(QStringLiteral("surface")).toString();
        if (m_hasNavigation && world==m_lastWorld && surface==m_lastSurface) return;
        m_lastWorld=world; m_lastSurface=surface; m_hasNavigation=true;
    }
    LanistaEventLog::diary().record(kind,QJsonObject::fromVariantMap(fields));
}
bool RuntimeCaptureObserver::eventFilter(QObject *watched, QEvent *event) {
    // No scroll/move/frame/paint work. Input observation is not an assertion that a
    // control activated successfully; playback and route events describe the result.
    if (event->type()!=QEvent::MouseButtonRelease && event->type()!=QEvent::TouchEnd
        && event->type()!=QEvent::KeyRelease) return false;
    auto *window=qobject_cast<QQuickWindow *>(watched);
    if (!window) return false; // one observation at the window, not at every receiver
    QString target, action;
    if (event->type()==QEvent::KeyRelease) {
        if (window->activeFocusItem() && window->activeFocusItem()->property("echoMode").isValid()) return false;
        const int key=static_cast<QKeyEvent *>(event)->key();
        switch(key) {
        case Qt::Key_Return: case Qt::Key_Enter: action=QStringLiteral("activate"); break;
        case Qt::Key_Space: action=QStringLiteral("space"); break;
        case Qt::Key_Escape: action=QStringLiteral("escape"); break;
        default: return false; // never record typed text
        }
        target=namedAncestor(window->activeFocusItem());
    } else {
        QPointF point;
        if (event->type()==QEvent::MouseButtonRelease)
            point=static_cast<QMouseEvent *>(event)->position();
        else {
            const auto *touch=static_cast<QTouchEvent *>(event);
            if (touch->points().isEmpty()) return false;
            point=touch->points().first().position();
        }
        QQuickItem *item=window->contentItem();
        for (int depth=0; item && depth<64; ++depth) {
            const QPointF local=item->mapFromScene(point);
            auto *child=item->childAt(local.x(),local.y());
            if (!child) break;
            item=child;
        }
        target=namedAncestor(item);
        action=QStringLiteral("pointerRelease");
    }
    if (!target.isEmpty())
        LanistaEventLog::diary().record(QStringLiteral("input"),{
            {QStringLiteral("action"),action},{QStringLiteral("target"),target}});
    return false;
}
