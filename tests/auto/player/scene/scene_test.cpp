#include "SceneRecognition.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <fstream>
#include <future>
#include <iostream>
#include <stdexcept>

using namespace theatre::scene;
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

static void check(bool ok, const char *what)
{
    if (!ok)
        throw std::runtime_error(what);
}

static Result scan(Recognition &worker, Image image, int gen = 1, int time = 100)
{
    check(worker.submit(gen, time, std::move(image)), "frame rejected");
    const auto deadline = Clock::now() + 20s;
    while (Clock::now() < deadline) {
        if (auto r = worker.take()) {
            check(r->generation == static_cast<unsigned>(gen) && r->positionMs == time, "stale");
            return *r;
        }
        std::this_thread::sleep_for(1ms);
    }
    throw std::runtime_error("result timeout");
}

static Image pixel(unsigned char code)
{
    return {1, 1, {code, 0, 0}};
}

struct Fake final : Inference {
    std::atomic<int> scans{0}, portraits{0};
    std::promise<void> entered, resume;

    std::vector<Feature> faces(const Image &img, bool portrait) override
    {
        portrait ? ++portraits : ++scans;
        Feature a{2}, b{0, 1};
        switch (img.rgb[0]) {
        case 0: return {};
        case 1: return {a};
        case 2: return {b};
        case 3: return {Feature{1, 1}};
        case 4: return {Feature{0, 0, 1}};
        case 5: return {a, b, a};
        case 6: return {Feature{0.4f, 0, 0.92f}};
        case 7: return {Feature{NAN}};
        case 10: return {Feature{1, 0.96f}};
        case 8: throw std::runtime_error("backend");
        default:
            entered.set_value();
            resume.get_future().wait();
            return {a};
        }
    }
};

static std::vector<Credit> credits()
{
    return {{"a","First","Role",pixel(1)}, {"a","Repeat","",pixel(1)},
            {"b","Second","",pixel(2)}, {"","Missing ID","",pixel(4)}};
}

static void deterministic()
{
    auto backend = std::make_unique<Fake>();
    auto &fake = *backend;
    Recognition w(std::move(backend));
    check(!w.submit(1, 0, pixel(1)), "default enabled");
    for (auto type : {Content::Unknown, Content::Animated})
        check(!w.request(1, type, credits()) && !w.submit(1, 0, pixel(1)), "content gate");
    w.request(1, Content::LiveAction, credits());
    check(!w.submit(1, 0, {1920, 1080, {1}}), "invalid buffer");
    auto r = scan(w, pixel(5));
    check(r.status == Status::Matched && r.matches.size() == 2 && r.matches[0].id == "a"
          && r.matches[0].character == "Role" && r.matches[1].id == "b"
          && r.matches[0].score == 1, "positive or duplicate");
    for (int code : {0, 3, 4, 6, 7, 10}) {
        auto miss = scan(w, pixel(code));
        check(miss.status == Status::NoMatch && miss.matches.empty(), "unsafe hit");
    }
    check(fake.portraits == 2, "gallery reuse");
    check(scan(w, pixel(8)).status == Status::InferenceError, "error lost");
    check(w.seek(9) && !w.submit(1, 0, pixel(1)), "seek retained old generation");
    check(scan(w, pixel(1), 9).status == Status::Matched && fake.portraits == 2,
          "seek rebuilt the gallery");
    w.request(2, Content::LiveAction, {{"x","Name","",pixel(5)}, {"y","Name","",{}}});
    check(scan(w, pixel(1), 2).status == Status::CastUnavailable, "bad portraits");
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    Recognition missing(openCvFaces("", ""));
    missing.request(1, Content::LiveAction, credits());
    check(scan(missing, pixel(1)).status == Status::ModelMissing, "missing model");
    std::cout << "PASS adapter missing-model\n";
#endif
    std::cout << "PASS synthetic positive duplicate ambiguous unknown weak invalid no-face "
                 "cast-unavailable animation default-off error\n";
}

static void expandedGallery()
{
    auto backend = std::make_unique<Fake>();
    auto &fake = *backend;
    Recognition w(std::move(backend));
    int saved = 0;
    Feature reference{};
    auto save = [&](const Feature &v) { ++saved; reference = v; };
    w.request(1, Content::LiveAction, {{"a","First","Old",pixel(1),{},save},
                                       {"bad","Multiple","",pixel(5),{},save}});
    check(scan(w, pixel(1)).status == Status::Matched && saved == 1 && reference[0] == 1,
          "only normalized single portrait saved");
    check(!w.extend(2, credits()), "accepted stale batch");
    check(w.extend(1, {{"b","Second","",pixel(2)}, {"a","Repeat","",pixel(1)}}), "extend");
    check(w.seek(2) && scan(w, pixel(2), 2).status == Status::Matched && fake.portraits == 3,
          "extended gallery lost on seek or recomputed");
    w.request(3, Content::LiveAction, {{"a","First","New",{},reference},
                                       {"bad","Invalid","",{},Feature{NAN}}});
    auto hit = scan(w, pixel(1), 3);
    check(hit.matches.size() == 1 && hit.matches[0].character == "New" && fake.portraits == 3,
          "cache recomputed or reused previous role");
    check(scan(w, pixel(2), 3).status == Status::NoMatch, "old credit leaked");
    check(w.extend(3, {{"tie","Other","",{},reference}}), "cached extend");
    check(scan(w, pixel(1), 3).status == Status::NoMatch, "cached tie accepted");
    w.request(4, Content::LiveAction, {{"a","First","",{},reference}}, true);
    check(scan(w, pixel(2), 4).status == Status::NoMatch, "priority gallery");
    check(w.extend(4, {{"b","Second","",pixel(2)}}), "paused extension");
    std::optional<Result> paused;
    for (int i = 0; i < 5000 && !(paused = w.take()); ++i)
        std::this_thread::sleep_for(1ms);
    check(paused && paused->generation == 4 && paused->positionMs == 100
          && paused->matches.size() == 1 && paused->matches[0].id == "b", "paused frame not rechecked");
    std::cout << "PASS expanded gallery, reference reuse, current roles and ambiguity\n";
}

static void burst(bool cancel)
{
    auto backend = std::make_unique<Fake>();
    auto &fake = *backend;
    Recognition w(std::move(backend));
    w.request(1, Content::LiveAction, credits());
    check(w.submit(1, 1, pixel(9)), "submit");
    auto entered = fake.entered.get_future().wait_for(5s);
    for (int i = 2; i <= 100; ++i)
        w.submit(1, i, pixel(1));
    if (cancel) {
        w.cancel();
        w.request(2, Content::LiveAction, credits());
    }
    const int gen = cancel ? 2 : 1;
    bool accepted = w.submit(gen, 101, pixel(2));
    fake.resume.set_value();
    check(entered == std::future_status::ready && accepted, "barrier");
    if (cancel)
        check(!w.submit(1, 102, pixel(1)), "old generation");
    for (int i = 0; i < 5000; ++i) {
        if (auto r = w.take()) {
            check(r->generation == static_cast<unsigned>(gen) && r->positionMs == 101
                  && r->matches.size() == 1 && r->matches.front().id == "b"
                  && fake.scans == 2, "stale or queue overflow");
            w.cancel();
            check(!w.submit(gen, 102, pixel(1)) && !w.take(), "disabled");
            std::cout << "PASS burst cancel=" << cancel << " submitted=101 scans=2 published=101ms only\n";
            return;
        }
        std::this_thread::sleep_for(1ms);
    }
    throw std::runtime_error("burst timeout");
}

#if defined(COLOSSEUM_SCENE_RECOGNITION)
// Test-only input: binary P6 RGB, no comments, single LF after max value.
static Image readImage(const char *path)
{
    std::ifstream file(path, std::ios::binary);
    std::string magic;
    Image im;
    int max = 0;
    file >> magic >> im.width >> im.height >> max;
    check(file && magic == "P6" && max == 255 && file.get() == '\n'
          && im.width > 0 && im.width <= 1920 && im.height > 0 && im.height <= 1920, "PPM header");
    im.rgb.resize(im.width * im.height * 3);
    check(bool(file.read(reinterpret_cast<char *>(im.rgb.data()), im.rgb.size())), "PPM data");
    return im;
}

static void real(char **argv)
{
    Recognition w(openCvFaces(argv[1], argv[2]));
    auto portrait = readImage(argv[3]), probe = readImage(argv[4]), other = readImage(argv[5]);
    auto run = [&](const Image &frame, int gen, const char *label, Status expected) {
        auto start = Clock::now();
        auto result = scan(w, frame, gen);
        auto ms = std::chrono::duration<double, std::milli>(Clock::now() - start).count();
        std::cout << label << " ms=" << ms << " hits=" << result.matches.size();
        if (!result.matches.empty())
            std::cout << " score=" << result.matches.front().score;
        std::cout << '\n';
        check(result.status == expected, label);
    };
    w.request(1, Content::LiveAction, {{"a","A","",portrait}});
    run(probe, 1, "cold-positive", Status::Matched);
    for (int i = 0; i < 5; ++i)
        run(probe, 1, "warm-positive", Status::Matched);
    run(other, 1, "uncredited", Status::NoMatch);
    auto blank = probe;
    std::fill(blank.rgb.begin(), blank.rgb.end(), 0);
    run(blank, 1, "blank", Status::NoMatch);
    w.request(2, Content::LiveAction, {{"a","A","",portrait}, {"b","B","",portrait}});
    run(probe, 2, "tied-credits", Status::NoMatch);
    w.request(3, Content::LiveAction, {{"a","A","",portrait}, {"b","B","",other}});
    auto multi = scan(w, probe, 3);
    check(multi.matches.size() == 1 && multi.matches.front().id == "a", "two-person gallery");
    std::cout << "PASS two-person gallery selected a\n";
    auto second = scan(w, other, 3);
    check(second.matches.size() == 1 && second.matches.front().id == "b", "second face");
    std::cout << "PASS other detectable as b when credited\n";
}

#endif

int main(int argc, char **argv)
try {
    deterministic();
    expandedGallery();
    burst(false);
    burst(true);
#if defined(COLOSSEUM_SCENE_RECOGNITION)
    check(argc == 1 || argc == 6, "expected YuNet SFace portrait.ppm frame.ppm other.ppm");
    if (argc == 6)
        real(argv);
#else
    check(argc == 1, "real inference requires COLOSSEUM_SCENE_RECOGNITION");
#endif
    std::cout << "PASS scene recognition\n";
} catch (const std::exception &e) {
    std::cerr << "FAIL " << e.what() << '\n';
    return 1;
}
