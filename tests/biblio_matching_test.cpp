// Standalone Qt Core regression tests. Link with native/engine/BiblioMatching.cpp.
#include "../native/engine/BiblioMatching.h"
#include <QJsonDocument>
#include <QUrlQuery>
#include <cstdio>

using namespace BiblioMatching;

int main()
{
    int checks = 0;
    auto check = [&](bool ok, const char *name) {
        if (!ok)
            qFatal("Failed: %s", name);
        ++checks;
    };
    Work book{"The Island", {"George R. R. Example"}};
    Work audio{"Island", {"George RR Example"}};
    check(compare(book, audio) == Match::TitleAuthor, "packed initials");
    audio.authors = {"George R. S. Example"};
    check(compare(book, audio) == Match::None, "contradictory initials");
    book = Work{"Arctic Homestead", {"Norma Cobb & Charles W. Sasser"}};
    audio = Work{"Arctic Homestead", {"Charles W. Sasser","Norma Cobb"}};
    check(compare(book, audio) == Match::TitleAuthor, "credit order");
    audio.authors.removeLast();
    check(compare(book, audio) == Match::None, "missing coauthor");
    book = Work{"Matched (Matched Trilogy, Book 1)", {"Ally Condie"}};
    audio = Work{"Matched", {"Ally Condie"}, {}, {{"Matched","2"}}};
    check(compare(book, audio) == Match::None, "wrong volume");
    audio.series[0].position = "1";
    check(compare(book, audio) == Match::SeriesPosition, "numbered edition");
    book = Work{"Haunting Adeline", {"H. D. Carlton"}};
    audio = Work{"Hunting Adeline", book.authors};
    check(compare(book, audio) == Match::None, "different sequel");
    book = Work{"1984", {"George Orwell"}};
    book.openLibraryWork = "OL123W";
    auto search = QJsonDocument::fromJson(R"({"search":[{"id":"Q1"}]})").object();
    auto entities = QJsonDocument::fromJson(R"({"Q1":{"labels":{"en":{"value":"Nineteen Eighty-Four"}},
        "claims":{"P648":[{"mainsnak":{"datavalue":{"value":"OL123W"}}}]}}})").object();
    check(addWikidata(book, search, entities) == 1, "work identifier");
    audio = Work{"Nineteen Eighty-Four", {"George Orwell"}};
    check(compare(book, audio) == Match::Alias, "alternate title");
    audio.authors = {"Other Author"};
    check(compare(book, audio) == Match::None, "alias with wrong author");
    auto google = QJsonDocument::fromJson(R"({"items":[
        {"volumeInfo":{"title":"1984","authors":["Other Author"],"description":"wrong"}},
        {"volumeInfo":{"title":"1984","authors":["George Orwell"],"description":"right"}}]})").object();
    check(addGoogleBooks(book, google) == 1 && book.descriptions == QStringList{"right"}, "Google identity");
    check(QUrlQuery(googleSearch(book)).hasQueryItem("q") && QUrlQuery(wikidataSearch(book)).queryItemValue("search") == "1984", "search URLs");
    check(compare(Work{"Verity", {"Colleen Hoover"}}, Work{"Confess", {"Colleen Hoover"}})
          == Match::None, "same author, different book");
    check(compare(Work{"Now Here", {"Author"}}, Work{"Nowhere", {"Author"}})
          == Match::None, "word boundaries");
    check(compare(Work{"Verity", {"Colleen Hoover"}}, Work{"Verity", {"Colleen Hoover"}})
          == Match::TitleAuthor, "same book");
    std::printf("%d checks passed\n", checks);
}
