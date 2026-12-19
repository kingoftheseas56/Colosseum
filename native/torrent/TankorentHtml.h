#pragma once

// Reads a web page for the Tankorent engine: CSS selectors over a parsed HTML
// document (lexbor). Site files say where a value sits; this finds it.

#include <QByteArray>
#include <QList>
#include <QString>

struct TankorentSiteField;

class TankorentHtml
{
public:
    using Node = void *; // lxb_dom_node_t*; nullptr means the whole document

    explicit TankorentHtml(const QByteArray &html);
    ~TankorentHtml();
    TankorentHtml(const TankorentHtml &) = delete;
    TankorentHtml &operator=(const TankorentHtml &) = delete;

    bool ok() const { return m_document != nullptr; }

    // Elements matching `selector` inside `scope` (document when nullptr).
    // A selector that does not parse matches nothing.
    QList<Node> select(const QString &selector, Node scope = nullptr) const;
    QString text(Node node) const;                 // text content, whitespace collapsed
    QString attribute(Node node, const QString &name) const;

    // One field, read inside `scope`:
    //   from   selector (empty: the scope itself)
    //   attr   read this attribute instead of the text
    //   label  among the matches, the one whose text is this label; the value is
    //          its next element sibling ("<td>Info Hash:</td><td>abc…</td>")
    //   all    every match (with label: every labelled value), joined with ", "
    QString value(Node scope, const TankorentSiteField &field) const;

private:
    void *m_document = nullptr; // lxb_html_document_t*
};
