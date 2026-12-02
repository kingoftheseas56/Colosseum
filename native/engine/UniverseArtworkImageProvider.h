
#pragma once

#include <QPointer>
#include <QQuickImageProvider>

class SourceContentStore;

// Image consumers receive ordinary asynchronous pixmaps. Texture.source obtains
// the same materialized file through SourceContentStore after the Image is ready.
class UniverseArtworkImageProvider final : public QQuickAsyncImageProvider
{
public:
    explicit UniverseArtworkImageProvider(SourceContentStore* content);
    QQuickImageResponse* requestImageResponse(const QString& id, const QSize& requestedSize) override;

private:
    QPointer<SourceContentStore> m_content;
};
