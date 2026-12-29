#include "SceneRecognition.h"

#include <opencv2/imgproc.hpp>
#include <opencv2/objdetect/face.hpp>

#include <algorithm>
#include <filesystem>
#include <stdexcept>
#include <utility>

namespace theatre::scene {
namespace {
class OpenCvFaces final : public Inference {
    const std::string detectorPath, recognizerPath;
    cv::Ptr<cv::FaceDetectorYN> detector;
    cv::Ptr<cv::FaceRecognizerSF> recognizer;

    void load()
    {
        if (detector && recognizer)
            return;
        if (!std::filesystem::is_regular_file(detectorPath)
            || !std::filesystem::is_regular_file(recognizerPath))
            throw MissingModel{};
        detector = cv::FaceDetectorYN::create(detectorPath, "", {320, 320}, 0.9f, 0.3f, 500);
        recognizer = cv::FaceRecognizerSF::create(recognizerPath, "");
        if (!detector || !recognizer)
            throw std::runtime_error("Cannot initialize scene models");
    }

public:
    OpenCvFaces(std::string yunet, std::string sface)
        : detectorPath(std::move(yunet)), recognizerPath(std::move(sface))
    {}

    std::vector<Feature> faces(const Image &image, bool portrait) override
    {
        load();
        cv::Mat rgb(image.height, image.width, CV_8UC3, const_cast<unsigned char *>(image.rgb.data()));
        cv::Mat bgr, boxes;
        cv::cvtColor(rgb, bgr, cv::COLOR_RGB2BGR);
        detector->setInputSize(bgr.size());
        detector->detect(bgr, boxes);
        if (portrait && boxes.rows != 1)
            return {};
        std::vector<Feature> result;
        for (int i = 0; i < boxes.rows && result.size() < 8; ++i) {
            if (std::min(boxes.at<float>(i, 2), boxes.at<float>(i, 3)) < 40)
                continue;
            cv::Mat aligned, feature;
            recognizer->alignCrop(bgr, boxes.row(i), aligned);
            recognizer->feature(aligned, feature);
            Feature vector;
            if (feature.type() != CV_32F || feature.total() != vector.size() || !feature.isContinuous())
                throw std::runtime_error("Unexpected SFace output");
            std::copy_n(feature.ptr<float>(), vector.size(), vector.begin());
            result.push_back(vector);
        }
        return result;
    }
};
} // namespace

std::unique_ptr<Inference> openCvFaces(std::string yunet, std::string sface)
{
    return std::make_unique<OpenCvFaces>(std::move(yunet), std::move(sface));
}
} // namespace theatre::scene
