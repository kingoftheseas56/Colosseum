#pragma once
#include <QByteArray>
#include <QStringList>
#include <QUrl>

QStringList parseDlsLinks(const QByteArray &html, const QUrl &page);
QUrl directArchiveUrl(const QUrl &redirect);
