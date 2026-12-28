#include "comicreader/GuidedAnalyzer.h"

#include <onnxruntime_c_api.h>

#include <QFile>
#include <QFileInfo>
#include <QLibrary>
#include <QRegularExpression>
#include <QScopeGuard>
#include <QStringList>
#include <QThread>
#include <algorithm>
#include <array>
#include <cmath>
#include <numeric>
#include <queue>
#include <set>

namespace comicreader {
namespace {

using Box = std::array<double, 4>;   // left, top, right, bottom
double mid(const Box &b, int k) { return (b[k] + b[k + 2]) / 2; }
int nearest(double v) { return int(std::nearbyint(v)); }

double median(std::vector<double> v) {
    std::sort(v.begin(), v.end());
    const size_t n = v.size();
    return n % 2 ? v[n / 2] : (v[n / 2 - 1] + v[n / 2]) / 2;
}

// ---- pixels ------------------------------------------------------------------------------------

struct Plane {
    int w = 0, h = 0;
    std::vector<uchar> px;
    Plane() = default;
    Plane(int width, int height, uchar fill = 0) : w(width), h(height), px(size_t(width) * height, fill) {}
    uchar &at(int x, int y) { return px[size_t(y) * w + x]; }
    uchar at(int x, int y) const { return px[size_t(y) * w + x]; }
};

Plane grey(const QImage &rgb) {
    Plane p(rgb.width(), rgb.height());
    for (int y = 0; y < p.h; ++y) {
        const uchar *s = rgb.constScanLine(y);
        for (int x = 0; x < p.w; ++x, s += 3)
            p.at(x, y) = uchar(nearest(.299 * s[0] + .587 * s[1] + .114 * s[2]));
    }
    return p;
}

// How much of a panel has something drawn in it, 0 to 1. Looked at small, as if the page were 300 pixels
// tall, so tone and fine hatching blur away; then in cells of 6 by 6 such pixels.
double busyness(const Plane &im, const std::array<double, 4> &panel) {
    const int s = std::max(1, nearest(im.h / 300.)), cell = 6 * s;
    const int l = int(panel[0] * im.w) + 3 * s, r = int(panel[2] * im.w) - 3 * s;
    const int t = int(panel[1] * im.h) + 3 * s, b = int(panel[3] * im.h) - 3 * s;
    int cells = 0, drawn = 0;
    for (int top = t; top + cell <= b; top += cell) for (int left = l; left + cell <= r; left += cell) {
        double sum = 0, squares = 0;
        for (int v = 0; v < 6; ++v) for (int u = 0; u < 6; ++u) {
            int dot = 0;
            for (int y = 0; y < s; ++y) for (int x = 0; x < s; ++x) dot += im.at(left + u * s + x, top + v * s + y);
            const double mean = double(dot) / (s * s);
            sum += mean; squares += mean * mean;
        }
        ++cells;
        drawn += squares / 36 - sum * sum / 1296 > 22 * 22;
    }
    return cells ? double(drawn) / cells : 1;
}

Plane crop(const Plane &p, int l, int t, int r, int b) {
    Plane c(r - l, b - t);
    for (int y = t; y < b; ++y)
        std::copy_n(&p.px[size_t(y) * p.w + l], c.w, &c.px[size_t(y - t) * c.w]);
    return c;
}

// Smooth filters while shrinking, so thin gutters survive; Point samples between two pixels.
enum class Filter { Area, Smooth, Point };
struct Taps { int first; std::vector<float> weight; };
std::vector<Taps> taps(int from, int to, Filter f) {
    std::vector<Taps> out(to);
    const double scale = double(from) / to;
    for (int i = 0; i < to; ++i) {
        const double centre = (i + .5) * scale;
        const double reach = f == Filter::Area ? scale / 2 : f == Filter::Smooth ? std::max(1., scale) : 1;
        const int a = std::max(0, int(std::floor(centre - reach)));
        const int b = std::min(from, int(std::ceil(centre + reach)));
        double sum = 0;
        out[i].first = a;
        for (int k = a; k < b; ++k) {
            const double w = f == Filter::Area
                ? std::max(0., std::min(k + 1., centre + reach) - std::max(double(k), centre - reach))
                : std::max(0., 1 - std::abs(k + .5 - centre) / reach);
            out[i].weight.push_back(float(w));
            sum += w;
        }
        for (float &w : out[i].weight) w = float(w / sum);
    }
    return out;
}
// Interleaved channels in, interleaved floats out.
std::vector<float> resample(const uchar *src, int stride, int w, int h, int channels, int W, int H, Filter f) {
    const auto across = taps(w, W, f), down = taps(h, H, f);
    std::vector<float> rows(size_t(W) * h * channels), out(size_t(W) * H * channels, 0.f);
    for (int y = 0; y < h; ++y) {
        const uchar *s = src + qsizetype(y) * stride;
        float *d = &rows[size_t(y) * W * channels];
        for (int x = 0; x < W; ++x)
            for (int c = 0; c < channels; ++c) {
                float v = 0;
                for (size_t k = 0; k < across[x].weight.size(); ++k)
                    v += across[x].weight[k] * s[(across[x].first + k) * channels + c];
                *d++ = v;
            }
    }
    for (int y = 0; y < H; ++y) {
        float *d = &out[size_t(y) * W * channels];
        for (size_t k = 0; k < down[y].weight.size(); ++k) {
            const float *s = &rows[size_t(down[y].first + k) * W * channels], g = down[y].weight[k];
            for (int i = 0; i < W * channels; ++i) d[i] += g * s[i];
        }
    }
    return out;
}

struct Blob { int x = 0, y = 0, w = 0, h = 0, area = 0; };
struct Blobs {
    int w = 0, h = 0;
    std::vector<int> id;         // 0 is background
    std::vector<Blob> stat;      // index 0 unused
    int at(int x, int y) const { return id[size_t(y) * w + x]; }
};
Blobs blobs(const Plane &mask) {   // eight-connected
    Blobs out;
    out.w = mask.w; out.h = mask.h;
    out.id.assign(mask.px.size(), 0);
    out.stat.resize(1);
    std::vector<int> stack;
    for (int start = 0; start < int(mask.px.size()); ++start) {
        if (!mask.px[start] || out.id[start]) continue;
        const int label = int(out.stat.size());
        int l = mask.w, t = mask.h, r = 0, b = 0, n = 0;
        stack.assign(1, start);
        out.id[start] = label;
        while (!stack.empty()) {
            const int p = stack.back();
            stack.pop_back();
            const int x = p % mask.w, y = p / mask.w;
            l = std::min(l, x); r = std::max(r, x); t = std::min(t, y); b = std::max(b, y); ++n;
            for (int v = std::max(0, y - 1); v <= std::min(mask.h - 1, y + 1); ++v)
                for (int u = std::max(0, x - 1); u <= std::min(mask.w - 1, x + 1); ++u) {
                    const int q = v * mask.w + u;
                    if (mask.px[q] && !out.id[q]) { out.id[q] = label; stack.push_back(q); }
                }
        }
        out.stat.push_back({l, t, r - l + 1, b - t + 1, n});
    }
    return out;
}

// Grow (or, with `shrink`, wear away) a 0/1 mask by a disc, or by a square.
Plane spread(const Plane &m, int radius, bool shrink, bool square = false) {
    Plane out(m.w, m.h, shrink ? 1 : 0);
    const uchar hit = shrink ? 0 : 1;
    for (int dy = -radius; dy <= radius; ++dy) {
        const int dx = square || !radius ? radius : nearest(std::sqrt(double(radius * radius - dy * dy)));
        for (int y = std::max(0, -dy); y < std::min(m.h, m.h - dy); ++y) {
            // One pass per row: how far back was the last pixel that reaches this one?
            const uchar *s = &m.px[size_t(y + dy) * m.w];
            uchar *d = &out.px[size_t(y) * m.w];
            int last = -1000000;
            for (int x = 0; x < std::min(m.w, dx); ++x) if (s[x] == hit) last = x;
            for (int x = 0; x < m.w; ++x) {
                if (x + dx < m.w && s[x + dx] == hit) last = x + dx;
                if (x - last <= dx) d[x] = hit;
            }
        }
    }
    return out;
}

// Whether the shape inside `f` has six or more deep dents: the gaps between it and its convex hull. A tail,
// a neighbour or a cut edge makes up to five on an ordinary balloon.
bool spiked(const Plane &m, const Blob &f) {
    const int k = std::max(1, std::max(f.w, f.h) / 160), w = f.w / k, h = f.h / k;
    auto in = [&](int x, int y) { return m.at(f.x + x * k, f.y + y * k) != 0; };
    using P = std::array<double, 2>;
    std::vector<P> edge, hull; double area = 0;
    for (int y = 0; y < h; ++y) {
        int l = -1, r = -1;
        for (int x = 0; x < w; ++x) if (in(x, y)) { if (l < 0) l = x; r = x; ++area; }
        if (l >= 0) { edge.push_back({double(l), double(y)}); edge.push_back({double(r), double(y)}); }
    }
    std::sort(edge.begin(), edge.end());
    auto turn = [](const P &a, const P &b, const P &c) { return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]); };
    for (int side = 0; side < 2; ++side) {
        const size_t from = hull.size();
        for (const P &p : edge) {
            while (hull.size() >= from + 2 && turn(hull[hull.size() - 2], hull.back(), p) <= 0) hull.pop_back();
            hull.push_back(p);
        }
        hull.pop_back();
        std::reverse(edge.begin(), edge.end());
    }
    if (hull.size() < 3) return false;
    Plane gap(w, h); std::vector<double> depth(gap.px.size(), 0);
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) {
        if (in(x, y)) continue;
        double d = 1e9;
        for (size_t i = 0; i < hull.size() && d > 0; ++i) {
            const P &a = hull[i], &b = hull[(i + 1) % hull.size()];
            d = std::min(d, turn(a, b, {double(x), double(y)}) / std::hypot(b[0] - a[0], b[1] - a[1]));
        }
        if (d > .5) { gap.at(x, y) = 1; depth[size_t(y) * w + x] = d; }
    }
    const Blobs gaps = blobs(gap); std::vector<double> deepest(gaps.stat.size(), 0);
    for (size_t i = 0; i < depth.size(); ++i) deepest[gaps.id[i]] = std::max(deepest[gaps.id[i]], depth[i]);
    return std::count_if(deepest.begin(), deepest.end(), [&](double d) { return d > .035 * std::sqrt(area); }) >= 6;
}

double brightShare(const Plane &p) {
    return double(std::count_if(p.px.begin(), p.px.end(), [](uchar v) { return v; })) / std::max<size_t>(1, p.px.size());
}

// ---- lettering ---------------------------------------------------------------------------------

struct Item { int x, y, w, h; QString text; };
struct Row { int l, t, r, b; std::vector<Item> items; };
struct Peak { QString ch; float score; double x; };

bool joins(const Row &r, const Item &i) {
    return std::abs(i.y + i.h / 2. - (r.t + r.b) / 2.) < .55 * i.h;
}
std::vector<Row> rowsOf(const std::vector<Item> &words) {
    std::vector<Row> rows;
    for (const Item &i : words) {
        if (!rows.empty() && joins(rows.back(), i)) {
            Row &r = rows.back();
            r.t = std::min(r.t, i.y); r.r = std::max(r.r, i.x + i.w); r.b = std::max(r.b, i.y + i.h);
            r.items.push_back(i);
        } else rows.push_back({i.x, i.y, i.x + i.w, i.y + i.h, {i}});
    }
    return rows;
}

// Find the words of one block of lettering from the drawing itself: glyphs, then lines, then gaps.
std::vector<Item> findWords(const Plane &im, const Box &box) {
    const int x = nearest(box[0] * im.w), y = nearest(box[1] * im.h);
    const int u = nearest(box[2] * im.w), v = nearest(box[3] * im.h);
    const int l = std::max(0, x - 12), t = std::max(0, y - 12);
    Plane mask = crop(im, l, t, std::min(im.w, u + 12), std::min(im.h, v + 12));
    if (mask.px.empty()) return {};
    for (uchar &p : mask.px) p = p < 145;
    if (brightShare(mask) > .5) for (uchar &p : mask.px) p = !p;   // white lettering on black
    const Blobs cc = blobs(mask);
    struct G { double x, y, w, h; };
    std::vector<G> parts;
    auto inside = [&](const Blob &s) {
        return x - 2 < l + s.x + s.w / 2. && l + s.x + s.w / 2. < u + 2 && y - 2 < t + s.y + s.h / 2. && t + s.y + s.h / 2. < v + 2;
    };
    auto whole = [&](const Blob &s) { return s.x > 0 && s.y > 0 && s.x + s.w < mask.w && s.y + s.h < mask.h; };
    for (size_t i = 1; i < cc.stat.size(); ++i) {
        const Blob &s = cc.stat[i];
        if (whole(s) && s.area >= 5 && s.h >= 2 && inside(s) && s.h < 85 && s.w < std::max(80, 4 * s.h))
            parts.push_back({double(s.x + l), double(s.y + t), double(s.w), double(s.h)});
    }
    std::vector<double> heights;
    for (const G &g : parts) if (g.h >= 10 && g.w <= 4 * g.h && g.w >= 2) heights.push_back(g.h);
    if (heights.empty()) return {};
    const double em = median(heights);
    // Letters touching across two lines: cut them at the thinnest ink between the lines.
    for (size_t i = 1; i < cc.stat.size(); ++i) {
        const Blob &s = cc.stat[i];
        if (!(1.55 * em <= s.h && s.h <= 4.45 * em && .35 * em <= s.w && s.w <= 8 * em) || !whole(s) || !inside(s)) continue;
        std::vector<double> mass(s.h, 0);
        for (int b = 0; b < s.h; ++b)
            for (int a = 0; a < s.w; ++a) mass[b] += cc.at(s.x + a, s.y + b) == int(i);
        const int count = std::max(2, nearest(s.h / (1.06 * em)));
        std::vector<int> cuts{0};
        for (int j = 1; j < count; ++j) {
            const double nominal = double(s.h) * j / count;
            int cut = -1; double best = 0;
            for (int k = std::max(1, nearest(nominal - .19 * em)); k <= std::min(s.h - 1, nearest(nominal + .19 * em)); ++k) {
                const double c = mass[k - 1] + mass[k] + .4 * std::abs(k - nominal);
                if (cut < 0 || c < best) { cut = k; best = c; }
            }
            if (cut < 0 || std::min(mass[cut - 1], mass[cut]) > std::max(4., .38 * median(mass))) break;
            cuts.push_back(cut);
        }
        if (int(cuts.size()) != count) continue;
        cuts.push_back(s.h);
        for (int c = 0; c < count; ++c) {
            int first = -1, last = -1, total = 0;
            for (int a = 0; a < s.w; ++a) {
                int n = 0;
                for (int b = cuts[c]; b < cuts[c + 1]; ++b) n += cc.at(s.x + a, s.y + b) == int(i);
                total += n;
                if (n >= 2) { if (first < 0) first = a; last = a; }
            }
            if (first >= 0 && total >= .07 * em * em)
                parts.push_back({double(l + s.x + first), double(t + s.y + cuts[c]), double(last - first + 1), double(cuts[c + 1] - cuts[c])});
        }
    }
    std::stable_sort(parts.begin(), parts.end(), [](const G &a, const G &b) { return a.y + a.h / 2 < b.y + b.h / 2; });
    std::vector<std::vector<double>> lines;
    for (const G &g : parts) {
        if (g.h < .57 * em || g.h > 1.45 * em) continue;
        const double cy = g.y + g.h / 2;
        if (lines.empty() || cy - median(lines.back()) > .53 * em) lines.emplace_back();
        lines.back().push_back(cy);
    }
    std::vector<Item> found;
    for (const auto &line : lines) {
        const double cy = median(line);
        std::vector<Box> glyphs, spans;
        for (const G &g : parts)
            if (std::abs(g.y + g.h / 2 - cy) < .56 * em && g.h <= 1.45 * em && g.w <= 4 * em)
                glyphs.push_back({g.x, g.y, g.x + g.w, g.y + g.h});
        std::sort(glyphs.begin(), glyphs.end());
        for (const Box &g : glyphs) {
            if (spans.empty() || g[0] - spans.back()[2] >= .285 * em) { spans.push_back(g); continue; }
            Box &s = spans.back();
            s[1] = std::min(s[1], g[1]); s[2] = std::max(s[2], g[2]); s[3] = std::max(s[3], g[3]);
        }
        std::erase_if(spans, [&](const Box &s) { return s[3] - s[1] <= .6 * em; });
        if (spans.size() == 1 && std::abs(spans[0][0] + spans[0][2] - x - u) > .6 * (u - x)) continue;
        for (const Box &s : spans) found.push_back({int(s[0]), int(s[1]), int(s[2] - s[0]), int(s[3] - s[1]), {}});
    }
    return found;
}

int letters(const std::vector<Item> &words) {
    int n = 0;
    for (const Item &w : words) for (QChar c : w.text) n += c.isLetter();
    return n;
}
bool unread(const std::vector<Item> &words) {
    const auto blank = std::count_if(words.begin(), words.end(), [](const Item &w) { return w.text.isEmpty(); });
    return words.empty() || blank >= .4 * words.size();
}

// Give each drawn word its text. A lost or extra space is settled by where the ink is thin.
std::vector<Item> assign(const Plane &im, const Row &row, const std::vector<Peak> &ps) {
    std::vector<Item> blank = row.items;
    for (Item &i : blank) i.text.clear();
    QString text; double score = 0;
    std::vector<std::pair<int, QString>> parts;   // index of the first character, then the word
    for (size_t k = 0; k < ps.size(); ++k) {
        const bool space = ps[k].ch.trimmed().isEmpty();
        if (!space) {
            if (!k || ps[k - 1].ch.trimmed().isEmpty()) parts.push_back({int(k), {}});
            parts.back().second += ps[k].ch;
        }
        text += ps[k].ch; score += ps[k].score;
    }
    score /= std::max<size_t>(1, ps.size());
    const bool number = text.size() < 4 && !text.isEmpty() && std::all_of(text.begin(), text.end(), [](QChar c) { return c.isNumber(); });
    if (parts.empty() || score < .82 || number) return blank;
    if (parts.size() == blank.size()) {
        for (size_t k = 0; k < blank.size(); ++k) blank[k].text = parts[k].second;
        return blank;
    }
    if (parts.size() < blank.size() || score < .86) return blank;
    Plane ink = crop(im, row.l, row.t, std::min(im.w, row.r), std::min(im.h, row.b));
    for (uchar &p : ink.px) p = p < 150;
    if (brightShare(ink) > .5) for (uchar &p : ink.px) p = !p;
    std::vector<double> density(ink.w, 0);
    for (int y = 0; y < ink.h; ++y) for (int x = 0; x < ink.w; ++x) density[x] += double(ink.at(x, y)) / ink.h;
    std::vector<int> cuts{0};
    const int width = row.r - row.l, radius = std::max(3, int((row.b - row.t) * .5));
    for (size_t p = 1; p < parts.size(); ++p) {
        const double guess = ps[parts[p].first - 1].x * (width + 8) - 4;
        int cut = -1; double best = 0;
        for (int x = std::max(cuts.back() + 3, nearest(guess) - radius); x < std::min(width - 2, nearest(guess) + radius + 1); ++x) {
            const double c = density[x] + density[x - 1] + .13 * std::abs(x - guess) / radius;
            if (cut < 0 || c < best) { cut = x; best = c; }
        }
        if (cut < 0) return blank;
        cuts.push_back(cut);
    }
    cuts.push_back(ink.w);
    std::vector<Item> out;
    for (size_t p = 0; p < parts.size(); ++p) {
        int l = ink.w, t = ink.h, r = -1, b = -1, n = 0;
        for (int y = 0; y < ink.h; ++y) for (int x = cuts[p]; x < cuts[p + 1]; ++x) if (ink.at(x, y)) {
            l = std::min(l, x); r = std::max(r, x); t = std::min(t, y); b = std::max(b, y); ++n;
        }
        if (n < 3) return blank;
        out.push_back({row.l + l, row.t + t, r - l + 1, b - t + 1, parts[p].second});
    }
    return out;
}

// Lettering drawn over the art: keep only dark shapes wrapped in a white outline.
Plane outlined(const Plane &im, const Box &box, int &l, int &t) {
    l = std::max(0, nearest(box[0] * im.w) - 12); t = std::max(0, nearest(box[1] * im.h) - 12);
    const Plane c = crop(im, l, t, std::min(im.w, nearest(box[2] * im.w) + 12), std::min(im.h, nearest(box[3] * im.h) + 12));
    Plane dark = c, out(c.w, c.h, 255);
    for (uchar &p : dark.px) p = p < 145;
    const Blobs cc = blobs(dark);
    for (size_t i = 1; i < cc.stat.size(); ++i) {
        const Blob &s = cc.stat[i];
        if (s.h >= 85 || s.w >= 120 || s.area < 5 || !s.x || !s.y || s.x + s.w == c.w || s.y + s.h == c.h) continue;
        const int X = std::max(0, s.x - 4), Y = std::max(0, s.y - 4);
        Plane m(std::min(c.w, s.x + s.w + 4) - X, std::min(c.h, s.y + s.h + 4) - Y);
        for (int y = 0; y < m.h; ++y) for (int x = 0; x < m.w; ++x) m.at(x, y) = cc.at(X + x, Y + y) == int(i);
        const Plane near_ = spread(m, 1, false, true), far_ = spread(near_, 1, false, true);
        int ring = 0, white = 0;
        for (int y = 0; y < m.h; ++y) for (int x = 0; x < m.w; ++x)
            if (far_.at(x, y) && !near_.at(x, y)) { ++ring; white += c.at(X + x, Y + y) > 190; }
        if (!ring || white <= .8 * ring) continue;
        for (int y = 0; y < m.h; ++y) for (int x = 0; x < m.w; ++x)
            if (near_.at(x, y)) out.at(X + x, Y + y) = c.at(X + x, Y + y);
    }
    return out;
}

// ---- reading order -----------------------------------------------------------------------------
// The rules below are for manga, right to left. A western page is put in order by its mirror image.

std::vector<Box> mirrored(std::vector<Box> a) {
    for (Box &b : a) b = {1 - b[2], b[1], 1 - b[0], b[3]};
    return a;
}
Plane mirrored(Plane im) {
    for (int y = 0; y < im.h; ++y) std::reverse(im.px.begin() + size_t(y) * im.w, im.px.begin() + size_t(y + 1) * im.w);
    return im;
}

// Whether `a` sits over `b`, one below the other, even where their edges overlap or `a` lies on the top of a
// much bigger `b`.
bool above(const Box &a, const Box &b) {
    return a[1] < b[1] && a[3] - b[1] < std::max(.5 * std::min(a[3] - a[1], b[3] - b[1]), .2 * (b[3] - b[1]))
        && std::min(a[2], b[2]) - std::max(a[0], b[0]) > .25 * std::min(a[2] - a[0], b[2] - b[0]);
}

// Panels: cut along whole gutters, right side first; a tangle starts from its top right corner, but a strip
// laid over the seam between two panels comes before the lower one. A wide picture that parts at the fold is
// two pages, one after the other; any other is one page.
std::vector<Box> orderPanels(std::vector<Box> a, bool wide = false) {
    if (a.size() < 2) return a;
    for (int pass = wide ? 0 : 1; pass < 3; ++pass) {
        const int d = pass == 1;
        auto s = a;
        std::stable_sort(s.begin(), s.end(), [d](const Box &p, const Box &q) { return p[d] < q[d]; });
        double gap = -1e9, reach = s[0][d + 2]; size_t at = 0;
        for (size_t j = 1; j < s.size(); ++j) {
            if (s[j][d] - reach >= gap && (pass || std::abs((s[j][d] + reach) / 2 - .5) < .06)) { gap = s[j][d] - reach; at = j; }
            reach = std::max(reach, s[j][d + 2]);
        }
        if (gap < -.018) continue;
        auto low = orderPanels({s.begin(), s.begin() + at}), high = orderPanels({s.begin() + at, s.end()});
        if (!d) std::swap(low, high);
        low.insert(low.end(), high.begin(), high.end());
        return low;
    }
    double top = 1e9;
    for (const Box &b : a) top = std::min(top, b[1]);
    int first = -1;
    for (int i = 0; i < int(a.size()); ++i)
        if (a[i][1] < top + .085 && std::none_of(a.begin(), a.end(), [&](const Box &b) { return above(b, a[i]); }) && (first < 0 || a[i][2] > a[first][2])) first = i;
    const Box lead = a[first];
    a.erase(a.begin() + first);
    a = orderPanels(a);
    a.insert(a.begin(), lead);
    return a;
}

// Speech across the whole page, by white gutters first and joined balloons second.
class Router {
public:
    Router(const Plane &im, const std::vector<Box> &boxes, const std::vector<Box> &balloons, std::vector<int> panels, bool western)
        : m_boxes(boxes), m_panel(std::move(panels)), m_western(western) {
        W = 720; H = nearest(720. * im.h / im.w);
        const auto small = resample(im.px.data(), im.w, im.w, im.h, 1, W, H, Filter::Area);
        m_white = Plane(W, H);
        for (size_t i = 0; i < small.size(); ++i) m_white.px[i] = nearest(small[i]) > 218;
        const Blobs cc = blobs(spread(m_white, 1, true, true));
        for (const Box &t : boxes) {
            const Box *best = &t; double cost = 1e9;
            for (const Box &b : balloons) {
                if (mid(t, 0) < b[0] || mid(t, 0) > b[2] || mid(t, 1) < b[1] || mid(t, 1) > b[3]) continue;
                double c = 0;
                for (int k = 0; k < 4; ++k) c += std::abs(t[k] - b[k]);
                if (c < cost) { cost = c; best = &b; }
            }
            m_bubbles.push_back(*best);
            m_held.push_back(best != &t);
            // A closed white inside is a second cue for joined speech balloons.
            std::vector<int> count(cc.stat.size(), 0);
            int l = nearest(t[0] * W), y = nearest(t[1] * H), r = nearest(t[2] * W), b = nearest(t[3] * H);
            for (int v = y; v < b; ++v) for (int u = l; u < r; ++u) ++count[cc.at(u, v)];
            int j = 0;
            for (size_t k = 1; k < count.size(); ++k) if (!j || count[k] > count[j]) j = int(k);
            m_fill.push_back(j && count[j] > .12 * (r - l) * (b - y) && cc.stat[j].area < W * H * .14 ? j : -1);
        }
    }
    std::vector<int> route() const {
        std::vector<int> ids(m_boxes.size());
        std::iota(ids.begin(), ids.end(), 0);
        return divide(ids, {0, 0, W, H});
    }
private:
    std::vector<int> divide(const std::vector<int> &ids, std::array<int, 4> rect) const {
        if (ids.size() < 2) return ids;
        const bool page = rect == std::array{0, 0, W, H} && W > H;
        for (int axis : page ? std::array{0, 1} : std::array{1, 0}) {
            const int size = axis ? H : W, start = rect[axis], length = rect[axis + 2] - start;
            const int other = rect[3 - axis] - rect[1 - axis];
            int widest = 0, cut = 0; std::vector<int> before;
            for (int a = -1, k = 0; k <= length; ++k) {
                int lit = 0;
                if (k < length) for (int o = 0; o < other; ++o)
                    lit += axis ? m_white.at(rect[0] + o, start + k) : m_white.at(start + k, rect[1] + o);
                const bool open = k < length && lit > .98 * other;
                if (open && a < 0) a = k;
                if (open || a < 0) continue;
                const int from = a, middle = start + (from + k) / 2; const double q = double(middle) / size;
                a = -1;
                if (k - from < 4 || k - from < widest) continue;
                if (std::any_of(ids.begin(), ids.end(), [&](int j) { return m_boxes[j][axis] + .006 < q && q < m_boxes[j][axis + 2] - .006; })) continue;
                std::vector<int> low;
                for (int j : ids) if (mid(m_boxes[j], axis) < q) low.push_back(j);
                if (low.empty() || low.size() == ids.size()) continue;
                widest = k - from; cut = middle; before = low;
            }
            if (!widest) continue;
            std::vector<int> after;
            for (int j : ids) if (std::find(before.begin(), before.end(), j) == before.end()) after.push_back(j);
            auto left = rect, right = rect;
            left[axis + 2] = right[axis] = cut;
            auto first = divide(before, left), second = divide(after, right);
            if (!axis) std::swap(first, second);
            first.insert(first.end(), second.begin(), second.end());
            return first;
        }
        return within(ids);
    }
    std::vector<int> within(const std::vector<int> &ids) const {
        std::vector<std::set<int>> groups;
        for (int j : ids) groups.push_back({j});
        auto holder = [&](int j) { return std::find_if(groups.begin(), groups.end(), [j](const auto &g) { return g.count(j); }); };
        for (int a : ids) for (int b : ids) {
            if (b <= a) continue;
            const Box &A = m_bubbles[a], &B = m_bubbles[b];
            const double gx = std::max(A[0], B[0]) - std::min(A[2], B[2]), gy = std::max(A[1], B[1]) - std::min(A[3], B[3]);
            const bool same = m_fill[a] >= 0 && m_fill[a] == m_fill[b];
            // A title beside a balloon is not part of it, nor is a balloon that brushes one in another panel.
            if (!same && !(m_held[a] && m_held[b] && m_panel[a] == m_panel[b])) continue;
            if (std::max(gx, gy) > (same ? .022 : .007) || (!same && std::min(gx, gy) > -.025)) continue;
            auto ga = holder(a), gb = holder(b);
            if (ga != gb) { ga->insert(gb->begin(), gb->end()); groups.erase(gb); }
        }
        auto top = [&](const std::set<int> &g) { double y = 1e9; for (int j : g) y = std::min(y, m_boxes[j][1]); return y; };
        auto right = [&](const std::set<int> &g) { double x = -1; for (int j : g) x = std::max(x, m_boxes[j][2]); return x; };
        // In a western panel, of two balloons one above the other the higher speaks first.
        auto waits = [&](int j, int k) { return m_western && m_panel[j] == m_panel[k] && above(m_boxes[k], m_boxes[j]); };
        auto lead = [&](const std::set<int> &g) { return *std::min_element(g.begin(), g.end(), [&](int j, int k) { return m_boxes[j][1] < m_boxes[k][1]; }); };
        std::vector<int> answer;
        while (!groups.empty()) {
            double y = 1e9;
            for (const auto &g : groups) y = std::min(y, top(g));
            size_t pick = groups.size();
            for (size_t i = 0; i < groups.size(); ++i)
                if (top(groups[i]) <= y + .068 && std::none_of(groups.begin(), groups.end(), [&](const auto &o) { return waits(lead(groups[i]), lead(o)); }) && (pick == groups.size() || right(groups[i]) > right(groups[pick]))) pick = i;
            auto g = groups[pick];
            groups.erase(groups.begin() + pick);
            while (!g.empty()) {
                const double line = top(g); int next = -1;
                for (int j : g) if (m_boxes[j][1] < line + .055 && std::none_of(g.begin(), g.end(), [&](int k) { return waits(j, k); }) && (next < 0 || mid(m_boxes[j], 0) > mid(m_boxes[next], 0))) next = j;
                answer.push_back(next);
                g.erase(next);
            }
        }
        return answer;
    }
    int W, H;
    Plane m_white;
    const std::vector<Box> &m_boxes;
    std::vector<Box> m_bubbles;
    std::vector<int> m_fill;
    std::vector<bool> m_held;
    std::vector<int> m_panel;
    bool m_western;
};

// "I WAS..." is finished by the balloon that opens "...HERE", even when another lies between them.
void joinTrailing(std::vector<int> &seq, const std::vector<Box> &regions, const QStringList &text) {
    static const QRegularExpression ends("\\.{2,}$"), resumes("^\\.{2,}\\s*[A-Za-z]");
    for (int j = 0; j + 1 < int(seq.size()); ++j) {
        const int g = seq[j];
        if (!text[g].trimmed().contains(ends) || text[seq[j + 1]].trimmed().startsWith("..")) continue;
        const Box &a = regions[g];
        for (int k = j + 2; k < std::min(int(seq.size()), j + 6); ++k) {
            const Box &b = regions[seq[k]];
            const double drop = b[1] - a[3];
            if (!text[seq[k]].trimmed().contains(resumes) || drop <= -.03 || drop >= .27 || std::abs(b[0] + b[2] - a[0] - a[2]) >= .18) continue;
            std::rotate(seq.begin() + j + 1, seq.begin() + k, seq.begin() + k + 1);
            break;
        }
    }
}

double belongs(const Box &p, const Box &r) {
    const double overlap = std::max(0., std::min(p[2], r[2]) - std::max(p[0], r[0])) * std::max(0., std::min(p[3], r[3]) - std::max(p[1], r[1]));
    return overlap / ((r[2] - r[0]) * (r[3] - r[1])) - .05 * (std::pow(p[0] + p[2] - r[0] - r[2], 2) + std::pow(p[1] + p[3] - r[1] - r[3], 2));
}
// How much of `inner` lies in `outer`.
double inside(const Box &inner, const Box &outer) {
    return std::max(0., std::min(inner[2], outer[2]) - std::max(inner[0], outer[0])) * std::max(0., std::min(inner[3], outer[3]) - std::max(inner[1], outer[1]))
        / ((inner[2] - inner[0]) * (inner[3] - inner[1]));
}
// A whole row can be marked as one more panel over the panels in it: it is those panels.
void dropRows(std::vector<Box> &panels) {
    for (size_t k = 0; k < panels.size();) {
        int within = 0; double covered = 0;
        for (size_t j = 0; j < panels.size(); ++j) if (j != k && inside(panels[j], panels[k]) > .9) { ++within; covered += inside(panels[k], panels[j]); }
        if (within > 1 && covered > .85) panels.erase(panels.begin() + k); else ++k;
    }
}
int bestPanel(const std::vector<Box> &panels, const Box &region) {
    int best = 0;
    for (int p = 1; p < int(panels.size()); ++p) if (belongs(panels[p], region) > belongs(panels[best], region)) best = p;
    return best;
}

// Side-by-side speech inside one panel reads right to left; a vertical run stays together.
void settleRows(std::vector<int> &ids, const std::vector<Box> &regs) {
    auto stacked = [](const Box &a, const Box &b) {
        return std::min(a[2], b[2]) - std::max(a[0], b[0]) > .5 * std::min(a[2] - a[0], b[2] - b[0]) && std::max(a[1], b[1]) - std::min(a[3], b[3]) < .03;
    };
    for (int end = int(ids.size()) - 1; end > 0; --end)
        for (int k = 0; k < end; ++k) {
            const Box &a = regs[ids[k]], &b = regs[ids[k + 1]];
            if (a[2] > b[0]) continue;
            if (std::min(a[3], b[3]) - std::max(a[1], b[1]) < .7 * std::min(a[3] - a[1], b[3] - b[1])) continue;
            if (std::abs(mid(a, 1) - mid(b, 1)) > .35 * std::max(a[3] - a[1], b[3] - b[1])) continue;
            if (k && stacked(regs[ids[k - 1]], a)) continue;
            if (k + 2 < int(ids.size()) && stacked(b, regs[ids[k + 2]])) continue;
            std::swap(ids[k], ids[k + 1]);
        }
}

// ---- bubbles -----------------------------------------------------------------------------------

// A caption box on coloured or dark paper: the colour of its lettering. `on` is false for white paper.
struct Tint { bool on = false; QRgb ink = qRgb(0, 0, 0); };

// The flat colour most of a box is: its lightness, and how much of the box it covers.
std::pair<int, double> groundOf(const Plane &im, const Box &r) {
    std::array<int, 256> seen{}; int n = 0;
    for (int y = int(r[1] * im.h); y < int(r[3] * im.h); ++y) for (int x = int(r[0] * im.w); x < int(r[2] * im.w); ++x) { ++seen[im.at(x, y)]; ++n; }
    int best = 0, most = 0;
    for (int v = 0; v < 256; ++v) {
        const int around = std::accumulate(seen.begin() + std::max(0, v - 10), seen.begin() + std::min(256, v + 11), 0);
        if (around > most) { most = around; best = v; }
    }
    return {best, n ? double(most) / n : 0};
}

// Redraw such boxes in `print` as black on white, the way every rule below expects lettering.
std::vector<Tint> whiten(const QImage &rgb, const Plane &im, const std::vector<Box> &regions, const std::vector<Box> &balloons, Plane &print) {
    std::vector<Tint> tints(regions.size());
    for (size_t g = 0; g < regions.size(); ++g) {
        const Box &r = regions[g], *box = nullptr;
        for (const Box &b : balloons)
            if (mid(r, 0) > b[0] && mid(r, 0) < b[2] && mid(r, 1) > b[1] && mid(r, 1) < b[3]
                && (!box || (b[2] - b[0]) * (b[3] - b[1]) < ((*box)[2] - (*box)[0]) * ((*box)[3] - (*box)[1]))) box = &b;
        if (!box) continue;
        std::array<int, 256> seen{}; int n = 0;
        const int l = int(r[0] * im.w), t = int(r[1] * im.h), x1 = int(r[2] * im.w), y1 = int(r[3] * im.h);
        for (int y = t; y < y1; ++y) for (int x = l; x < x1; ++x) { ++seen[im.at(x, y)]; ++n; }
        auto count = [&](int from, int to) { return std::accumulate(seen.begin() + std::clamp(from, 0, 256), seen.begin() + std::clamp(to, 0, 256), 0); };
        int paper = 0;
        for (int v = 1; v < 256; ++v) if (count(v - 10, v + 11) > count(paper - 10, paper + 11)) paper = v;
        if (paper > 215 || count(paper - 10, paper + 11) < .4 * n) continue;   // white already, or not one flat colour
        const bool dark = count(0, paper - 45) >= count(paper + 46, 256);
        int ink = dark ? 0 : 255;
        for (int sum = 0; ink >= 0 && ink < 256 && (sum += seen[ink]) < .03 * n;) ink += dark ? 1 : -1;
        if ((dark ? paper - ink : ink - paper) < 60) continue;
        tints[g].on = true;
        std::array<double, 3> sum{}; int inked = 0;
        for (int y = t; y < y1; ++y) for (int x = l; x < x1; ++x) if (dark ? im.at(x, y) <= ink : im.at(x, y) >= ink) {
            for (int c = 0; c < 3; ++c) sum[c] += rgb.constScanLine(y)[3 * x + c];
            ++inked;
        }
        tints[g].ink = qRgb(nearest(sum[0] / inked), nearest(sum[1] / inked), nearest(sum[2] / inked));
        const int pad = nearest(.003 * im.h);
        for (int y = std::max(0, int((*box)[1] * im.h) - pad); y < std::min(im.h, int((*box)[3] * im.h) + pad); ++y)
            for (int x = std::max(0, int((*box)[0] * im.w) - pad); x < std::min(im.w, int((*box)[2] * im.w) + pad); ++x)
                print.at(x, y) = uchar(std::clamp(nearest(255. * (im.at(x, y) - ink) / (paper - ink)), 0, 255));
    }
    return tints;
}

// The page's closed white shapes, shared by every bubble on it.
struct Paper { double k, u; Blobs cc; };
Paper paperOf(const Plane &im, const std::vector<Item> &spoken) {
    Paper p;
    p.k = im.h / 900.; p.u = p.k / 2.333;
    Plane white = im;
    for (uchar &v : white.px) v = v > 200;
    // A word as wide as its balloon would split the white in two, so words count as paper.
    for (const Item &w : spoken)
        for (int y = std::max(0, w.y + 1); y < std::min(im.h, w.y + w.h - 1); ++y)
            for (int x = std::max(0, w.x + 1); x < std::min(im.w, w.x + w.w - 1); ++x) white.at(x, y) = 1;
    // Wear the white back a little so it cannot leak through pinholes in the drawn outline.
    p.cc = blobs(spread(white, nearest(2 * p.u), true));
    return p;
}

using Edges = std::array<int, 4>;
Edges edgesOf(const Plane &im, const Box &b) { return {int(b[0] * im.w), int(b[1] * im.h), int(b[2] * im.w), int(b[3] * im.h)}; }
double away(const Edges &a, double x, double y) {
    return std::hypot(std::max({a[0] - x, x - a[2], 0.}), std::max({a[1] - y, y - a[3], 0.}));
}

// The closed white shape a block of lettering sits in. `mates` are the other blocks inside the same shape.
struct Inside { bool balloon = false; int c = 0; Blob s{}; std::vector<int> mates; };
Inside insideOf(const Plane &im, const Paper &page, const std::vector<Box> &regs, int r) {
    const double u = page.u;
    auto tally = [&](const Edges &q) {
        std::vector<int> n(page.cc.stat.size(), 0);
        for (int y = q[1]; y < q[3]; ++y) for (int x = q[0]; x < q[2]; ++x) ++n[page.cc.at(x, y)];
        n[0] = 0;
        return n;
    };
    const Edges e = edgesOf(im, regs[r]);
    const auto count = tally(e);
    Inside in;
    in.c = int(std::max_element(count.begin(), count.end()) - count.begin());
    if (!in.c) return in;
    in.s = page.cc.stat[in.c];
    for (int q = 0; q < int(regs.size()); ++q) if (q != r && tally(edgesOf(im, regs[q]))[in.c] > 200) in.mates.push_back(q);
    auto fits = [&](const Edges &a, double area) {
        const int w = a[2] - a[0], h = a[3] - a[1]; const double side = std::max(w, h); const Blob &s = in.s;
        if (count[in.c] > .2 * (e[2] - e[0]) * (e[3] - e[1]) && s.area < 5.5 * area && s.w < 3.2 * w + 40 * u && s.h < 3.2 * h + 40 * u) return true;
        // A short line in a tall balloon: insist on a solid shape, not a gutter.
        return count[in.c] > .4 * (e[2] - e[0]) * (e[3] - e[1]) && s.area < 4.5 * side * side && std::max(s.w, s.h) < 3.6 * side + 40 * u && s.area > .55 * s.w * s.h;
    };
    in.balloon = fits(e, double(e[2] - e[0]) * (e[3] - e[1]));
    if (!in.balloon && !in.mates.empty() && in.s.area < .14 * im.w * im.h) {   // joined balloons are as big as all their lettering
        Edges all = e; double area = double(e[2] - e[0]) * (e[3] - e[1]);
        for (int q : in.mates) {
            const Edges o = edgesOf(im, regs[q]);
            all = {std::min(all[0], o[0]), std::min(all[1], o[1]), std::max(all[2], o[2]), std::max(all[3], o[3])};
            area += double(o[2] - o[0]) * (o[3] - o[1]);
        }
        in.balloon = fits(all, area);
    }
    return in;
}

// Everything drawn inside a balloon is lettering. Give back what the word finder passed over: trailing dots
// go to their word, the rest become words of their own. `em` is the usual height of a word here.
void gatherStrays(const Plane &im, const Paper &page, const Inside &in, const std::vector<Box> &regs, int r, double em, std::vector<Item> &words) {
    const Edges e = edgesOf(im, regs[r]);
    const int g = nearest(.8 * em), pad = nearest(2 * page.u);
    const int l = std::max(0, e[0] - g), t = std::max(0, e[1] - g);
    Plane ink = crop(im, l, t, std::min(im.w, e[2] + g), std::min(im.h, e[3] + g));
    for (uchar &p : ink.px) p = p < 145;
    for (const Item &w : words)
        for (int y = std::max(0, w.y - pad - t); y < std::min(ink.h, w.y + w.h + pad - t); ++y)
            for (int x = std::max(0, w.x - pad - l); x < std::min(ink.w, w.x + w.w + pad - l); ++x) ink.at(x, y) = 0;
    const Blobs cc = blobs(ink);
    std::vector<Item> loose;
    for (size_t i = 1; i < cc.stat.size(); ++i) {
        const Blob &s = cc.stat[i];
        const int x = l + s.x + s.w / 2, y = t + s.y + s.h / 2;
        // In the middle of the lettering a big mark is still lettering; around it only letter-sized ones are.
        const bool amid = l + s.x > e[0] - .3 * em && t + s.y > e[1] - .3 * em && l + s.x + s.w < e[2] + .3 * em && t + s.y + s.h < e[3] + .3 * em;
        if (s.area < 3 || s.h > (amid ? 7 : 1.7) * em || s.w > (amid ? 9 : 5) * em || !s.x || !s.y || s.x + s.w == ink.w || s.y + s.h == ink.h) continue;
        if (std::any_of(in.mates.begin(), in.mates.end(), [&](int q) { return away(edgesOf(im, regs[q]), x, y) < away(e, x, y); })) continue;
        // Inside means the balloon's own white lies on every side.
        auto white = [&](int dx, int dy) {
            for (int k = 1; k < (dx ? 10 : 4) * em; ++k) {
                const int a = x + k * dx, b = y + k * dy;
                if (a < 0 || b < 0 || a >= im.w || b >= im.h) return false;
                if (page.cc.at(a, b) == in.c) return true;
            }
            return false;
        };
        if (white(1, 0) + white(-1, 0) + white(0, 1) + white(0, -1) >= (amid ? 3 : 4)) loose.push_back({l + s.x, t + s.y, s.w, s.h, s.h < .45 * em && s.w < .6 * em ? "." : QString()});
    }
    auto join = [](Item &a, const Item &b) {
        const int right = std::max(a.x + a.w, b.x + b.w), bottom = std::max(a.y + a.h, b.y + b.h);
        a.x = std::min(a.x, b.x); a.y = std::min(a.y, b.y); a.w = right - a.x; a.h = bottom - a.y;
    };
    auto middle = [](const Item &i) { return i.y + i.h / 2.; };
    auto gap = [](const Item &a, const Item &b) { return std::max(a.x, b.x) - std::min(a.x + a.w, b.x + b.w); };
    std::vector<int> before(words.size(), 0), after(words.size(), 0);
    for (bool moved = true; moved;) {
        moved = false;
        for (size_t k = 0; k < loose.size() && !moved; ++k) for (size_t i = 0; i < words.size(); ++i) {
            const Item &d = loose[k]; Item &w = words[i];
            if (middle(d) < w.y - .25 * em || middle(d) > w.y + w.h + .25 * em || gap(d, w) > .5 * em) continue;
            if (d.text == ".") ++(d.x > w.x + w.w / 2 ? after : before)[i];
            join(w, d); loose.erase(loose.begin() + k); moved = true;
            break;
        }
    }
    for (size_t i = 0; i < words.size(); ++i) {
        if (words[i].text.isEmpty()) continue;
        if (before[i] > 1 && !words[i].text.startsWith("..")) words[i].text.prepend("...");
        if (after[i] > 1 && !words[i].text.endsWith("..")) words[i].text.append("...");
    }
    std::sort(loose.begin(), loose.end(), [](const Item &a, const Item &b) { return a.x < b.x; });
    std::vector<Item> fresh;
    for (const Item &d : loose) {
        auto it = std::find_if(fresh.begin(), fresh.end(), [&](const Item &f) { return std::abs(middle(f) - middle(d)) < .5 * em && gap(f, d) < .7 * em; });
        if (it == fresh.end()) { fresh.push_back(d); continue; }
        it->text = d.text.isEmpty() || it->text.isEmpty() ? QString() : it->text + d.text;
        join(*it, d);
    }
    for (const Item &f : fresh)
        words.insert(std::find_if(words.begin(), words.end(), [&](const Item &w) {
            return middle(w) > middle(f) + .5 * em || (std::abs(middle(w) - middle(f)) <= .5 * em && w.x > f.x); }), f);
}

// Joined balloons part at their necks: each block of lettering floods outward, widest places first.
void partAtNecks(Plane &m, int X, int Y, const Edges &mine, const std::vector<Edges> &others) {
    std::vector<int> depth(m.px.size(), 0), label(m.px.size(), 0);
    auto at = [&](int x, int y) { return x < 0 || y < 0 || x >= m.w || y >= m.h ? 0 : depth[size_t(y) * m.w + x]; };
    for (int y = 0; y < m.h; ++y) for (int x = 0; x < m.w; ++x) if (m.at(x, y))
        depth[size_t(y) * m.w + x] = std::min({at(x - 1, y) + 3, at(x, y - 1) + 3, at(x - 1, y - 1) + 4, at(x + 1, y - 1) + 4});
    for (int y = m.h - 1; y >= 0; --y) for (int x = m.w - 1; x >= 0; --x) if (m.at(x, y)) {
        int &d = depth[size_t(y) * m.w + x];
        d = std::min({d, at(x + 1, y) + 3, at(x, y + 1) + 3, at(x + 1, y + 1) + 4, at(x - 1, y + 1) + 4});
    }
    std::priority_queue<std::pair<int, int>> next;
    auto claim = [&](int x, int y, int who) {
        if (x < 0 || y < 0 || x >= m.w || y >= m.h) return;
        const int p = y * m.w + x;
        if (label[p] || !m.px[p]) return;
        label[p] = who; next.push({depth[p], p});
    };
    auto seed = [&](const Edges &e, int who) { for (int y = e[1]; y < e[3]; ++y) for (int x = e[0]; x < e[2]; ++x) claim(x - X, y - Y, who); };
    seed(mine, 1);
    for (const Edges &o : others) seed(o, 2);
    while (!next.empty()) {
        const int p = next.top().second, x = p % m.w, y = p / m.w; next.pop();
        claim(x - 1, y, label[p]); claim(x + 1, y, label[p]); claim(x, y - 1, label[p]); claim(x, y + 1, label[p]);
    }
    for (size_t p = 0; p < m.px.size(); ++p) m.px[p] = label[p] == 1;
}

// The biggest piece, filled: whatever the outside cannot reach is inside.
void solidify(Plane &m) {
    const Blobs pieces = blobs(m);
    int main = 0;
    for (size_t i = 1; i < pieces.stat.size(); ++i) if (!main || pieces.stat[i].area > pieces.stat[main].area) main = int(i);
    Plane out(m.w, m.h); std::vector<int> stack;
    auto visit = [&](int x, int y) {
        if (x < 0 || y < 0 || x >= m.w || y >= m.h || out.at(x, y) || pieces.at(x, y) == main) return;
        out.at(x, y) = 1; stack.push_back(y * m.w + x);
    };
    for (int x = 0; x < m.w; ++x) { visit(x, 0); visit(x, m.h - 1); }
    for (int y = 0; y < m.h; ++y) { visit(0, y); visit(m.w - 1, y); }
    while (!stack.empty()) {
        const int p = stack.back(); stack.pop_back();
        visit(p % m.w - 1, p / m.w); visit(p % m.w + 1, p / m.w); visit(p % m.w, p / m.w - 1); visit(p % m.w, p / m.w + 1);
    }
    for (size_t i = 0; i < m.px.size(); ++i) m.px[i] = !out.px[i];
}

GuidedCut cutOut(const QImage &rgb, const Plane &im, const Paper &page, const Inside &in, const std::vector<Box> &regs, int r, const std::vector<Item> &words, const Tint &tint) {
    const int W = im.w, H = im.h; const double u = page.u;
    const Edges mine = edgesOf(im, regs[r]);
    const auto [l, t, x, b] = mine;
    const bool balloon = in.balloon;
    const Blob s = in.s;
    const int grow = nearest((balloon ? 6 : 4) * u), edge = grow + 4;
    // Work in a window around the shape: the balloon, or the lettering itself.
    int X = l, Y = t, R = x, B = b;
    if (balloon) { X = std::min(X, s.x); Y = std::min(Y, s.y); R = std::max(R, s.x + s.w); B = std::max(B, s.y + s.h); }
    for (const Item &w : words) { X = std::min(X, w.x - 4); Y = std::min(Y, w.y - 4); R = std::max(R, w.x + w.w + 4); B = std::max(B, w.y + w.h + 4); }
    X = std::max(0, X - edge); Y = std::max(0, Y - edge); R = std::min(W, R + edge); B = std::min(H, B + edge);
    Plane m(R - X, B - Y);
    if (balloon) {
        for (int y = 0; y < m.h; ++y) for (int q = 0; q < m.w; ++q) m.at(q, y) = page.cc.at(X + q, Y + y) == in.c;
        if (!in.mates.empty()) {
            solidify(m);
            std::vector<Edges> others;
            for (int q : in.mates) others.push_back(edgesOf(im, regs[q]));
            partAtNecks(m, X, Y, mine, others);
        }
        for (const Item &w : words)   // lettering that touches the outline must not be nibbled away
            for (int y = std::max(0, w.y - Y); y < std::min(m.h, w.y + w.h - Y); ++y)
                for (int q = std::max(0, w.x - X); q < std::min(m.w, w.x + w.w - X); ++q) m.at(q, y) = 1;
        solidify(m);
    } else {
        // No balloon: lettering over the art lifts by itself, wrapped in its own white outline.
        int L, T, kept = 0; const Plane only = outlined(im, regs[r], L, T);
        for (const Item &w : words)
            for (int y = std::max(T, w.y - 4); y < std::min(T + only.h, w.y + w.h + 4); ++y)
                for (int q = std::max(L, w.x - 4); q < std::min(L + only.w, w.x + w.w + 4); ++q)
                    if (only.at(q - L, y - T) < 145 && q >= X && q < R && y >= Y && y < B && !m.at(q - X, y - Y)) { m.at(q - X, y - Y) = 1; ++kept; }
        if (kept < 60) return {};
    }
    m = spread(m, grow, false);
    Blob f{m.w, m.h, 0, 0, 0};
    int right = 0, bottom = 0;
    for (int y = 0; y < m.h; ++y) for (int q = 0; q < m.w; ++q) if (m.at(q, y)) { f.x = std::min(f.x, q); f.y = std::min(f.y, y); right = std::max(right, q + 1); bottom = std::max(bottom, y + 1); }
    f.w = right - f.x; f.h = bottom - f.y;
    const int ox = X + f.x, oy = Y + f.y;
    // Soften the cut edge.
    const float g[] = {.0702f, .2396f, .3804f, .2396f, .0702f};
    auto soft = [&](int q, int y) {
        float v = 0;
        for (int dy = -2; dy <= 2; ++dy) for (int dx = -2; dx <= 2; ++dx)
            v += g[dx + 2] * g[dy + 2] * m.at(f.x + std::clamp(q + dx, 0, f.w - 1), f.y + std::clamp(y + dy, 0, f.h - 1));
        return std::min(1.f, v);
    };
    GuidedCut cut;
    cut.ragged = balloon && spiked(m, f);
    cut.bubble = balloon;
    cut.box = QRectF(double(ox) / W, double(oy) / H, double(f.w) / W, double(f.h) / H);
    cut.paper = QImage(f.w, f.h, QImage::Format_ARGB32); cut.ink = QImage(f.w, f.h, QImage::Format_ARGB32);
    cut.ink.fill(Qt::transparent);
    for (int y = 0; y < f.h; ++y) {
        const uchar *src = rgb.constScanLine(oy + y) + 3 * ox;
        auto *d = reinterpret_cast<QRgb *>(cut.paper.scanLine(y));
        for (int q = 0; q < f.w; ++q, src += 3) d[q] = qRgba(src[0], src[1], src[2], nearest(255 * soft(q, y)));
    }
    // Emptied, a bubble shows its own paper, which is not always white.
    QRgb blank = qRgb(255, 255, 255);
    if (balloon) {
        std::array<std::array<int, 256>, 3> seen{}; int n = 0;
        for (int y = 0; y < f.h; ++y) for (int q = 0; q < f.w; ++q) if (page.cc.at(ox + q, oy + y) == in.c) {
            const uchar *c = rgb.constScanLine(oy + y) + 3 * (ox + q);
            for (int k = 0; k < 3; ++k) ++seen[k][c[k]];
            ++n;
        }
        auto middle = [&](int k) { int v = 0; for (int sum = 0; v < 255 && (sum += seen[k][v]) * 2 <= n;) ++v; return v; };
        if (n) blank = qRgb(middle(0), middle(1), middle(2));
    }
    const int light = tint.on ? 255 : std::max(1, qGray(blank));
    const int pad = nearest(2 * u);
    for (const Item &w : words) {
        const int x0 = std::max(0, w.x - ox - pad), y0 = std::max(0, w.y - oy - pad);
        const int x1 = std::min(f.w, w.x - ox + w.w + pad), y1 = std::min(f.h, w.y - oy + w.h + pad);
        for (int y = y0; y < y1; ++y) {
            auto *paper = reinterpret_cast<QRgb *>(cut.paper.scanLine(y)), *ink = reinterpret_cast<QRgb *>(cut.ink.scanLine(y));
            for (int q = x0; q < x1; ++q) {
                ink[q] = qRgba(qRed(tint.ink), qGreen(tint.ink), qBlue(tint.ink), std::clamp(nearest(255. * (light - im.at(ox + q, oy + y)) / light), 0, 255));
                paper[q] = qRgba(qRed(blank), qGreen(blank), qBlue(blank), qAlpha(paper[q]));
            }
        }
        cut.words.push_back(QRectF(double(x0) / f.w, double(y0) / f.h, double(x1 - x0) / f.w, double(y1 - y0) / f.h));
    }
    return cut;
}

} // namespace

// ---- models ------------------------------------------------------------------------------------

struct GuidedAnalyzer::Models {
    QLibrary lib;
    const OrtApi *api = nullptr;
    OrtEnv *env = nullptr;
    OrtMemoryInfo *memory = nullptr;
    OrtSession *panels = nullptr, *bubbles = nullptr, *words = nullptr, *sounds = nullptr;
    QStringList alphabet;

    void check(OrtStatus *s) {
        if (!s) return;
        const QString message = QString::fromUtf8(api->GetErrorMessage(s));
        api->ReleaseStatus(s);
        throw message;
    }
    void load(const QString &pack, const QString &runtime) {
#ifdef Q_OS_WIN
        lib.setFileName(runtime);
        auto base = reinterpret_cast<decltype(&OrtGetApiBase)>(lib.resolve("OrtGetApiBase"));
#else
        Q_UNUSED(runtime)
        auto base = &OrtGetApiBase;
#endif
        const OrtApi *found = base ? base()->GetApi(ORT_API_VERSION) : nullptr;
        if (!found) throw QStringLiteral("The local ONNX runtime is missing or incompatible.");
        QFile list(pack + "/words.txt");
        if (!list.open(QFile::ReadOnly)) throw QStringLiteral("The word list is missing.");
        alphabet = QStringList{QString()} + QString::fromUtf8(list.readAll()).remove('\r').split('\n');
        if (alphabet.last().isEmpty()) alphabet.removeLast();
        alphabet << QStringLiteral(" ");
        api = found;
        check(api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "Guided", &env));
        check(api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memory));
        // Leave half the machine to the reader and everything else.
        const int threads = std::clamp(QThread::idealThreadCount() / 2, 1, 4);
        auto open = [&](const char *name, OrtSession **out) {
            OrtSessionOptions *opt = nullptr;
            check(api->CreateSessionOptions(&opt));
            auto cleanup = qScopeGuard([&] { api->ReleaseSessionOptions(opt); });
            check(api->SetIntraOpNumThreads(opt, threads));
            check(api->SetInterOpNumThreads(opt, 1));
            check(api->AddSessionConfigEntry(opt, "session.intra_op.allow_spinning", "0"));
            const QString path = pack + '/' + name;
#ifdef Q_OS_WIN
            check(api->CreateSession(env, path.toStdWString().c_str(), opt, out));
#elif defined(Q_OS_ANDROID)
            // assets:/ is a Qt file engine, not a path ONNX Runtime can open.
            QFile asset(path);
            if (!asset.open(QIODevice::ReadOnly)) throw asset.errorString();
            const QByteArray bytes = asset.readAll();
            check(api->CreateSessionFromArray(env, bytes.constData(), bytes.size(), opt, out));
#else
            check(api->CreateSession(env, QFile::encodeName(path).constData(), opt, out));
#endif
        };
        open("panels.onnx", &panels);
        open("bubbles.onnx", &bubbles);
        open("words.onnx", &words);
        if (QFileInfo::exists(pack + "/sounds.onnx")) open("sounds.onnx", &sounds);
    }
    ~Models() {
        if (!api) return;
        for (auto *s : {panels, bubbles, words, sounds}) if (s) api->ReleaseSession(s);
        if (memory) api->ReleaseMemoryInfo(memory);
        if (env) api->ReleaseEnv(env);
    }

    struct Output { std::vector<int64_t> shape; std::vector<float> f; std::vector<int64_t> i; };
    // One float image in, plus the page size the bubble model asks for; every output copied out.
    std::vector<Output> run(OrtSession *session, std::vector<const char *> names, std::vector<float> &image,
                            const std::vector<int64_t> &shape, std::vector<const char *> results) {
        OrtValue *in[2]{}; std::vector<OrtValue *> out(results.size(), nullptr);
        auto cleanup = qScopeGuard([&] {
            for (auto *v : in) if (v) api->ReleaseValue(v);
            for (auto *v : out) if (v) api->ReleaseValue(v);
        });
        check(api->CreateTensorWithDataAsOrtValue(memory, image.data(), image.size() * sizeof(float), shape.data(), shape.size(),
                                                  ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &in[0]));
        int64_t size[] = {1000, 1000}, pair[] = {1, 2};
        if (names.size() > 1)
            check(api->CreateTensorWithDataAsOrtValue(memory, size, sizeof(size), pair, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &in[1]));
        check(api->Run(session, nullptr, names.data(), in, names.size(), results.data(), results.size(), out.data()));
        std::vector<Output> answer(out.size());
        for (size_t k = 0; k < out.size(); ++k) {
            OrtTensorTypeAndShapeInfo *info = nullptr;
            check(api->GetTensorTypeAndShape(out[k], &info));
            auto release = qScopeGuard([&] { api->ReleaseTensorTypeAndShapeInfo(info); });
            size_t dims = 0, n = 0; ONNXTensorElementDataType type;
            check(api->GetDimensionsCount(info, &dims));
            answer[k].shape.resize(dims);
            check(api->GetDimensions(info, answer[k].shape.data(), dims));
            check(api->GetTensorShapeElementCount(info, &n));
            check(api->GetTensorElementType(info, &type));
            void *raw = nullptr;
            check(api->GetTensorMutableData(out[k], &raw));
            if (type == ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64) answer[k].i.assign(static_cast<int64_t *>(raw), static_cast<int64_t *>(raw) + n);
            else answer[k].f.assign(static_cast<float *>(raw), static_cast<float *>(raw) + n);
        }
        return answer;
    }

    std::vector<float> square(const QImage &rgb, int side, bool normal) {
        auto hwc = resample(rgb.constBits(), int(rgb.bytesPerLine()), rgb.width(), rgb.height(), 3, side, side, Filter::Smooth);
        const float mean[] = {.485f, .456f, .406f}, dev[] = {.229f, .224f, .225f};
        std::vector<float> chw(hwc.size());
        const size_t n = size_t(side) * side;
        for (size_t i = 0; i < n; ++i) for (int c = 0; c < 3; ++c) {
            const float v = float(nearest(hwc[i * 3 + c])) / 255;
            chw[c * n + i] = normal ? (v - mean[c]) / dev[c] : v;
        }
        return chw;
    }
    static bool keep(Box &b) {
        for (double &v : b) v = std::clamp(v, 0., 1.);
        return b[2] > b[0] && b[3] > b[1];
    }
    std::vector<Box> findPanels(const QImage &rgb) {
        auto image = square(rgb, 576, true);
        const auto out = run(panels, {"input"}, image, {1, 3, 576, 576}, {"dets", "labels"});
        std::vector<Box> found; const int classes = int(out[1].shape[2]);
        for (int q = 0; q < out[0].shape[1]; ++q) {
            const float *d = &out[0].f[q * 4];
            if (1 / (1 + std::exp(-out[1].f[q * classes + 1])) < .4f) continue;
            Box b{d[0] - d[2] / 2., d[1] - d[3] / 2., d[0] + d[2] / 2., d[1] + d[3] / 2.};
            if (keep(b)) found.push_back(b);
        }
        return found;
    }
    void findLettering(const QImage &rgb, std::vector<Box> &regions, std::vector<Box> &balloons, std::set<Box> &loose) {
        auto image = square(rgb, 640, false);
        const auto out = run(bubbles, {"images", "orig_target_sizes"}, image, {1, 3, 640, 640}, {"labels", "boxes", "scores"});
        for (size_t q = 0; q < out[2].f.size(); ++q) {
            if (out[2].f[q] < .5f) continue;
            Box b; for (int k = 0; k < 4; ++k) b[k] = out[1].f[q * 4 + k] / 1000.;
            if (!keep(b)) continue;
            (out[0].i[q] == 1 || out[0].i[q] == 2 ? regions : balloons).push_back(b);
            if (out[0].i[q] == 2) loose.insert(b);   // over the art, in no balloon
        }
    }
    // Drawn sound effects: looks at the page and then closer at each panel, as it was examined, and gives
    // the share of the page, in percent, of each panel's biggest one outside the balloons. The threshold and sizes come from that exam.
    // `top` and `bottom` are where on the page they start and end.
    std::vector<double> loudness(const Plane &im, const std::vector<Box> &panels, const std::vector<Box> &balloons, double &top, double &bottom) {
        constexpr int H = 600;
        std::vector<double> loud(panels.size(), 0);
        if (!sounds) return loud;
        const int W = std::max(1, nearest(double(H) * im.w / im.h));
        std::vector<uchar> sound(size_t(W) * H, 0);
        auto look = [&](int l, int t, int r, int b, double scale, int X, int Y, int R, int B) {
            auto side = [&](int n) { return std::max(64, nearest(n * scale / 32) * 32); };
            const int w = side(r - l), h = side(b - t);
            if (R <= X || B <= Y) return;
            auto image = resample(&im.px[size_t(t) * im.w + l], im.w, r - l, b - t, 1, w, h, Filter::Area);
            for (float &v : image) v = float(nearest(v)) / 255;
            const auto out = run(sounds, {"image"}, image, {1, 1, h, w}, {"sounds"});
            const auto &shape = out[0].shape; const int gw = int(shape.back()), gh = int(shape[shape.size() - 2]);
            for (int y = Y; y < B; ++y) for (int x = X; x < R; ++x) {
                const double u = std::clamp((x - X + .5) * gw / (R - X) - .5, 0., gw - 1.), v = std::clamp((y - Y + .5) * gh / (B - Y) - .5, 0., gh - 1.);
                const int a = int(u), c = int(v), a1 = std::min(a + 1, gw - 1), c1 = std::min(c + 1, gh - 1); const double p = u - a, q = v - c;
                auto f = [&](int i, int j) { return double(out[0].f[size_t(j) * gw + i]); };
                if ((f(a, c) * (1 - p) + f(a1, c) * p) * (1 - q) + (f(a, c1) * (1 - p) + f(a1, c1) * p) * q > .65) sound[size_t(y) * W + x] = 1;
            }
        };
        look(0, 0, im.w, im.h, 384. / im.h, 0, 0, W, H);
        for (const Box &p : panels) {
            const double l = std::max(0., p[0] - .015), t = std::max(0., p[1] - .01), r = std::min(1., p[2] + .015), b = std::min(1., p[3] + .01);
            const int x = int(l * im.w), y = int(t * im.h), u = int(r * im.w), v = int(b * im.h);
            if (std::min(u - x, v - y) < 40) continue;
            look(x, y, u, v, std::min(768. / im.h, 384. / std::max(u - x, v - y)), int(l * W), int(t * H), int(r * W), int(b * H));
        }
        for (size_t k = 0; k < panels.size(); ++k) {
            const Box &p = panels[k]; Plane drawn(W, H);
            for (int y = int(p[1] * H); y < int(p[3] * H); ++y) for (int x = int(p[0] * W); x < int(p[2] * W); ++x) {
                const double u = (x + .5) / W, v = (y + .5) / H;
                drawn.at(x, y) = sound[size_t(y) * W + x] && std::none_of(balloons.begin(), balloons.end(), [&](const Box &b) {
                    return u > b[0] && u < b[2] && v > b[1] && v < b[3]; });
            }
            const Blobs pieces = blobs(drawn); int most = 0;
            for (size_t i = 1; i < pieces.stat.size(); ++i) most = std::max(most, int(pieces.stat[i].area));
            loud[k] = most / (400. * H) * 100;
        }
        const auto first = std::find(sound.begin(), sound.end(), 1);
        const auto last = std::find(sound.rbegin(), sound.rend(), 1);
        top = double((first - sound.begin()) / W) / H;
        bottom = 1 - double((last - sound.rbegin()) / W) / H;
        return loud;
    }
    // Is "CHAPTER" printed just above or below the big lettering? Titles over the art are not found as
    // lettering, so read there in strips.
    bool titled(const QImage &rgb, double top, double bottom) {
        const int W = rgb.width(), h = rgb.height() / 45;
        std::vector<Row> strips;
        for (int y = 0; h > 1 && y + h <= rgb.height(); y += h / 2) {
            const double at = (y + h / 2.) / rgb.height();
            if (at < top - .12 || at > bottom + .12 || (at > top && at < bottom)) continue;
            for (int x : {0, W / 4, W / 2}) strips.push_back({x, y, std::min(W, x + W / 2), y + h, {}});
        }
        if (strips.empty()) return false;
        for (const auto &row : read(rgb, strips)) {
            QString text;
            for (const Peak &p : row) text += p.ch;
            if (text.contains(QLatin1String("chapter"), Qt::CaseInsensitive)) return true;
        }
        return false;
    }
    // Read each row of lettering. Rows of similar length share a run.
    std::vector<std::vector<Peak>> read(const QImage &rgb, const std::vector<Row> &rows) {
        struct Strip { int w; std::vector<float> px; };
        std::vector<Strip> strips;
        for (const Row &r : rows) {
            const int l = std::max(0, r.l - 4), t = std::max(0, r.t - 3);
            const int w = std::min(rgb.width(), r.r + 4) - l, h = std::min(rgb.height(), r.b + 3) - t;
            const int W = std::clamp(nearest(48. * w / h), 24, 1440);   // squeezed, a long caption loses letters
            strips.push_back({W, resample(rgb.constScanLine(t) + 3 * l, int(rgb.bytesPerLine()), w, h, 3, W, 48, Filter::Point)});
        }
        std::vector<int> order(strips.size());
        std::iota(order.begin(), order.end(), 0);
        std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return strips[a].w < strips[b].w; });
        std::vector<std::vector<Peak>> text(strips.size());
        for (size_t z = 0; z < order.size(); z += 8) {
            const int n = int(std::min<size_t>(8, order.size() - z)), width = std::max(64, strips[order[z + n - 1]].w);
            std::vector<float> batch(size_t(n) * 3 * 48 * width, 0.f);
            for (int k = 0; k < n; ++k) {
                const Strip &s = strips[order[z + k]];
                for (int c = 0; c < 3; ++c) for (int y = 0; y < 48; ++y) for (int x = 0; x < s.w; ++x)
                    batch[((size_t(k) * 3 + c) * 48 + y) * width + x] = s.px[(size_t(y) * s.w + x) * 3 + 2 - c] / 127.5f - 1;   // BGR
            }
            const auto out = run(words, {"x"}, batch, {n, 3, 48, width}, {"fetch_name_0"});
            const int steps = int(out[0].shape[1]), classes = int(out[0].shape[2]);
            for (int k = 0; k < n; ++k) {
                int previous = 0;
                for (int p = 0; p < steps; ++p) {
                    const float *f = &out[0].f[(size_t(k) * steps + p) * classes];
                    const int c = int(std::max_element(f, f + classes) - f);
                    if (c && c != previous && c < alphabet.size())
                        text[order[z + k]].push_back({alphabet[c], f[c], (p + .5) * width / steps / strips[order[z + k]].w});
                    previous = c;
                }
            }
        }
        return text;
    }
};

GuidedAnalyzer::GuidedAnalyzer(const QString &pack, const QString &runtime) : m(std::make_unique<Models>()) { m->load(pack, runtime); }
GuidedAnalyzer::~GuidedAnalyzer() = default;

bool GuidedAnalyzer::available(const QString &pack, const QString &runtime) {
    for (const char *f : {"/panels.onnx", "/bubbles.onnx", "/words.onnx", "/words.txt"})
        if (!QFileInfo::exists(pack + f)) return false;
#ifdef Q_OS_WIN
    return QFileInfo::exists(runtime);
#else
    Q_UNUSED(runtime)
    return OrtGetApiBase()->GetApi(ORT_API_VERSION) != nullptr;
#endif
}

void GuidedAnalyzer::pace(QVector<GuidedWord> &words) {
    static const QRegularExpression silent("\\W"), trails("\\.\\.|\u2026"), stops("[.!?][\"']?$"), rests("[,;:]$");
    int t = 0, pause = 0;
    // A bubble with nothing but dots in it is a silence, as long as its dots.
    const bool hush = std::none_of(words.begin(), words.end(), [](const GuidedWord &w) { return !QString(w.text).remove(silent).isEmpty(); });
    for (GuidedWord &w : words) {
        const int n = hush ? int(w.text.size()) : int(QString(w.text).remove(silent).size());
        t += pause;
        w.from = t;
        if (n) t += 51 + 48 * n;
        w.to = t;
        pause = w.text.contains(trails) ? 239 : w.text.contains(stops) ? 551 : w.text.contains(rests) ? 357 : 0;
    }
}

GuidedPage GuidedAnalyzer::analyze(const QImage &source, bool opening, bool leftToRight) {
    GuidedPage page;
    try {
        if (source.isNull()) throw QStringLiteral("The page has no picture.");
        QImage rgb = source.convertToFormat(QImage::Format_RGB888);
        auto panels = m->findPanels(rgb);
        dropRows(panels);
        std::vector<Box> regions, balloons; std::set<Box> loose;
        m->findLettering(rgb, regions, balloons, loose);
        // The model can mark one block of lettering twice, or a part of it again. Found in a balloon and out of
        // one, it is in one.
        for (size_t a = 0; a < regions.size(); ++a) for (size_t b = 0; b < regions.size(); ++b) {
            const Box A = regions[a], B = regions[b];
            const double both = std::max(0., std::min(A[2], B[2]) - std::max(A[0], B[0])) * std::max(0., std::min(A[3], B[3]) - std::max(A[1], B[1]));
            const double big = (A[2] - A[0]) * (A[3] - A[1]), small = (B[2] - B[0]) * (B[3] - B[1]);
            if (a == b || big < small || both < .9 * small) continue;
            if (!loose.count(A) || !loose.count(B) || A == B) loose.erase(A);
            loose.erase(B);
            regions.erase(regions.begin() + b);
            a = size_t(-1); break;
        }
        if (std::max(rgb.width(), rgb.height()) > 2100)
            rgb = rgb.scaled(2100, 2100, Qt::KeepAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB888);
        const Plane im = grey(rgb);
        const int W = im.w, H = im.h;
        page.size = rgb.size();
        std::stable_sort(regions.begin(), regions.end(), [](const Box &a, const Box &b) { return a[1] < b[1]; });
        panels = leftToRight ? mirrored(orderPanels(mirrored(panels), W > H)) : orderPanels(panels, W > H);
        {   // Story lettering sits in balloons; titles, contents and credits do not. Fitted on 13 manga.
            const int drawn = int(panels.size()), texts = int(regions.size());
            const int inside = int(std::count_if(regions.begin(), regions.end(), [&](const Box &r) {
                return std::any_of(balloons.begin(), balloons.end(), [&](const Box &b) {
                    return mid(r, 0) > b[0] && mid(r, 0) < b[2] && mid(r, 1) > b[1] && mid(r, 1) < b[3]; });
            }));
            const bool spoken = inside && 2 * inside >= texts;
            page.front = texts ? !(spoken && (drawn > 1 || (inside > 1 && balloons.size() > 1))) : drawn < 3;
            page.back = texts ? texts >= 3 && !spoken && drawn <= 3 : !drawn;
        }
        if (panels.empty()) panels.push_back({0, 0, 1, 1});
        // A balloon with only "!!" or "..." in it has no lettering the model would call text: look anyway.
        for (const Box &b : balloons)
            if (std::none_of(regions.begin(), regions.end(), [&](const Box &r) { return mid(r, 0) > b[0] && mid(r, 0) < b[2] && mid(r, 1) > b[1] && mid(r, 1) < b[3]; })) {
                const double x = .15 * (b[2] - b[0]), y = .15 * (b[3] - b[1]);
                regions.push_back({b[0] + x, b[1] + y, b[2] - x, b[3] - y});
            }
        std::stable_sort(regions.begin(), regions.end(), [](const Box &a, const Box &b) { return a[1] < b[1]; });
        const bool card = opening && page.front;
        if (card) regions.clear();
        double top = 0, bottom = 0;
        auto loud = card ? std::vector<double>(panels.size(), 0) : m->loudness(im, panels, balloons, top, bottom);
        // A chapter's title page inside the story: its logo is as big as any drawn sound, but it is silent.
        if (panels.size() == 1 && loud[0] >= 2 && m->titled(rgb, top, bottom)) loud[0] = 0;

        // A caption on a flat strip of colour or shadow, with no frame of its own: the strip is its box,
        // as long as it can be read: credits and signs lie on flat strips too.
        std::set<Box> strips;
        for (const Box &r : regions) {
            if (std::any_of(balloons.begin(), balloons.end(), [&](const Box &b) { return mid(r, 0) > b[0] && mid(r, 0) < b[2] && mid(r, 1) > b[1] && mid(r, 1) < b[3]; })) { loose.erase(r); continue; }
            const double y = .006, x = y * H / W;
            const Box strip{std::max(0., r[0] - x), std::max(0., r[1] - y), std::min(1., r[2] + x), std::min(1., r[3] + y)};
            const auto [paper, share] = groundOf(im, strip);
            if (paper > 215 || share < (paper < 90 ? .38 : .55) || (r[2] - r[0]) * (r[3] - r[1]) > .06) continue;
            balloons.push_back(strip); strips.insert(r); loose.erase(r);
        }
        const int n = int(regions.size());
        Plane print = im;
        const auto tints = whiten(rgb, im, regions, balloons, print);
        std::vector<std::vector<Item>> found(n);
        std::vector<Row> rows; std::vector<int> owner;
        for (int g = 0; g < n; ++g) for (Row &r : rowsOf(findWords(print, regions[g]))) { rows.push_back(std::move(r)); owner.push_back(g); }
        QImage sheet = rgb;   // light lettering on a grainy strip reads best as it was redrawn
        for (const Box &r : strips) for (int y = int(r[1] * H); y < int(r[3] * H); ++y) for (int x = int(r[0] * W); x < int(r[2] * W); ++x)
            std::fill_n(sheet.scanLine(y) + 3 * x, 3, print.at(x, y));
        const auto text = m->read(sheet, rows);
        QStringList spoken(n);
        for (size_t k = 0; k < rows.size(); ++k)
            for (Item &w : assign(print, rows[k], text[k])) { spoken[owner[k]] += w.text + ' '; found[owner[k]].push_back(std::move(w)); }

        // Whatever else is drawn in a balloon is lettering too, read or not.
        std::vector<Item> talk;
        for (int g = 0; g < n; ++g)
            if (std::any_of(balloons.begin(), balloons.end(), [&](const Box &b) {
                    return mid(regions[g], 0) > b[0] && mid(regions[g], 0) < b[2] && mid(regions[g], 1) > b[1] && mid(regions[g], 1) < b[3]; }))
                talk.insert(talk.end(), found[g].begin(), found[g].end());
        Paper paper = n ? paperOf(print, talk) : Paper{};
        // A caption box that touches the white page has no edge there, and its paper runs on into the page's.
        bool open = false;
        for (int g = 0; g < n; ++g) {
            if (loose.count(regions[g]) || strips.count(regions[g]) || found[g].empty() || insideOf(print, paper, regions, g).balloon) continue;
            for (const Box &b : balloons) if (mid(regions[g], 0) > b[0] && mid(regions[g], 0) < b[2] && mid(regions[g], 1) > b[1] && mid(regions[g], 1) < b[3]) {
                const Edges e = edgesOf(im, b); const int thick = std::max(3, nearest(H / 500.));
                for (int y = e[1]; y < e[3]; ++y) for (int x = e[0]; x < e[2]; ++x)
                    if (std::min({x - e[0], e[2] - 1 - x, y - e[1], e[3] - 1 - y}) < thick) print.at(x, y) = 0;
                open = true;
                break;
            }
        }
        if (open) paper = paperOf(print, talk);
        std::vector<Inside> insides;
        std::vector<double> heights;
        for (const auto &f : found) for (const Item &w : f) heights.push_back(w.h);
        const double em = heights.empty() ? H * .0125 : median(heights);
        auto gather = [&](int g) {
            std::vector<double> own;
            for (const Item &w : found[g]) own.push_back(w.h);
            gatherStrays(print, paper, insides[g], regions, g, own.empty() ? em : median(own), found[g]);
        };
        for (int g = 0; g < n; ++g) {
            insides.push_back(insideOf(print, paper, regions, g));
            if (loose.count(regions[g])) insides[g].balloon = false;
            // A little speech in a balloon that runs off the panel: the bubble model saw that very shape.
            else if (const Blob &s = insides[g].s; insides[g].c && !insides[g].balloon)
                insides[g].balloon = std::any_of(balloons.begin(), balloons.end(), [&](const Box &b) {
                    const QRectF seen(b[0] * W, b[1] * H, (b[2] - b[0]) * W, (b[3] - b[1]) * H), shape(s.x, s.y, s.w, s.h), both = seen & shape;
                    return both.width() * both.height() > .8 * seen.width() * seen.height() && s.area < seen.width() * seen.height(); });
            // Nobody says a wall of words over the art: it is credits.
            if (loose.count(regions[g]) && found[g].size() > 40) found[g].clear();
            if (!insides[g].balloon) continue;
            gather(g);
            spoken[g].clear();
            for (const Item &w : found[g]) spoken[g] += w.text + ' ';
        }

        std::vector<int> path;
        std::vector<int> home;
        for (const Box &r : regions) home.push_back(bestPanel(panels, r));
        const std::vector<Box> lie = leftToRight ? mirrored(regions) : regions;
        if (n) for (int g : (leftToRight ? Router(mirrored(im), lie, mirrored(balloons), home, true) : Router(im, lie, balloons, home, false)).route()) if (!found[g].empty()) path.push_back(g);
        joinTrailing(path, regions, spoken);
        std::vector<std::vector<int>> stops(panels.size());
        for (int g : path) stops[bestPanel(panels, regions[g])].push_back(g);
        // The last words hanging out over the edge of a silent inset are spoken there, not in the picture around it.
        // Only the last: the camera would leave a conversation halfway for any others.
        for (size_t p = 0; p < panels.size(); ++p) if (stops[p].empty()) for (size_t q = 0; q < panels.size(); ++q) {
            const Box &in = panels[p];
            if (p == q || inside(in, panels[q]) < .9 || inside(panels[q], in) > .4) continue;
            while (!stops[q].empty()) {
                const int g = stops[q].back(); const Box &r = regions[g];
                if (inside(r, in) < .3 || r[0] < in[0] || r[2] > in[2]) break;
                stops[p].insert(stops[p].begin(), g);
                stops[q].pop_back();
            }
        }
        for (auto &ids : stops) settleRows(ids, lie);

        // Second chance for lettering the first read could not make out: usually words over the art.
        for (int g = 0; g < n; ++g) {
            if (!unread(found[g])) continue;
            int l, t; const Plane only = outlined(print, regions[g], l, t);
            Plane clean(W, H, 255);
            for (int y = 0; y < only.h; ++y) std::copy_n(&only.px[size_t(y) * only.w], only.w, &clean.px[size_t(t + y) * W + l]);
            const auto again = rowsOf(findWords(clean, regions[g]));
            if (again.empty()) continue;
            QImage sheet(W, H, QImage::Format_RGB888);
            for (int y = 0; y < H; ++y) { uchar *d = sheet.scanLine(y); for (int x = 0; x < W; ++x) for (int c = 0; c < 3; ++c) *d++ = clean.at(x, y); }
            const auto peaks = m->read(sheet, again);
            std::vector<Item> got;
            for (size_t k = 0; k < again.size(); ++k) {
                double score = 0;
                for (const Peak &p : peaks[k]) score += p.score;
                if (peaks[k].empty() || score / peaks[k].size() < .6) continue;
                auto words = assign(clean, again[k], peaks[k]);
                if (std::any_of(words.begin(), words.end(), [](const Item &w) { return w.text.isEmpty(); })) {
                    // The text lost a space but the drawing still shows it: trust the drawn gap.
                    words = again[k].items;
                    for (const Peak &p : peaks[k]) {
                        const double x = again[k].l - 4 + p.x * (again[k].r - again[k].l + 8);
                        auto away = [x](const Item &w) { return std::max({w.x - x, x - w.x - w.w, 0.}); };
                        std::min_element(words.begin(), words.end(), [&](const Item &a, const Item &b) { return away(a) < away(b); })->text += p.ch;
                    }
                    for (Item &w : words) w.text = w.text.trimmed();
                    std::erase_if(words, [](const Item &w) { return w.text.isEmpty(); });
                }
                got.insert(got.end(), words.begin(), words.end());
            }
            // Scattered single letters are a drawn sound, not a sentence.
            const int letterCount = letters(got);
            if (letterCount < 4 || letterCount < 2 * int(got.size()) || unread(got) || letterCount <= letters(found[g])) continue;
            if (found[g].empty()) {
                auto &here = stops[bestPanel(panels, regions[g])];
                if (!here.empty()) continue;   // no safe place for it in a panel that already speaks
                here.push_back(g);
            }
            found[g] = got;
            if (insides[g].balloon) gather(g);
        }
        for (int g = 0; g < n; ++g) if (strips.count(regions[g]) && unread(found[g])) insides[g].balloon = false;

        auto rect = [](const Box &b) { return QRectF(b[0], b[1], b[2] - b[0], b[3] - b[1]); };
        for (size_t p = 0; p < panels.size(); ++p) {
            GuidedPanel panel{rect(panels[p]), {}, loud[p], busyness(im, panels[p])};
            for (int g : stops[p]) {
                GuidedLine line; line.box = rect(regions[g]);
                // An unread word in a balloon is still spoken, for about as long as it is wide.
                if (insides[g].balloon) for (Item &w : found[g]) if (w.text.isEmpty()) w.text = w.h < .45 * em ? QStringLiteral("-") : QString(std::clamp(nearest(w.w / (.62 * std::max(1, w.h))), 1, 14), 'x');
                std::erase_if(found[g], [](const Item &w) { return w.text.isEmpty(); });
                if (letters(found[g]) || (insides[g].balloon && !found[g].empty())) {
                    for (const Item &w : found[g]) line.words.push_back({QRectF(w.x, w.y, w.w, w.h), w.text});
                    pace(line.words);
                    line.cut = cutOut(rgb, print, paper, insides[g], regions, g, found[g], tints[g]);
                    // Joined balloons overlap: this one must not carry a piece of its neighbour's words.
                    if (QImage &own = line.cut.paper; line.cut.bubble && !own.isNull()) for (int q : insides[g].mates) for (const Item &w : found[q]) {
                        const int ox = nearest(line.cut.box.x() * W), oy = nearest(line.cut.box.y() * H);
                        for (int y = std::max(0, w.y - 2 - oy); y < std::min(own.height(), w.y + w.h + 2 - oy); ++y)
                            for (int x = std::max(0, w.x - 2 - ox); x < std::min(own.width(), w.x + w.w + 2 - ox); ++x)
                                if (std::none_of(found[g].begin(), found[g].end(), [&](const Item &m) { return ox + x >= m.x - 2 && ox + x < m.x + m.w + 2 && oy + y >= m.y - 2 && oy + y < m.y + m.h + 2; }))
                                    own.setPixel(x, y, 0);
                    }
                    // White artwork can be spiked too: only a shape the bubble model also found is a bubble.
                    line.cut.ragged = line.cut.ragged && std::any_of(balloons.begin(), balloons.end(), [&](const Box &b) {
                        const QRectF found = rect(b), both = found & line.cut.box;
                        const double shared = both.width() * both.height(), all = found.width() * found.height() + line.cut.box.width() * line.cut.box.height() - shared;
                        return shared > .6 * all;
                    });
                }
                panel.lines.push_back(std::move(line));
            }
            // Lettering nobody could read is no reason to stop between two people talking.
            if (std::any_of(panel.lines.begin(), panel.lines.end(), [](const GuidedLine &l) { return !l.words.isEmpty(); }))
                panel.lines.removeIf([](const GuidedLine &l) { return l.words.isEmpty(); });
            page.panels.push_back(std::move(panel));
        }
    } catch (const QString &message) {
        page.panels.clear();
        page.error = message;
    }
    return page;
}

} // namespace comicreader
