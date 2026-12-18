#pragma once
#include <QString>
#include <QUrl>
#include <QVector>

namespace kobalt {
struct DictionaryChoice
{
    QString id, name;
    QString language = {};
    bool fallback = false;
};

struct DictionaryResult
{
    QString word, html, source, dictionary, dictionaryId, language, error;
    QUrl baseUrl;
    qint64 elapsedMs = 0;
    bool received = false, restored = false;
};

// Choice id prefixes. Book checkpoints save choice ids as `dictionary_id`, so
// these strings must not change.
namespace dictionaryIds {
constexpr char downloaded[] = "downloaded:";
constexpr char folder[] = "folder:";

inline bool has(const QString &id, const char *prefix)
{
    return id.startsWith(QLatin1String(prefix));
}

// The id without `prefix`. Call it only when `has(id, prefix)`.
inline QString withoutPrefix(const QString &id, const char *prefix)
{
    return id.mid(int(qstrlen(prefix)));
}
} // namespace dictionaryIds

// Calls run synchronously on the GUI thread without pumping events. An async
// provider needs a separate contract; it must not nest an event loop here.
class DictionaryService
{
public:
    virtual ~DictionaryService() = default;
    virtual QVector<DictionaryChoice> choices() const = 0;

    virtual void setLanguage(const QString &) { }

    virtual QString preferredDictionary(const QString &) const { return {}; }

    virtual bool select(const QString &book, const QString &id, QString *error) = 0;
    virtual DictionaryResult lookup(const QString &book, const QString &word) = 0;
};
} // namespace kobalt
