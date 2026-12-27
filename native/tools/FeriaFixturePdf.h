#pragma once
#include <QByteArray>

namespace FeriaFixtures {
inline QByteArray dailyDocument(quint16 port = 0)
{
    // The loopback version has a second page, an outline and annotations.
    // Build all offsets so the document needs no repair or external files.
    QByteArray body = "%PDF-1.4\n";
    QByteArray offsets[16];
    auto appendObject = [&](int id, const QByteArray &payload) {
        offsets[id] = QByteArray::number(body.size()).rightJustified(10, '0');
        body += QByteArray::number(id) + " 0 obj\n" + payload + "\nendobj\n";
    };
    const auto stream = [&](int id, const QByteArray &text) {
        appendObject(id, "<< /Length " + QByteArray::number(text.size()) + " >>\nstream\n" + text + "endstream");
    };
    appendObject(1, port ? "<< /Type /Catalog /Pages 2 0 R /Outlines 8 0 R >>"
                         : "<< /Type /Catalog /Pages 2 0 R >>");
    appendObject(2, port ? "<< /Type /Pages /Kids [3 0 R 6 0 R] /Count 2 >>"
                         : "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    const QByteArray page("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources "
                          "<< /Font << /F1 5 0 R >> >> /Contents ");
    appendObject(3, page + (port ? "4 0 R /Annots [11 0 R 12 0 R 13 0 R 14 0 R 15 0 R] >>" : "4 0 R >>"));
    QByteArray text("BT /F1 24 Tf 72 700 Td (Feria daily PDF fixture) Tj ET\n");
    if (port) text += "BT /F1 18 Tf 72 620 Td (Read next page) Tj 0 -60 Td (Open test site) Tj ET\n";
    stream(4, text);
    appendObject(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>");
    if (port) {
        appendObject(6, page + "7 0 R >>");
        stream(7, "BT /F1 24 Tf 72 700 Td (Second chapter) Tj 0 -580 Td (The last line) Tj ET\n");
        appendObject(8, "<< /Type /Outlines /First 9 0 R /Last 9 0 R /Count 2 >>");
        appendObject(9, "<< /Title (Chapter one) /Parent 8 0 R /Dest [3 0 R /XYZ 72 724 0] "
                        "/First 10 0 R /Last 10 0 R /Count 1 >>");
        appendObject(10, "<< /Title (Final notes) /Parent 9 0 R /Dest [6 0 R /XYZ 72 144 0] >>");
        const QByteArray link("<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect ");
        appendObject(11, link + "[70 615 208 640] /Dest [6 0 R /XYZ 72 724 0] >>");
        appendObject(12, link + "[70 555 208 580] /A << /S /URI /URI (http://127.0.0.1:"
            + QByteArray::number(port) + "/plain-counter-pdf-link) >> >>");
        appendObject(13, link + "[70 495 208 520] /A << /S /URI /URI (file:///ignored) >> >>");
        appendObject(14, link + "[70 435 208 460] /A << /S /URI /URI (mailto:test@example.invalid) >> >>");
        appendObject(15, link + "[70 375 208 400] /A << /S /URI /URI (https://name@example.invalid/) >> >>");
    }
    const int size = port ? 16 : 6;
    const qsizetype xref = body.size();
    body += "xref\n0 " + QByteArray::number(size) + "\n0000000000 65535 f \n";
    for (int id = 1; id < size; ++id) body += offsets[id] + " 00000 n \n";
    body += "trailer\n<< /Size " + QByteArray::number(size) + " /Root 1 0 R >>\nstartxref\n"
        + QByteArray::number(xref) + "\n%%EOF\n";
    return body;
}
}
