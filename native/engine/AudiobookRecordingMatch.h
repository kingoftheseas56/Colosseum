#pragma once
#include "BiblioMatching.h"
#include <QObject>
#include <QVariantList>
#include <QVariantMap>

// Pure, conservative source-to-catalogue recording matcher. No network or state.
namespace AudiobookRecordingMatch {
QVariantMap match(const QVariantMap& source, const QVariantList& recordings);
}

class AudiobookRecordingMatcher : public QObject {
    Q_OBJECT
public:
    explicit AudiobookRecordingMatcher(QObject* parent = nullptr) : QObject(parent) {}
    // Work identity is separate from selecting a particular narrator/recording.
    Q_INVOKABLE bool matchesWork(const QString &title, const QString &author,
                                 const QString &releaseTitle, const QString &releaseAuthor) const {
        BiblioMatching::Work book, audio;
        book.title = title;
        book.authors = {author};
        audio.title = releaseTitle;
        audio.authors = {releaseAuthor};
        return BiblioMatching::compare(book, audio) != BiblioMatching::Match::None;
    }
    Q_INVOKABLE QVariantMap matchSource(const QVariantMap& source,
                                       const QVariantList& recordings) const {
        return AudiobookRecordingMatch::match(source, recordings);
    }
};
