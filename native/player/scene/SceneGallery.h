#pragma once

#include "SceneRecognition.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QSaveFile>
#include <QUrl>
#include <cmath>
#include <cstring>

namespace theatre::scene {

// Only derived public cast references belong here. Never persist a frame, probe,
// viewing history, character names or the roster of a particular episode.
class SceneGallery {
public:
    static constexpr int MaxEntries = 1024;

    SceneGallery(const QString &root, const QByteArray &models, const QString &id, const QUrl &portrait)
    {
        static const QRegularExpression stable(QStringLiteral("^(tmdb|tvmaze):[1-9][0-9]*$"));
        if (root.isEmpty() || !QDir::isAbsolutePath(root) || models.isEmpty()
            || !stable.match(id).hasMatch() || portrait.scheme() != "https")
            return;
        directory = QDir(root).filePath("scene-gallery");
        key = hash("yunet-2023mar-sface-2021dec-v1\n" + models + '\n'
                   + id.toUtf8() + '\n' + portrait.toEncoded());
        path = QDir(directory).filePath(QString::fromLatin1(key.toHex()) + ".face");
    }

    bool enabled() const { return !key.isEmpty(); }

    std::optional<Feature> read() const
    {
        QFile file(path);
        if (!enabled() || QFileInfo(directory).isSymLink() || QFileInfo(path).isSymLink()
            || !file.open(QIODevice::ReadOnly))
            return {};
        const auto record = file.read(sizeof(Feature) + 33);
        if (record.size() != sizeof(Feature) + 32
            || record.mid(sizeof(Feature)) != hash(key + record.left(sizeof(Feature))))
            return {};
        Feature result;
        std::memcpy(result.data(), record.constData(), sizeof(result));
        double norm = 0;
        for (const auto x : result)
            norm += x * x;
        if (!std::isfinite(norm) || std::abs(norm - 1) > 0.001)
            return {};
        return result;
    }

    void write(const Feature &reference) const
    {
        if (!enabled() || QFileInfo(directory).isSymLink() || QFileInfo(path).isSymLink()
            || !QDir().mkpath(directory))
            return;
        const QByteArray bytes(reinterpret_cast<const char *>(reference.data()), sizeof(reference));
        const auto record = bytes + hash(key + bytes);
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(record) != record.size() || !file.commit())
            return;
        const auto entries = QDir(directory).entryInfoList({"*.face"}, QDir::Files | QDir::NoSymLinks,
                                                           QDir::Time);
        for (int i = MaxEntries; i < entries.size(); ++i)
            QFile::remove(entries[i].filePath());
    }

private:
    static QByteArray hash(const QByteArray &bytes)
    {
        return QCryptographicHash::hash(bytes, QCryptographicHash::Sha256);
    }
    QString directory, path;
    QByteArray key;
};
} // namespace theatre::scene
