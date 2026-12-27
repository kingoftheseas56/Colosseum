#pragma once
#include <QByteArray>

namespace FeriaFixtures {
// Self-authored one-page sample, written with PyMuPDF using AES-256 and
// the public test password "sunrise". Only used by local test fixtures.
inline QByteArray protectedDocument()
{
    return QByteArray::fromBase64(
        "JVBERi0xLjcKJcK1wrYKJSBXcml0dGVuIGJ5IE11UERGIDEuMjguMgoKMSAwIG9iago8PC9UeXBlL0NhdGFsb2cvUGFn"
        "ZXMgMiAwIFIvSW5mbzw8L1Byb2R1Y2VyPDRCRjYxMUZERTI0MjA1MDBFRDNCMDg5NUE2MjE2M0M3NThERDIwNTMzQ0I4"
        "RkIzOTQ3Q0U2RDAzQjU5OTE3QTI+Pj4+PgplbmRvYmoKCjIgMCBvYmoKPDwvVHlwZS9QYWdlcy9Db3VudCAxL0tpZHNb"
        "NCAwIFJdPj4KZW5kb2JqCgozIDAgb2JqCjw8L0ZvbnQ8PC9oZWx2IDUgMCBSPj4+PgplbmRvYmoKCjQgMCBvYmoKPDwv"
        "VHlwZS9QYWdlL01lZGlhQm94WzAgMCA0ODAgMzIwXS9Sb3RhdGUgMC9SZXNvdXJjZXMgMyAwIFIvUGFyZW50IDIgMCBS"
        "L0NvbnRlbnRzWzYgMCBSIDcgMCBSIDggMCBSXT4+CmVuZG9iagoKNSAwIG9iago8PC9UeXBlL0ZvbnQvU3VidHlwZS9U"
        "eXBlMS9CYXNlRm9udC9IZWx2ZXRpY2EvRW5jb2RpbmcvV2luQW5zaUVuY29kaW5nPj4KZW5kb2JqCgo2IDAgb2JqCjw8"
        "L0xlbmd0aCAxMjgvRmlsdGVyL0ZsYXRlRGVjb2RlPj4Kc3RyZWFtCiHnGx55DytRnLBjGLCZ3SC+D24mLE2wtR+TJv5i"
        "CH6wg+Yg4Fx67ROKPEeIQCnFp1nR9UmlWHGNh5uLhUH9snm1HXhFgkugkU16lXCa6hFQwNgg5w/S0S2BILB8NVbP0SmR"
        "nDebvQ4m8XPVbeSeZdAavEq0IIUox1n8coAKknHxCmVuZHN0cmVhbQplbmRvYmoKCjcgMCBvYmoKPDwvTGVuZ3RoIDEx"
        "Mi9GaWx0ZXIvRmxhdGVEZWNvZGU+PgpzdHJlYW0KIZAXGEmzsui6AMYCK/Dg0N8V9sTscDKCSjLAjc/KqYHUOF1zIPGu"
        "DxfTNqmy+ytQELG0/NvtZr6D+kteR3EBUuEB/nuEagCdOc1lUAFelYWYGQTnLRO3eMg/oAKn2HaGLkhhrVDkt4wQZ5pW"
        "uf2CugplbmRzdHJlYW0KZW5kb2JqCgo4IDAgb2JqCjw8L0xlbmd0aCAxMjgvRmlsdGVyL0ZsYXRlRGVjb2RlPj4Kc3Ry"
        "ZWFtCvw9mU1nxdSwRYeTQnrKdlHsDLilVt4IC+00DdUwnT/6tJkgM8UGvW6nkrPPTMyAkCXED6OSRQzakaRswF9bX3Dn"
        "kxw9xtWu6WXb34+Q53T4r9vp16MQu3omSemC/ElTJIWEKI8Go1M7/j1Qg1JR2TmTDcRVN1Xy/IV9BDP/JMEeCmVuZHN0"
        "cmVhbQplbmRvYmoKCnhyZWYKMCA5CjAwMDAwMDAwMDAgNjU1MzUgZiAKMDAwMDAwMDA0MiAwMDAwMCBuIAowMDAwMDAw"
        "MTcyIDAwMDAwIG4gCjAwMDAwMDAyMjQgMDAwMDAgbiAKMDAwMDAwMDI2NSAwMDAwMCBuIAowMDAwMDAwMzg0IDAwMDAw"
        "IG4gCjAwMDAwMDA0NzMgMDAwMDAgbiAKMDAwMDAwMDY3MCAwMDAwMCBuIAowMDAwMDAwODUxIDAwMDAwIG4gCgp0cmFp"
        "bGVyCjw8L1NpemUgOS9Sb290IDEgMCBSL0lEWzwyNDc1QzNBNUMyOTk2RjZGNkNDMkJGQzM4MTc4QzNCMj48REE1NTQz"
        "M0Q5MDU2Q0NBRUUxNjJBNThERjFENkZEREY+XS9FbmNyeXB0PDwvRmlsdGVyL1N0YW5kYXJkL1IgNi9WIDUvTGVuZ3Ro"
        "IDI1Ni9QIC00L0VuY3J5cHRNZXRhZGF0YSB0cnVlL1N0bUYvU3RkQ0YvU3RyRi9TdGRDRi9DRjw8L1N0ZENGPDwvQXV0"
        "aEV2ZW50L0RvY09wZW4vQ0ZNL0FFU1YzL0xlbmd0aCAzMj4+Pj4vTzwyRjRDODQzMEE3MTczMjMxRTcwQjNBMEFDQ0Ix"
        "OTc1MkI2NzU2RjA2RDg1NTFEREEzMUY4NzI0OTAzQ0MwQURENjREQjAyRDg5MzkwMDY3NjBDRDlBMzJFNEU2M0YyQTc+"
        "L1U8NEY1NjUzM0M5OEI1Q0E0NEY2OUFFQUNEQTgwREJEMDgzREU2QjYxODQ4QUFCNDhCRTRGQUFBRDU5RjQ4QzdCNzgw"
        "NjMyNkYyODlBQUFBNjgyMTgwMEQzMjAxMERGRjlFPi9PRTxFQzI2MUQ4RTg0REY3MTJCOUU1MkM1MTdGMUM3RDIzOEQ2"
        "RjJGRjBCMUZBQjkyMTI3NjlBRkEwNDFCNjRDN0VEPi9VRTw0RUEwMUU2QjkyRTc5QzA0RDg3N0NDRkJFNTQxMzJFQTJG"
        "QkU2OEM1ODIxNUU3MjE0ODc1MjU5MTdGQkU0MTE3Pi9QZXJtczwwNThFMkQ0QUMzODIyQTVEOTA0NDQ2QUUwRTVEQkIz"
        "Qz4+Pj4+CnN0YXJ0eHJlZgoxMDQ4CiUlRU9GCg==");
}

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
