#pragma once
#include <QByteArray>

namespace FeriaFixtures {
inline QByteArray dailyDocument()
{
    // Pure ASCII, valid one-page PDF with computed xref offsets.
    QByteArray body = "%PDF-1.4\n";
    QByteArray offsets[6];
    auto appendObject = [&](int id, const QByteArray &payload) {
        offsets[id] = QByteArray::number(body.size()).rightJustified(10, '0');
        body += QByteArray::number(id) + " 0 obj\n" + payload + "\nendobj\n";
    };
    appendObject(1, "<< /Type /Catalog /Pages 2 0 R >>");
    appendObject(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>");
    appendObject(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>");
    const QByteArray text("BT /F1 24 Tf 72 700 Td (Feria daily PDF fixture) Tj ET\n");
    appendObject(4, "<< /Length " + QByteArray::number(text.size()) + " >>\nstream\n" + text + "endstream");
    appendObject(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>");
    const qsizetype xref = body.size();
    body += "xref\n0 6\n0000000000 65535 f \n";
    for (int id = 1; id <= 5; ++id) body += offsets[id] + " 00000 n \n";
    body += "trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n"
        + QByteArray::number(xref) + "\n%%EOF\n";
    return body;
}
}
