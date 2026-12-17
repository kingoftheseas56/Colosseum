#include <QFile>
#include "engine/ComicDlsParse.h"

#include <cstdlib>
#include <iostream>

namespace {
void require(bool condition, const char *message)
{
    if (!condition) {
        std::cerr << "FAIL: " << message << '\n';
        std::exit(1);
    }
}
} // namespace

int main(int argc, char **argv)
{
    qputenv("COLOSSEUM_TANKORENT_SITES_DIR", TEST_SITES_DIR);
    const QUrl page("https://getcomics.org/marvel/test/");
    for (int i = 1; i < argc; ++i) {
        QFile input(argv[i]);
        require(input.open(QIODevice::ReadOnly), "open release post");
        const auto urls = parseDlsLinks(input.readAll(), page);
        std::cout << urls.size() << " signed candidates" << std::endl;
        require(!urls.isEmpty(), "live release resolves");
    }
    require(directArchiveUrl(QUrl("https://pixeldrain.com/u/ABcd1234"))
        == QUrl("https://pixeldrain.com/api/file/ABcd1234"), "public file endpoint");
    require(directArchiveUrl(QUrl("https://pixeldrain.com.example/u/ABcd1234")).isEmpty(), "host fence");
    require(directArchiveUrl(QUrl("https://pixeldrain.com/u/a/b")).isEmpty(), "file id fence");
    // 1) signed DOWNLOAD NOW leads; bare ad-gate /dls/<token>/ (no ":sig") excluded
    const QByteArray post1 = R"(
        <a href="https://getcomics.org/dls/abc123/">bare ad gate</a>
        <a title="DOWNLOAD NOW" class="aio-red" href="https://getcomics.org/dls/payload:sig==">DOWNLOAD NOW</a>
        <a title="MAIN SERVER" href="https://getcomics.org/dls/payload2:sig2==">Mirror</a>
    )";
    const QStringList r1 = parseDlsLinks(post1, page);
    require(r1.size() == 2, "signed links kept, ad-gate excluded");
    require(r1.first().contains("payload:sig=="), "DOWNLOAD NOW leads");

    const QByteArray post2 = R"(
        <a title="DOWNLOAD NOW" href="https://getcomics.org/dls/main:sig==">DOWNLOAD NOW</a>
        <a href="https://getcomics.org/dls/pd:sig2==">PIXELDRAIN</a>
    )";
    const QStringList r2 = parseDlsLinks(post2, page);
    require(r2.size() == 2, "pixeldrain is a candidate");
    require(r2.first().contains("main:sig=="), "main link survives");

    const QByteArray post3 = R"(
        <a title="PixelDrain mirror" href="https://getcomics.org/dls/pd2:sig3==">Mirror</a>
        <a title="MAIN SERVER" href="https://getcomics.org/dls/ok:sig4==">Mirror</a>
    )";
    const QStringList r3 = parseDlsLinks(post3, page);
    require(r3.size() == 2 && r3.first().contains("ok:sig4=="), "main server precedes pixeldrain");

    // 4) duplicates collapse
    const QByteArray post4 = R"(
        <a href="https://getcomics.org/dls/same:sig==">A</a>
        <a href="https://getcomics.org/dls/same:sig==">B</a>
    )";
    require(parseDlsLinks(post4, page).size() == 1, "duplicate hrefs collapse");

    std::cout << "comic_dls_parse_harness PASS\n";
    return 0;
}
