#pragma once

#include <QString>

namespace BookFormat {
inline bool supported(const QString& extension)
{
    const QString ext = extension.trimmed().toLower();
    if (ext == QLatin1String("epub"))
        return true;
#ifdef Q_OS_ANDROID
    return false;
#else
    return ext == QLatin1String("pdf") || ext == QLatin1String("mobi")
        || ext == QLatin1String("azw3") || ext == QLatin1String("fb2");
#endif
}

bool validatePayload(const QString& path, const QString& extension);
}
