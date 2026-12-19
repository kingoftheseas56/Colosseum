#include "TankorentHtml.h"

#include "TankorentSite.h"

#include <lexbor/css/css.h>
#include <lexbor/html/html.h>
#include <lexbor/selectors/selectors.h>

namespace {

constexpr int kMaxMatches = 1000;

lxb_html_document_t *doc(void *p) { return static_cast<lxb_html_document_t *>(p); }

QString normalizeLabel(QString text)
{
    text = text.simplified();
    while (text.endsWith(QLatin1Char(':')))
        text.chop(1);
    return text.trimmed().toCaseFolded();
}

lxb_dom_node_t *nextElement(lxb_dom_node_t *node)
{
    for (lxb_dom_node_t *n = node ? node->next : nullptr; n; n = n->next)
        if (n->type == LXB_DOM_NODE_TYPE_ELEMENT)
            return n;
    return nullptr;
}

lxb_status_t collect(lxb_dom_node_t *node, lxb_css_selector_specificity_t, void *ctx)
{
    auto *out = static_cast<QList<TankorentHtml::Node> *>(ctx);
    if (out->size() >= kMaxMatches)
        return LXB_STATUS_STOP;
    if (!out->contains(node))
        out->append(node);
    return LXB_STATUS_OK;
}

} // namespace

TankorentHtml::TankorentHtml(const QByteArray &html)
{
    lxb_html_document_t *d = lxb_html_document_create();
    if (!d)
        return;
    if (lxb_html_document_parse(d, reinterpret_cast<const lxb_char_t *>(html.constData()),
                                size_t(html.size())) != LXB_STATUS_OK) {
        lxb_html_document_destroy(d);
        return;
    }
    m_document = d;
}

TankorentHtml::~TankorentHtml()
{
    if (m_document)
        lxb_html_document_destroy(doc(m_document));
}

QList<TankorentHtml::Node> TankorentHtml::select(const QString &selector, Node scope) const
{
    QList<Node> out;
    if (!m_document || selector.trimmed().isEmpty())
        return out;
    lxb_css_parser_t *parser = lxb_css_parser_create();
    lxb_selectors_t *selectors = lxb_selectors_create();
    if (parser && selectors && lxb_css_parser_init(parser, nullptr) == LXB_STATUS_OK
        && lxb_selectors_init(selectors) == LXB_STATUS_OK) {
        const QByteArray s = selector.toUtf8();
        lxb_css_selector_list_t *list = lxb_css_selectors_parse(
            parser, reinterpret_cast<const lxb_char_t *>(s.constData()), size_t(s.size()));
        if (list && parser->status == LXB_STATUS_OK) {
            lxb_dom_node_t *root = scope ? static_cast<lxb_dom_node_t *>(scope)
                                         : lxb_dom_interface_node(doc(m_document));
            lxb_selectors_find(selectors, root, list, collect, &out);
        }
        if (list)
            lxb_css_selector_list_destroy_memory(list);
    }
    if (selectors)
        lxb_selectors_destroy(selectors, true);
    if (parser)
        lxb_css_parser_destroy(parser, true);
    return out;
}

QString TankorentHtml::text(Node node) const
{
    if (!m_document || !node)
        return {};
    size_t len = 0;
    lxb_char_t *raw = lxb_dom_node_text_content(static_cast<lxb_dom_node_t *>(node), &len);
    if (!raw)
        return {};
    const QString value = QString::fromUtf8(reinterpret_cast<const char *>(raw), qsizetype(len)).simplified();
    lxb_dom_document_destroy_text(lxb_dom_interface_document(doc(m_document)), raw);
    return value;
}

QString TankorentHtml::attribute(Node node, const QString &name) const
{
    auto *n = static_cast<lxb_dom_node_t *>(node);
    if (!m_document || !n || n->type != LXB_DOM_NODE_TYPE_ELEMENT)
        return {};
    const QByteArray key = name.toUtf8();
    size_t len = 0;
    const lxb_char_t *v = lxb_dom_element_get_attribute(lxb_dom_interface_element(n),
        reinterpret_cast<const lxb_char_t *>(key.constData()), size_t(key.size()), &len);
    return v ? QString::fromUtf8(reinterpret_cast<const char *>(v), qsizetype(len)).trimmed() : QString();
}

QString TankorentHtml::value(Node scope, const TankorentSiteField &field) const
{
    const auto read = [&](Node n) { return field.attr.isEmpty() ? text(n) : attribute(n, field.attr); };
    QList<Node> matches = field.from.isEmpty() ? QList<Node>{scope} : select(field.from, scope);
    if (!field.label.isEmpty()) {
        const QString wanted = normalizeLabel(field.label);
        QStringList values;
        for (Node n : matches) {
            if (normalizeLabel(text(n)) != wanted)
                continue;
            const QString v = read(nextElement(static_cast<lxb_dom_node_t *>(n)));
            if (!field.all)
                return v;
            if (!v.isEmpty() && !values.contains(v))
                values.append(v);
        }
        return values.join(QStringLiteral(", "));
    }
    if (field.all) {
        QStringList parts;
        for (Node n : matches) {
            const QString v = read(n);
            if (!v.isEmpty() && !parts.contains(v))
                parts.append(v);
        }
        return parts.join(QStringLiteral(", "));
    }
    return matches.isEmpty() ? QString() : read(matches.first());
}
