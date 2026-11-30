import QtQuick
import QtTest
import "../../qml/audiobook" as Audiobook

TestCase {
    id: testCase
    name: "AudiobookSeriesLabel"
    when: windowShown
    visible: true
    width: 1280
    height: 720
    Component {
        id: component
        Audiobook.AudiobookBookPage { width: 1280; height: 720 }
    }
    function test_catalogueSeriesClassification() {
        const page = createTemporaryObject(component, testCase, {
            work: { id: "darkly-dreaming-dexter", title: "Darkly Dreaming Dexter",
                    authors: ["Jeff Lindsay"] }
        });
        verify(page !== null);
        const label = findChild(page, "audiobookSeriesLabel");
        verify(label !== null);
        compare(label.text, "");
        compare(label.visible, false);
        compare(page.primary.label, "Download");

        // A pending/failed work lookup can leave a pin or download fallback.
        page.work = { id: "darkly-dreaming-dexter", title: "Darkly Dreaming Dexter", series: null };
        compare(label.text, "");
        compare(label.visible, false);
        page.work = { id: "darkly-dreaming-dexter", title: "Darkly Dreaming Dexter", series: "" };
        compare(label.text, "");
        compare(label.visible, false);

        // The work result can arrive before the separate series shelf query.
        page.work = { id: "darkly-dreaming-dexter", title: "Darkly Dreaming Dexter",
            series: [{ id: "dexter", name: "Dexter", numberText: "1", positionSort: 1 }] };
        verify(label.visible);
        verify(label.text.startsWith("DEXTER"));
        verify(label.text.endsWith("BOOK 1"));
        compare(page.hasSeries, false);
        page.seriesWorks = [{ id: "darkly-dreaming-dexter", title: "Darkly Dreaming Dexter",
            numberText: "1", positionSort: 1 }];
        compare(page.hasSeries, true);
        verify(label.text.endsWith("BOOK 1"));

        // Only an explicit empty membership list warrants the standalone label.
        page.work = { id: "standalone", title: "Standalone", series: [] };
        compare(label.text, "STANDALONE AUDIOBOOK");
        verify(label.visible);
        page.work = { id: "unknown", title: "Unknown" };
        compare(label.text, "");
        compare(label.visible, false);
        page.localRecordingContext = true;
        compare(label.text, "LOCAL AUDIOBOOK");
        verify(label.visible);
    }
}
