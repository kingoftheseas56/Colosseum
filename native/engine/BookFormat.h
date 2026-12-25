#pragma once

#include <QString>

namespace BookFormat {
inline bool supported(const QString& extension)
{
    const QString ext = extension.trimmed().toLower();
    if (ext == QLatin1String("epub") || ext == QLatin1String("pdf"))
        return true;
#ifdef Q_OS_ANDROID
    return false;
#else
    return ext == QLatin1String("mobi")
        || ext == QLatin1String("azw3") || ext == QLatin1String("fb2");
#endif
}

bool validatePayload(const QString& path, const QString& extension);
// What an EPUB calls itself and its language ("en-US"), or "". An upload's label can be the novel's while
// the file is a guide to it, or a translation.
struct EpubLabel { QString title, language; };
EpubLabel epubLabel(const QString& path);
}
