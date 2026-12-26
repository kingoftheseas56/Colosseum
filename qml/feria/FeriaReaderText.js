.pragma library

var script = `(() => {
    // Walk only this frame's rendered text, once, with a fixed work budget.
    // Do not parse, reload, modify or send the document anywhere.
    if (!document.body) return null;
    const selection = document.getSelection();
    const range = selection && !selection.isCollapsed && selection.rangeCount
        ? selection.getRangeAt(0) : null;
    const excluded = "script,style,noscript,template,nav,aside,footer,iframe,canvas,svg,video,audio,"
        + "form,input,select,textarea,button,dialog,[inert],[hidden],[aria-hidden=true],"
        + "[role=navigation],[role=menu],[role=toolbar],[role=dialog],[role=textbox]";
    const lines = [];
    let count = 0, length = 0, truncated = false;
    let mainText = 0, articleText = 0;
    function walk(node, region, block, depth) {
        if (++count > 50000 || length >= 300000) { truncated = true; return; }
        if (depth > 100 || (range && !range.intersectsNode(node))) return;
        if (node.nodeType === Node.TEXT_NODE) {
            let text = node.data;
            if (range) text = text.slice(node === range.startContainer ? range.startOffset : 0,
                                        node === range.endContainer ? range.endOffset : undefined);
            if (text.length > 300000) { text = text.slice(0, 300000); truncated = true; }
            text = text.replace(/\\s+/gu, " ");
            if (!text.trim() && (!lines.length || lines[lines.length - 1].block !== block)) return;
            const rect = document.createRange();
            rect.selectNodeContents(node);
            if (!rect.getClientRects().length) return;
            if (text.length > 300000 - length) {
                text = text.slice(0, 300000 - length);
                truncated = true;
            }
            length += text.length;
            if (region === 2) articleText += text.length;
            if (region >= 1) mainText += text.length;
            let line = lines[lines.length - 1];
            if (!line || line.block !== block) {
                line = { block, region, text: "" };
                lines.push(line);
            }
            line.text += text;
            return;
        }
        if (node.nodeType !== Node.ELEMENT_NODE || node.isContentEditable || node.matches(excluded)) return;
        const style = getComputedStyle(node);
        if (!range && style.position === "fixed" && node.matches("a,header")) return;
        if (style.display === "none" || style.visibility !== "visible" || +style.opacity === 0
                || style.contentVisibility === "hidden" || style.userSelect === "none"
                || style.webkitTextSecurity && style.webkitTextSecurity !== "none"
                || style.filter.includes("blur(")) return;
        if (style.display !== "contents") {
            const r = node.getBoundingClientRect();
            if ((r.height <= 1 || r.width <= 1) && (style.overflow === "hidden" || style.overflow === "clip")) return;
        }
        if (node.matches("article,[role=article]")) region = 2;
        else if (region === 0 && node.matches("main,[role=main]")) region = 1;
        if (style.display !== "inline" && style.display !== "contents") block = node;
        if (node.tagName === "BR" && lines.length) lines[lines.length - 1].text += "\\n";
        for (let child = node.firstChild; child && !truncated; child = child.nextSibling)
            walk(child, region, block, depth + 1);
    }
    walk(document.body, 0, document.body, 0);
    const threshold = range ? 0 : articleText >= 240 ? 2 : mainText >= 120 ? 1 : 0;
    const text = lines.filter(line => line.region >= threshold)
        .map(line => line.text.trim()).filter(Boolean).join("\\n\\n");
    return { text, selected: !!range, truncated };
})()`
