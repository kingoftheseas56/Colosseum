#include "update/WindowsDelta.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <algorithm>

namespace Colosseum::Update {
namespace {

bool keys(const QJsonObject& object, const QStringList& expected)
{
    return object.size() == expected.size()
        && std::all_of(expected.cbegin(), expected.cend(),
                       [&object](const QString& key) { return object.contains(key); });
}

QByteArray digest(const QJsonValue& value)
{
    static const QRegularExpression hex(QStringLiteral("\\A[0-9a-f]{64}\\z"));
    const auto text = value.toString();
    return hex.match(text).hasMatch() ? QByteArray::fromHex(text.toLatin1()) : QByteArray{};
}

} // namespace

bool windowsInventoryPath(const QString& path)
{
    if (path.isEmpty() || path.size() > 1024 || path.endsWith(u'/'))
        return false;
    for (const QString& part : path.split(u'/')) {
        if (part.isEmpty() || part.size() > 255 || part.startsWith(u' ') || part.endsWith(u' ')
            || part.endsWith(u'.') || part == QStringLiteral(".") || part == QStringLiteral(".."))
            return false;
        for (QChar ch : part) {
            if (ch.unicode() < 32 || QStringLiteral("\\\\:\"<>|?*").contains(ch))
                return false;
        }
        static const QRegularExpression device(QStringLiteral(
            "\\A(?:CON|PRN|AUX|NUL|CONIN\\$|CONOUT\\$|(?:COM|LPT)[0-9¹²³])\\z"),
            QRegularExpression::CaseInsensitiveOption);
        if (device.match(part.section(u'.', 0, 0).trimmed()).hasMatch())
            return false;
    }
    return true;
}

std::optional<WindowsInventory> parseWindowsInventory(const QByteArray& bytes)
{
    if (bytes.isEmpty() || bytes.size() > kWindowsInventoryLimit)
        return std::nullopt;
    const auto json = QJsonDocument::fromJson(bytes).object();
    const auto version = Version::parseCanonical(json.value(QStringLiteral("version")).toString());
    const auto rows = json.value(QStringLiteral("files")).toArray();
    if (!keys(json, {QStringLiteral("schemaVersion"), QStringLiteral("version"), QStringLiteral("files")})
        || json.value(QStringLiteral("schemaVersion")).toInt() != 1 || !version
        || rows.isEmpty() || rows.size() > 40000)
        return std::nullopt;
    WindowsInventory result{*version, {}};
    QMap<QString, QString> parentSpelling;
    for (const auto& value : rows) {
        const auto row = value.toObject();
        WindowsManagedFile file{row.value(QStringLiteral("path")).toString(),
                                row.value(QStringLiteral("size")).toInteger(-1),
                                digest(row.value(QStringLiteral("sha256")))};
        const auto key = file.path.toCaseFolded();
        if (!keys(row, {QStringLiteral("path"), QStringLiteral("size"), QStringLiteral("sha256")})
            || !windowsInventoryPath(file.path) || file.size < 0 || file.size > 2LL * 1024 * 1024 * 1024
            || file.sha256.isEmpty() || result.files.contains(key)
            || key == QLatin1String(kWindowsInventory) || key == QLatin1String("uninstall.exe"))
            return std::nullopt;
        result.files.insert(key, file);
        for (qsizetype split = file.path.indexOf(u'/'); split >= 0; split = file.path.indexOf(u'/', split + 1)) {
            const auto parent = file.path.left(split);
            const auto folded = parent.toCaseFolded();
            if (parentSpelling.contains(folded) && parentSpelling.value(folded) != parent)
                return std::nullopt;
            parentSpelling.insert(folded, parent);
        }
    }
    for (auto it = parentSpelling.cbegin(); it != parentSpelling.cend(); ++it) {
        if (result.files.contains(it.key()))
            return std::nullopt;
    }
    if (!result.files.contains(QStringLiteral("native/build-msvc/colosseum.exe"))
        || !result.files.contains(QStringLiteral("qml/main.qml")))
        return std::nullopt;
    return result;
}

std::optional<WindowsDelta> parseWindowsDelta(const QByteArray& bytes)
{
    if (bytes.isEmpty() || bytes.size() > kWindowsDescriptorLimit)
        return std::nullopt;
    const auto json = QJsonDocument::fromJson(bytes).object();
    const auto base = Version::parseCanonical(json.value(QStringLiteral("baseVersion")).toString());
    const auto target = Version::parseCanonical(json.value(QStringLiteral("targetVersion")).toString());
    const auto first = Version::parseCanonical(QStringLiteral("1.7.0"));
    const auto asset = json.value(QStringLiteral("asset")).toObject();
    if (!keys(json, {QStringLiteral("schemaVersion"), QStringLiteral("baseVersion"),
                     QStringLiteral("baseInventorySha256"), QStringLiteral("targetVersion"),
                     QStringLiteral("targetInventorySha256"), QStringLiteral("releaseManifestSha256"),
                     QStringLiteral("asset")})
        || json.value(QStringLiteral("schemaVersion")).toInt() != 1 || !base || !target
        || base->compare(*first) < 0 || target->compare(*base) <= 0
        || !keys(asset, {QStringLiteral("name"), QStringLiteral("size"), QStringLiteral("sha256")}))
        return std::nullopt;
    WindowsDelta delta{*base, digest(json.value(QStringLiteral("baseInventorySha256"))),
                       *target, digest(json.value(QStringLiteral("releaseManifestSha256"))),
                       digest(json.value(QStringLiteral("targetInventorySha256"))),
                       asset.value(QStringLiteral("name")).toString(),
                       asset.value(QStringLiteral("size")).toInteger(-1),
                       digest(asset.value(QStringLiteral("sha256")))};
    if (delta.baseInventorySha256.isEmpty() || delta.targetInventorySha256.isEmpty()
        || delta.releaseManifestSha256.isEmpty() || delta.assetSha256.isEmpty()
        || delta.assetSize <= 0 || delta.assetSize > 1024LL * 1024 * 1024
        || delta.assetName != QStringLiteral("Colosseum-%1-to-%2-win-x64-delta.zip")
                             .arg(base->canonical(), target->canonical()))
        return std::nullopt;
    return delta;
}

QByteArray readWindowsUpdateFile(const QString& path, qint64 cap)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly) || file.size() > cap)
        return {};
    const auto bytes = file.read(cap + 1);
    return bytes.size() <= cap && file.atEnd() ? bytes : QByteArray{};
}

} // namespace Colosseum::Update
