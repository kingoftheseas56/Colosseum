#pragma once

#include "update/UpdateVersion.h"

#include <QByteArray>
#include <QMap>
#include <QString>

#include <optional>

namespace Colosseum::Update {

inline constexpr auto kWindowsInventory = "windows-install-inventory.json";
inline constexpr auto kWindowsDeltaDescriptor = "colosseum-windows-delta-v1.json";
inline constexpr auto kWindowsUpdaterDirectory = "Colosseum.__updater";
inline constexpr auto kWindowsUpdaterExe = "colosseum-update.exe";
inline constexpr qsizetype kWindowsInventoryLimit = 8 * 1024 * 1024;
inline constexpr qsizetype kWindowsDescriptorLimit = 16 * 1024;

struct WindowsManagedFile {
    QString path;
    qint64 size = 0;
    QByteArray sha256;
    bool operator==(const WindowsManagedFile& other) const
    {
        return path == other.path && size == other.size && sha256 == other.sha256;
    }
};

struct WindowsInventory {
    Version version;
    // Folded keys model the case-insensitive install namespace. The original
    // spelling in each record is used when reading and creating the tree.
    QMap<QString, WindowsManagedFile> files;
};

struct WindowsDelta {
    Version baseVersion;
    QByteArray baseInventorySha256;
    Version targetVersion;
    QByteArray releaseManifestSha256;
    QByteArray targetInventorySha256;
    QString assetName;
    qint64 assetSize = 0;
    QByteArray assetSha256;
};

bool windowsInventoryPath(const QString& path);
std::optional<WindowsInventory> parseWindowsInventory(const QByteArray& bytes);
std::optional<WindowsDelta> parseWindowsDelta(const QByteArray& bytes);
QByteArray readWindowsUpdateFile(const QString& path, qint64 cap);

} // namespace Colosseum::Update
