#include "SceneRecognition.h"

#include <algorithm>
#include <cmath>
#include <numeric>
#include <utility>

namespace theatre::scene {
namespace {
bool normalize(Feature &v)
{
    const double length = std::sqrt(std::inner_product(v.begin(), v.end(), v.begin(), 0.0));
    if (!std::isfinite(length) || length < 1e-8)
        return false;
    for (auto &x : v)
        x = static_cast<float>(x / length);
    return true;
}
} // namespace

bool Image::valid() const
{
    return width > 0 && height > 0 && width <= 1920 && height <= 1920
        && rgb.size() == static_cast<size_t>(width * height * 3);
}

struct Recognition::Session {
    std::uint64_t generation;
    std::vector<Credit> cast;
    // Only the worker touches the gallery and consumes the portraits.
    std::vector<std::pair<size_t, Feature>> gallery;
    size_t next = 0;

    void append(std::vector<Credit> batch)
    {
        for (auto &c : batch) {
            if (cast.size() == 80)
                break;
            if (c.id.empty() || c.name.empty() || (!c.reference && !c.portrait.valid())
                || c.portrait.width > 512 || c.portrait.height > 512)
                continue;
            if (std::none_of(cast.begin(), cast.end(),
                             [&](const Credit &entry) { return entry.id == c.id; }))
                cast.push_back(std::move(c));
        }
    }
};

Recognition::Recognition(std::unique_ptr<Inference> backend)
    : engine(std::move(backend)), worker(&Recognition::run, this)
{}

Recognition::~Recognition()
{
    {
        std::lock_guard lock(mutex);
        stopping = true;
        active.reset();
        pending.reset();
    }
    work.notify_one();
    worker.join();
}

bool Recognition::request(std::uint64_t generation, Content type, std::vector<Credit> cast,
                          bool expectMore)
{
    cancel();
    if (type != Content::LiveAction)
        return false;
    auto session = std::make_shared<Session>();
    session->generation = generation;
    session->append(std::move(cast));
    std::lock_guard lock(mutex);
    active = std::move(session);
    expanding = expectMore;
    return true;
}

bool Recognition::extend(std::uint64_t generation, std::vector<Credit> batch)
{
    std::lock_guard lock(mutex);
    if (!active || active->generation != generation || !additional.empty() || batch.size() > 80)
        return false;
    additional = std::move(batch);
    expanding = false;
    if (latest) {
        ready.reset();
        pending = std::exchange(latest, {});
        work.notify_one();
    }
    return true;
}

bool Recognition::seek(std::uint64_t generation)
{
    std::lock_guard lock(mutex);
    if (!active || active->generation == generation)
        return false;
    active->generation = generation;
    latest.reset();
    pending.reset();
    ready.reset();
    return true;
}

void Recognition::cancel()
{
    std::lock_guard lock(mutex);
    additional.clear();
    latest.reset();
    expanding = false;
    active.reset();
    pending.reset();
    ready.reset();
}

bool Recognition::submit(std::uint64_t generation, std::int64_t positionMs, Image frame)
{
    std::lock_guard lock(mutex);
    if (!active || active->generation != generation || !frame.valid() || positionMs < 0)
        return false;
    ready.reset();
    pending = Job{active, generation, positionMs, std::make_shared<Image>(std::move(frame))};
    if (expanding)
        latest = pending;
    work.notify_one();
    return true;
}

std::optional<Result> Recognition::take()
{
    std::lock_guard lock(mutex);
    return std::exchange(ready, std::nullopt);
}

bool Recognition::obsolete(const Job &job)
{
    std::lock_guard lock(mutex);
    return active != job.session || active->generation != job.generation || pending.has_value();
}

void Recognition::run()
{
    std::unique_lock lock(mutex);
    while (true) {
        work.wait(lock, [&] { return stopping || pending; });
        if (stopping)
            return;
        Job job = std::move(*pending);
        pending.reset();
        auto batch = std::exchange(additional, {});
        lock.unlock();
        Result result{job.generation, job.positionMs, Status::InferenceError, {}};
        try {
            job.session->append(std::move(batch));
            result = recognize(job);
        } catch (const MissingModel &) {
            result.status = Status::ModelMissing;
        } catch (...) {
            // A failed local inference must never terminate playback or expose partial hits.
        }
        lock.lock();
        if (active == job.session && active->generation == job.generation && !pending)
            ready = std::move(result);
    }
}

Result Recognition::recognize(const Job &job)
{
    auto &s = *job.session;
    Result out{job.generation, job.positionMs, Status::CastUnavailable, {}};
    if (s.cast.empty())
        return out;
    if (!engine)
        throw MissingModel{};
    while (s.next < s.cast.size()) {
        if (obsolete(job))
            return out;
        auto &credit = s.cast[s.next];
        if (credit.reference) {
            if (normalize(*credit.reference))
                s.gallery.emplace_back(s.next, *credit.reference);
        } else {
            auto vectors = engine->faces(credit.portrait, true);
            if (vectors.size() == 1 && normalize(vectors.front())) {
                s.gallery.emplace_back(s.next, vectors.front());
                if (credit.saveReference)
                    credit.saveReference(vectors.front());
            }
        }
        credit.saveReference = {};
        credit.portrait = {};
        ++s.next;
    }
    if (s.gallery.empty() || obsolete(job))
        return out;

    out.status = Status::NoMatch;
    for (auto probe : engine->faces(*job.frame, false)) {
        if (!normalize(probe))
            continue;
        float best = -2, second = -2;
        const Credit *winner = nullptr;
        for (const auto &[index, feature] : s.gallery) {
            float score = std::inner_product(probe.begin(), probe.end(), feature.begin(), 0.f);
            if (score > best) {
                second = best;
                best = score;
                winner = &s.cast[index];
            } else {
                second = std::max(second, score);
            }
        }
        // Conservative initial SFace cosine gates. Scores are not probabilities.
        if (!winner || best < 0.50f || best - second < 0.08f)
            continue;
        auto hit = std::find_if(out.matches.begin(), out.matches.end(),
                                [&](const Match &m) { return m.id == winner->id; });
        best = std::min(best, 1.f);
        if (hit == out.matches.end())
            out.matches.push_back({winner->id, winner->name, winner->character, best});
        else
            hit->score = std::max(best, hit->score);
        out.status = Status::Matched;
    }
    return out;
}
} // namespace theatre::scene
