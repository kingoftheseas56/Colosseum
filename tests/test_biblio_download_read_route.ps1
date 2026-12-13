$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$main = Get-Content -Raw -LiteralPath (Join-Path $root "qml/Main.qml")
$downloads = Get-Content -Raw -LiteralPath (Join-Path $root "qml/DownloadsPage.qml")
$localDownloads = Get-Content -Raw -LiteralPath (Join-Path $root "native/engine/LocalDownloads.cpp")

function Require-In([string]$text, [string]$needle, [string]$message) {
    if ($text -notlike "*$needle*") {
        Write-Host "FAIL: $message"
        exit 1
    }
}

# One physical EPUB must be one Biblio session whether entered from its detail page or Downloads.
Require-In $main '"target": { "path": path, "book": b, "id": path }' "book session identity must be the local file path"

# Downloads must preserve enough persisted metadata for Reader2/audiobook pairing and a useful taskbar title.
Require-In $main 'win.openBookSession(item.path, { id: item.id || item.path, title: item.title || ""' "Downloads Read must pass the local path and title"
Require-In $main 'author: item.author || "", editionId: item.id || ""' "Downloads Read must pass author and the exact edition"
Require-In $main 'editionTransport: String(item.id || "").length === 40 ? "torrent" : "books"' "Downloads Read must pass the source transport"


# The durable Books index must feed the Biblio Downloads shelf, whose completed row exposes Read.
Require-In $localDownloads 'm_books->downloadedBooks()' "LocalDownloads must enumerate completed direct editions"
Require-In $localDownloads 'invokeList(m_bookTorrents, "downloadedBooks")' "LocalDownloads must enumerate completed torrent editions"
Require-In $localDownloads 'QStringLiteral("world"), QStringLiteral("biblio")' "completed books must enter the Biblio lane"
Require-In $downloads 'text: row.rowData.world === "theatre" ? "Play" : "Read"' "Biblio completed rows must expose Read"
Require-In $downloads 'onTriggered: root.openRequested(row.rowData)' "completed row Read must emit the exact persisted row"

Write-Host "Biblio Downloads->Reader route: OK"