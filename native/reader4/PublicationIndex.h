#pragma once

#include "core/Search.h"
#include "epub/PathUtil.h"
#include <QDomDocument>
#include <QUrl>
#include <QRegularExpression>

// Spindle offsets and DOM destinations use the same UTF-16 body projection.
// Keep the archive on the indexing thread separate from the live renderer.
struct PublicationIndex {
    struct Link { int begin, end; QString href; bool note; };
    struct Target { int offset; QString text; bool note; };
    struct Section {
        QHash<QString, Target> targets;
        QList<Link> links;
    };
    QVector<ChapterText> texts;
    QList<Section> sections;
    QList<qint64> starts{0};

    static void project(QDomElement element, QString &body, Section &section) {
        const QString tag = element.tagName().section(':',-1).toLower();
        if (tag=="script" || tag=="style" || tag=="head") return;
        static const QRegularExpression block("^(p|li|div|br|h[1-6]|tr|section|aside|blockquote|hr|td)$");
        const bool separate = block.match(tag).hasMatch();
        if (separate) body += ' ';
        const int start = int(body.size());
        for (auto n=element.firstChild(); !n.isNull(); n=n.nextSibling()) {
            if (n.isElement()) project(n.toElement(),body,section);
            else if (n.isText() || n.isCDATASection()) body += n.nodeValue();
        }
        const auto semantics = element.attribute("epub:type")+" "+element.attribute("role")+" "+element.attribute("class");
        static const QRegularExpression notes("(footnote|endnote|noteref|doc-note)",QRegularExpression::CaseInsensitiveOption);
        const bool note = notes.match(semantics).hasMatch();
        const auto id=element.attribute("id",element.attribute("xml:id",element.attribute("name")));
        if (!id.isEmpty()) {
            auto text=body.mid(start,qMin<qsizetype>(body.size()-start,8192)).simplified();
            if (text.size()<4 && (tag=="a" || tag=="span") && !element.parentNode().isNull())
                text=element.parentNode().toElement().text().left(8192).simplified();
            section.targets.insert(id,{start,text,note});
        }
        const auto href=element.attribute("href");
        if (tag=="a" && !href.isEmpty() && QUrl(href).isRelative() && !href.startsWith("//"))
            section.links.append({start,int(body.size()),href,note});
        if (separate) body += ' ';
    }
    Section parse(const QString &xml, QString &body) const {
        QDomDocument doc;
        Section section;
        auto source=xml;
        source.replace("&nbsp;","&#160;");
        if (doc.setContent(source,QDomDocument::ParseOption::PreserveSpacingOnlyNodes)) {
            project(doc.documentElement(),body,section);
        } else body=extractChapterBody(xml);
        return section;
    }
    static PublicationIndex build(const QString &file) {
        PublicationIndex result;
        EpubBook book;
        if (!book.open(file)) return result;
        for (const auto &chapter:book.chapters()) {
            QString body;
            result.sections.append(result.parse(book.readText(chapter.path),body));
            auto text=buildChapterText({chapter.path,chapter.label},body);
            result.starts.append(result.starts.last()+qMax<qsizetype>(1,body.size()));
            text.compactBody.clear();
            text.compactToOriginal.clear();
            result.texts.append(std::move(text));
        }
        return result;
    }
};
