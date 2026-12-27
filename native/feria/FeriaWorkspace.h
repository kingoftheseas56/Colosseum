#pragma once

#include <QVariantMap>

// A workspace is a presentation label on a regular Feria browser tab. The
// empty label means Main. It is never a profile, storage key or file path.
namespace FeriaWorkspace {
inline QString name(const QVariant &input)
{
    if (input.metaType().id() != QMetaType::QString) return {};
    const auto value = input.toString();
    if (value.size() > 128 || !value.isValidUtf16()) return {};
    for (QChar ch : value) {
        const auto c = ch.unicode();
        if (ch.category() == QChar::Other_Control || (c >= 0x202a && c <= 0x202e)
                || (c >= 0x2066 && c <= 0x2069) || c == 0x200e || c == 0x200f)
            return {};
    }
    const auto label = value.simplified().normalized(QString::NormalizationForm_C);
    if (label.size() > 48 || label.compare(QStringLiteral("Main"), Qt::CaseInsensitive) == 0) return {};
    return label;
}

inline QString fromTab(const QVariantMap &tab)
{
    return tab.value(QStringLiteral("providerId")).toString() == QStringLiteral("browser")
            && !tab.value(QStringLiteral("privateBrowsing")).toBool()
        ? name(tab.value(QStringLiteral("workspace"))) : QString();
}

inline void apply(QVariantMap &tab, const QString &label)
{
    if (label.isEmpty()) tab.remove(QStringLiteral("workspace"));
    else tab.insert(QStringLiteral("workspace"), label);
}
}
