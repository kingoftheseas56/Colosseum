#include "FeriaBrowserPolicy.h"

#if defined(Q_MOC_RUN) || (defined(Q_OS_WIN) && defined(_MSC_VER))
#include <QtCore/qt_windows.h>
#include <sapi.h>
#include <wrl/client.h>

#include <QTextBoundaryFinder>
#include <QTimer>
#include <algorithm>

namespace {
using Microsoft::WRL::ComPtr;

// The owning WebEngine view, reader UI and speech controller all live on
// the GUI thread. No web page receives a reference to this object.
class ReaderVoice final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QStringList voices READ voices CONSTANT)
    Q_PROPERTY(bool paused READ paused NOTIFY changed)
    Q_PROPERTY(bool active READ active NOTIFY changed)
    Q_PROPERTY(int position READ position NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)
#ifdef FERIA_TEST_CONTROLS
    Q_PROPERTY(qulonglong bytesRendered READ bytesRendered NOTIFY changed)
#endif
public:
    explicit ReaderVoice(QObject *parent) : QObject(parent)
    {
        const auto com = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
        m_ownsCom = SUCCEEDED(com);
        if (!m_ownsCom && com != RPC_E_CHANGED_MODE) return;
        // Enumerate installed Microsoft desktop voices in the local SAPI
        // category. Never send page contents to an online TTS service.
        ComPtr<ISpObjectTokenCategory> category;
        ComPtr<IEnumSpObjectTokens> tokens;
        if (FAILED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(&category)))
            || FAILED(category->SetId(SPCAT_VOICES, FALSE))
            || FAILED(category->EnumTokens(L"Vendor=Microsoft", nullptr, &tokens))) return;
        ComPtr<ISpObjectToken> token;
        while (m_tokens.size() < 64 && tokens->Next(1, &token, nullptr) == S_OK) {
            LPWSTR text = nullptr;
            if (FAILED(token->GetStringValue(nullptr, &text))) continue;
            auto name = QString::fromWCharArray(text).trimmed();
            CoTaskMemFree(text);
            if (name.isEmpty()) continue;
            m_tokens.append(token);
            m_names.append(name.remove(QStringLiteral("Microsoft ")).replace(
                QStringLiteral(" Desktop - "), QStringLiteral(" · ")).left(150));
        }
        m_poll.setInterval(65);
        connect(&m_poll, &QTimer::timeout, this, &ReaderVoice::check);
    }
    ~ReaderVoice() override
    {
        purge();
        m_tokens.clear();
        if (m_ownsCom) CoUninitialize();
    }
    QStringList voices() const { return m_names; }
    bool active() const { return m_index >= 0; }
    bool paused() const { return m_paused; }
    int position() const { return m_index + 1; }
    int count() const { return int(m_sentences.size()); }
    Q_INVOKABLE void start(const QString &text, int begin, int end, int voice, int rate)
    {
        reset();
        if (begin < 0 || end <= begin || end > text.size() || text.size() > 310000
            || voice < 0 || voice >= m_tokens.size()) return fail();
        m_text = text.mid(begin, end - begin);
#ifdef FERIA_TEST_CONTROLS
        m_bytes = 0;
#endif
        m_base = begin;
        m_voice = voice;
        m_rate = std::clamp(rate, -6, 6);
        // Keep the highlight in TextEdit UTF-16 coordinates, even across
        // non-Latin text. Bound the amount of work queued to the synthesizer.
        QTextBoundaryFinder sentences(QTextBoundaryFinder::Sentence, m_text);
        qsizetype first = 0;
        for (auto last = sentences.toNextBoundary(); last != -1; last = sentences.toNextBoundary()) {
            while (first < last) {
                while (first < last && m_text[first].isSpace()) ++first;
                if (first == last) break;
                auto limit = std::min(last, first + 400);
                if (limit < last) {
                    auto cut = limit;
                    while (cut > first + 200 && !m_text[cut].isSpace()) --cut;
                    if (cut > first + 200) limit = cut;
                    if (m_text[limit].isLowSurrogate()) --limit;
                }
                auto stop = limit;
                while (stop > first && m_text[stop - 1].isSpace()) --stop;
                if (stop > first) m_sentences.append(Range{int(first), int(stop)});
                first = limit;
            }
        }
        if (m_sentences.isEmpty()) return fail();
        m_index = 0;
        play();
    }
    Q_INVOKABLE void togglePause()
    {
        if (!active()) return;
        if (!m_paused) {
            if (!m_speech || FAILED(m_speech->Pause())) return fail();
            m_poll.stop();
            m_paused = true;
        } else {
            m_paused = false;
            if (!m_speech) return play();
            if (FAILED(m_speech->Resume())) return fail();
            m_poll.start();
        }
        emit changed();
    }
    Q_INVOKABLE void step(int direction)
    {
        if (!active() || (direction != -1 && direction != 1)) return;
        const int next = m_index + direction;
        if (next < 0 || next >= count()) return;
        purge();
        m_index = next;
        play();
    }
    Q_INVOKABLE void selectVoice(int index)
    {
        if (!active() || index < 0 || index >= m_tokens.size() || m_voice == index) return;
        purge();
        m_voice = index;
        play();
    }
    Q_INVOKABLE void setRate(int rate)
    {
        m_rate = std::clamp(rate, -6, 6);
        if (m_speech && FAILED(m_speech->SetRate(m_rate))) fail();
    }
    Q_INVOKABLE void stop() { reset(); emit changed(); }
    Q_INVOKABLE void discard() { reset(); deleteLater(); }

signals:
    void changed();
    void highlight(int from, int to);
    void failed();

private:
    struct Range { int first; int last; };
    void purge()
    {
        m_poll.stop();
        if (m_speech) {
            m_speech->Speak(nullptr, SPF_PURGEBEFORESPEAK, nullptr);
            m_speech.Reset();
#ifdef FERIA_TEST_CONTROLS
            m_output.Reset();
#endif
        }
    }
    void reset()
    {
        purge();
        m_text.clear();
        m_sentences.clear();
        m_index = -1;
        m_paused = false;
    }
    void fail()
    {
        stop();
        emit failed();
    }

#ifdef FERIA_TEST_CONTROLS
    // Exercise the installed synthesizer without sending test passages to
    // the user's audio device or to disk. Each utterance has its own sink.
    bool useMemoryStream()
    {
        ComPtr<ISpStream> sink;
        if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &m_output))
            || FAILED(CoCreateInstance(CLSID_SpStream, nullptr, CLSCTX_INPROC_SERVER,
                                       IID_PPV_ARGS(&sink)))) return false;
        WAVEFORMATEX format = {WAVE_FORMAT_PCM, 1, 22050, 44100, 2, 16, 0};
        return SUCCEEDED(sink->SetBaseStream(m_output.Get(), SPDFID_WaveFormatEx, &format))
            && SUCCEEDED(m_speech->SetOutput(sink.Get(), TRUE));
    }
    qulonglong bytesRendered() const { return m_bytes; }
    qulonglong m_bytes = 0;
    ComPtr<IStream> m_output;
#endif
    void play()
    {
        const auto range = m_sentences.at(m_index);
        if (!m_paused) {
            if (!m_speech && FAILED(CoCreateInstance(CLSID_SpVoice, nullptr, CLSCTX_INPROC_SERVER,
                                                     IID_PPV_ARGS(&m_speech)))) return fail();
#ifdef FERIA_TEST_CONTROLS
            if (!useMemoryStream()) return fail();
#endif
            const QString section = m_text.mid(range.first, range.last - range.first);
            // Markup in the article must never be interpreted as speech XML.
            if (FAILED(m_speech->SetVoice(m_tokens.at(m_voice).Get()))
                || FAILED(m_speech->SetRate(m_rate))
                || FAILED(m_speech->Speak(reinterpret_cast<LPCWSTR>(section.utf16()),
                                          SPF_ASYNC | SPF_IS_NOT_XML, nullptr))) return fail();
            m_poll.start();
        }
        emit changed();
        emit highlight(m_base + range.first, m_base + range.last);
    }
    void check()
    {
        if (!m_speech || !active() || m_paused) return;
        const auto result = m_speech->WaitUntilDone(0);
        if (result == S_FALSE) return;
        if (FAILED(result)) return fail();
#ifdef FERIA_TEST_CONTROLS
        STATSTG stats{};
        if (m_output && SUCCEEDED(m_output->Stat(&stats, STATFLAG_NONAME)))
            m_bytes += stats.cbSize.QuadPart;
#endif
        if (++m_index == count()) return stop();
        play();
    }

    bool m_ownsCom = false;
    QList<ComPtr<ISpObjectToken>> m_tokens;
    ComPtr<ISpVoice> m_speech;
    QStringList m_names;
    QTimer m_poll;
    QString m_text;
    QList<Range> m_sentences;
    int m_base = 0;
    int m_index = -1;
    int m_voice = 0;
    int m_rate = 0;
    bool m_paused = false;
};
}

#include "FeriaReaderVoice.moc"
#endif

QObject *FeriaBrowserPolicy::createReaderVoice(QObject *view) const
{
#if defined(Q_OS_WIN) && defined(_MSC_VER)
    if (view && m_runtime->hasView(view) && view->property("documentReady").toBool()
        && !view->property("closingSession").toBool() && view->property("visible").toBool())
        return new ReaderVoice(view);
#else
    Q_UNUSED(view)
#endif
    return nullptr;
}
