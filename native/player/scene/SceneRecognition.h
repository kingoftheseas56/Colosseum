#pragma once

#include <array>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

namespace theatre::scene {

// Owned, tightly packed RGB888. No paths, borrowed render buffers or encoded data.
struct Image {
    int width = 0, height = 0;
    std::vector<unsigned char> rgb;
    bool valid() const;
};

using Feature = std::array<float, 128>;
struct Credit {
    std::string id, name, character;
    Image portrait;
    std::optional<Feature> reference{};
    std::function<void(const Feature &)> saveReference{};
};

enum class Content { Unknown, Animated, LiveAction };
enum class Status { Matched, NoMatch, CastUnavailable, ModelMissing, InferenceError };

struct Match {
    std::string id, name, character;
    float score;
};

struct Result {
    std::uint64_t generation;
    std::int64_t positionMs;
    Status status;
    std::vector<Match> matches;
};

struct Inference {
    virtual ~Inference() = default;
    // Worker thread only. Return no features for a portrait with multiple faces.
    virtual std::vector<Feature> faces(const Image &, bool portrait) = 0;
};
struct MissingModel {};
std::unique_ptr<Inference> openCvFaces(std::string yunet, std::string sface);

class Recognition {
public:
    explicit Recognition(std::unique_ptr<Inference>);
    ~Recognition();

    // Use a fresh generation for each request session, including after a seek.
    // Accept only the current title's verified on-camera credits.
    bool request(std::uint64_t generation, Content, std::vector<Credit>, bool expanding = false);
    // Keep the priority gallery and recheck the latest frame even while paused.
    bool extend(std::uint64_t generation, std::vector<Credit>);
    // Invalidate pending/in-flight frames without discarding the same cast's features.
    bool seek(std::uint64_t generation);
    void cancel();
    bool submit(std::uint64_t generation, std::int64_t positionMs, Image);
    std::optional<Result> take();

private:
    struct Session;
    struct Job {
        std::shared_ptr<Session> session;
        std::uint64_t generation;
        std::int64_t positionMs;
        std::shared_ptr<const Image> frame;
    };
    void run();
    Result recognize(const Job &);
    bool obsolete(const Job &);

    std::unique_ptr<Inference> engine;
    std::mutex mutex;
    std::condition_variable work;
    std::shared_ptr<Session> active;
    std::vector<Credit> additional;
    bool expanding = false;
    std::optional<Job> latest;
    std::optional<Job> pending;
    std::optional<Result> ready;
    bool stopping = false;
    std::thread worker;
};

} // namespace theatre::scene
