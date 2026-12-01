#pragma once
#include <QObject>
#include <QVariantMap>

class SmartPlayBridge final : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE int preferredLocalMovie(const QVariantList &copies, const QStringList &languages) const;
    Q_INVOKABLE QVariantMap pick(const QVariantList &rows, const QString &quality,
                                const QVariantMap &context) const;
};
