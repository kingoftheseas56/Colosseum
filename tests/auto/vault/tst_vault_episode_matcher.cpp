#include "engine/VaultEpisodeMatcher.h"

#include <QtTest>

namespace {

QVariantMap episode(int season, int number, const QString& name, int day)
{
    return {
        {QStringLiteral("id"), QStringLiteral("tt1:%1:%2").arg(season).arg(number)},
        {QStringLiteral("season"), season},
        {QStringLiteral("episode"), number},
        {QStringLiteral("name"), name},
        {QStringLiteral("released"), QStringLiteral("2020-01-%1T00:00:00.000Z").arg(day, 2, 10, QLatin1Char('0'))},
    };
}

QVariantList catalogue()
{
    return {
        episode(0, 1, QStringLiteral("The Special"), 10),
        episode(1, 1, QStringLiteral("Departure"), 1),
        episode(1, 2, QStringLiteral("Test of Tests"), 2),
        episode(2, 1, QStringLiteral("Dawn"), 3),
        episode(2, 2, QStringLiteral("Rain"), 4),
        episode(2, 3, QStringLiteral("River"), 5),
        episode(2, 4, QStringLiteral("Reunion"), 6),
    };
}

QStringList decisions(const QStringList& paths, const QVariantList& videos = catalogue())
{
    QStringList result;
    const auto matches = VaultEpisodeMatcher::matchEpisodes(paths, QStringLiteral("tt1"),
                                                            QStringLiteral("Example Show"), videos);
    for (const auto& match : matches) {
        result.append(match.matched
                          ? QStringLiteral("%1:%2").arg(match.season).arg(match.episode)
                          : QString());
    }
    return result;
}

QStringList completeSequence()
{
    return {
        QStringLiteral("Example Show/Arc 2/Example Show 6.mkv"),
        QStringLiteral("Example Show/Arc 1/Example Show 1.mkv"),
        QStringLiteral("Example Show/Arc 1/Example Show 3.mkv"),
        QStringLiteral("Example Show/Arc 1/Example Show 2.mkv"),
        QStringLiteral("Example Show/Arc 2/Example Show 5.mkv"),
        QStringLiteral("Example Show/Arc 2/Example Show 4.mkv"),
    };
}

} // namespace

class tst_vault_episode_matcher : public QObject
{
    Q_OBJECT

private slots:
    void explicitSlotUnderstandsShowNameAndReleaseTags()
    {
        const QStringList paths{
            QStringLiteral("Example Show/Season 1/S01E01 Example Show - Departure.avi"),
            QStringLiteral("Example Show/Season 1/1x02 - Test of Tests[ripper].avi"),
            QStringLiteral("Example Show/Season 2/[ripper] Example Show S02E02 - Rain 1080p WEBRip.mkv"),
            QStringLiteral("Example Show/S00E01 - The Special.avi"),
        };

        const QStringList expected{
            QStringLiteral("1:1"), QStringLiteral("1:2"), QStringLiteral("2:2"), QStringLiteral("0:1"),
        };
        QCOMPARE(decisions(paths), expected);
    }

    void compactEpisodeCodesRequireAgreeingTitles()
    {
        auto videos = catalogue();
        videos.append(episode(1, 3, QStringLiteral("Kevin's Big Score"), 7));
        const QStringList paths{
            QStringLiteral("Example Show/Example Show - 103 - Kevins Big Score.avi"),
            QStringLiteral("Example Show/Example Show - 103 - Kevins Big Score.mkv"),
            QStringLiteral("Example Show/Example Show 202 - Rain [Release].mkv"),
            QStringLiteral("Example Show/Example Show - 103 - Departure.avi"),
            QStringLiteral("Example Show/Example Show 103.avi"),
            QStringLiteral("Example Show/Other Show 103 - Kevins Big Score.avi"),
            QStringLiteral("Example Show/Example Show 103 & 104 - Kevins Big Score.avi"),
            QStringLiteral("Example Show/Example Show 103-104 - Kevins Big Score.avi"),
            QStringLiteral("Example Show/Example Show 103 - Kevins Big Score (OVA).avi"),
            QStringLiteral("Example Show/Example Show 2020 - Rain.avi"),
            QStringLiteral("Example Show/Example Show 720p - Rain.avi"),
            QStringLiteral("Example Show/Example Show 1920x1080 - Rain.avi"),
        };
        QStringList expected{QStringLiteral("1:3"), QStringLiteral("1:3"), QStringLiteral("2:2")};
        expected.append(QStringList(9, QString()));
        QCOMPARE(decisions(paths, videos), expected);
    }

    void catalogueTitleFormsRequireAnAgreeingExplicitSlot()
    {
        const QVariantList videos{
            episode(1, 1, QStringLiteral("Arc of Storms, Chapter I: The First Storm"), 1),
            episode(1, 2, QStringLiteral("The Second Storm (1)"), 2),
            episode(1, 3, QStringLiteral("The Second Storm (2)"), 3),
            episode(1, 4, QStringLiteral("The First Storm"), 4),
            episode(1, 5, QStringLiteral("Annual Story (2020)"), 6),
            episode(2, 1, QStringLiteral("Arc of Rain, Chapter I: The First Rain"), 5),
        };
        const QStringList paths{
            QStringLiteral("Example Show/S02E01 - The First Rain.mkv"),
            QStringLiteral("Example Show/S01E02 - The Second Storm, Part One.mkv"),
            QStringLiteral("Example Show/S01E03 - The Second Storm (Part 2).mkv"),
            QStringLiteral("Example Show/S01E03 - The Second Storm, Part One.mkv"),
            QStringLiteral("Example Show/S01E01 - The First Storm.mkv"),
            QStringLiteral("Example Show/S02E01-02 - The First Rain.mkv"),
            QStringLiteral("Example Show/S01E05 - Annual Story Part 2020.mkv"),
            QStringLiteral("Example Show/The First Rain.mkv"),
        };
        const QStringList expected{
            QStringLiteral("2:1"), QStringLiteral("1:2"), QStringLiteral("1:3"),
            QString(), QString(), QString(), QString(), QString(),
        };
        QCOMPARE(decisions(paths, videos), expected);
    }

    void videoTagsAreNotEpisodeMarkers()
    {
        const QStringList paths{
            QStringLiteral("Example.Show.S01E01.x264.mkv"),
            QStringLiteral("Example Show S01E01 1920x1080.mkv"),
            QStringLiteral("Example Show S01E01 1080p S01E02.mkv"),
        };
        QCOMPARE(decisions(paths), (QStringList{QStringLiteral("1:1"), QStringLiteral("1:1"), QString()}));
    }

    void continuedSeasonNumberingRequiresTwoTitleWitnesses()
    {
        const QString folder = QStringLiteral("Example Show/Season 2/");
        const QStringList paths{
            folder + QStringLiteral("S2E3 Example Show - Reunion.avi"),
            folder + QStringLiteral("S2E5 Example Show - Rain.avi"),
            folder + QStringLiteral("S2E6 Example Show - Dawn.avi"),
            folder + QStringLiteral("S2E4 Example Show - The Wrong Title.avi"),
        };

        const QStringList expected{
            QStringLiteral("2:4"), QStringLiteral("2:2"), QStringLiteral("2:1"), QString(),
        };
        QCOMPARE(decisions(paths), expected);
        QCOMPARE(decisions({paths.first()}), QStringList(1, QString()));
    }

    void continuedNumberingDoesNotCrossFoldersOrOverrideMixedNumbers()
    {
        const QString folder = QStringLiteral("Example Show/Season 2/");
        const QStringList conflicts{
            folder + QStringLiteral("S2E3 - Reunion.avi"),
            folder + QStringLiteral("S2E5 - Rain.avi"),
            folder + QStringLiteral("S2E6 - River.avi"),
        };

        const QStringList splitFolders{
            conflicts.at(0), conflicts.at(1), QStringLiteral("Another folder/S2E6 - River.avi"),
        };
        QCOMPARE(decisions(splitFolders), QStringList(3, QString()));

        QStringList mixed = conflicts;
        mixed.prepend(folder + QStringLiteral("S2E1 - Dawn.avi"));
        const QStringList expected{QStringLiteral("2:1"), QString(), QString(), QString()};
        QCOMPARE(decisions(mixed), expected);
    }

    void completeSeriesNumberingIgnoresSpecialsAndPreservesInputOrder()
    {
        const QStringList expected{
            QStringLiteral("2:4"), QStringLiteral("1:1"), QStringLiteral("2:1"),
            QStringLiteral("1:2"), QStringLiteral("2:3"), QStringLiteral("2:2"),
        };
        QCOMPARE(decisions(completeSequence()), expected);
    }

    void partialOrDuplicateNumberingDoesNotProveSeriesOrder()
    {
        QStringList paths = completeSequence();
        paths.removeLast();
        QCOMPARE(decisions(paths), QStringList(5, QString()));

        paths = completeSequence();
        paths.append(QStringLiteral("Example Show/Another folder/Example Show 3.mkv"));
        QCOMPARE(decisions(paths), QStringList(7, QString()));
    }

    void absoluteNumberingRequiresContiguousChronologicalCatalogue()
    {
        auto videos = catalogue();
        auto dawn = videos.at(3).toMap();
        dawn.insert(QStringLiteral("released"), QStringLiteral("2020-01-09T00:00:00.000Z"));
        videos[3] = dawn;
        QCOMPARE(decisions(completeSequence(), videos), QStringList(6, QString()));

        videos = catalogue();
        videos.removeAt(4);
        QCOMPARE(decisions(completeSequence(), videos), QStringList(6, QString()));
    }

    void otherShowsMultipartFilesAndConflictingTitlesStayLocal()
    {
        const QStringList paths{
            QStringLiteral("Example Show/Season 1/Other Show S01E01 - Departure.avi"),
            QStringLiteral("Example Show/Season 1/S01E01E02.avi"),
            QStringLiteral("Example Show/Season 1/S01E01-S01E02 Departure.avi"),
            QStringLiteral("Example Show/Season 1/S01E01 - Unrelated Title.avi"),
            QStringLiteral("Example Show/Season 1/S01E01 - Departure (OVA).avi"),
            QStringLiteral("Example Show/Episodes/Episode 4.5 - Reunion.mp4"),
        };
        QCOMPARE(decisions(paths), QStringList(6, QString()));
    }

    void uniqueTitlesNormalizeAndSpecialsStayInSeasonZero()
    {
        auto videos = catalogue();
        videos.append(episode(2, 5, QStringLiteral("Café & Soleil"), 7));
        videos.append(episode(2, 6, QStringLiteral("The Special"), 8));

        const QStringList paths{
            QStringLiteral("Example Show/Season 1/02. Departure.avi"),
            QStringLiteral("Example Show/Episodes/Episode 4.5 - The Special (OVA).mp4"),
            QStringLiteral("Example Show/Cafe and Soleil.mkv"),
            QStringLiteral("Example Show/The Special.mkv"),
            QStringLiteral("Example Show/Episode 2 - Dawn.mkv"),
        };
        const QStringList expected{
            QStringLiteral("1:1"), QStringLiteral("0:1"), QStringLiteral("2:5"), QString(), QString(),
        };
        QCOMPARE(decisions(paths, videos), expected);
    }

    void sharpSUsesFullCaseFolding()
    {
        const QVariantList videos{
            episode(1, 1, QStringLiteral("Straße"), 1),
            episode(1, 2, QStringLiteral("RAẞ"), 2),
        };
        const QStringList paths{
            QStringLiteral("STRASSE.mkv"),
            QStringLiteral("RASS.mkv"),
        };
        const QStringList expected{QStringLiteral("1:1"), QStringLiteral("1:2")};
        QCOMPARE(decisions(paths, videos), expected);
    }

    void episodeTitleMustConsumeTheWholeStem()
    {
        const QStringList paths{QStringLiteral("Episode 1 - Departure\n.mp4")};
        QCOMPARE(decisions(paths), QStringList(1, QString()));
    }

    void singleRegularSeasonCanUseSeriesNumber()
    {
        const QVariantList videos{
            episode(0, 1, QStringLiteral("The Special"), 10),
            episode(1, 1, QStringLiteral("Departure"), 1),
            episode(1, 2, QStringLiteral("Test of Tests"), 2),
        };
        const QStringList paths{
            QStringLiteral("Example Show [ripper]/[ripper] Example Show - 02 [1080p].mkv"),
            QStringLiteral("Example Show/Example Show 02.mkv"),
        };
        const QStringList expected{QString(), QStringLiteral("1:2")};
        QCOMPARE(decisions(paths, videos), expected);
    }

    void duplicateAndNoncanonicalSlotsStayLocal()
    {
        auto videos = catalogue();
        videos.append(videos.first());
        auto foreign = episode(3, 1, QStringLiteral("Foreign Title"), 12);
        foreign.insert(QStringLiteral("id"), QStringLiteral("tt2:3:1"));
        videos.append(foreign);
        auto malformed = episode(3, 2, QStringLiteral("Malformed Title"), 13);
        malformed.insert(QStringLiteral("season"), QStringLiteral("3"));
        videos.append(malformed);

        const QStringList paths{
            QStringLiteral("Example Show/S00E01.mkv"),
            QStringLiteral("Example Show/Foreign Title.mkv"),
            QStringLiteral("Example Show/Malformed Title.mkv"),
            QStringLiteral("Example Show/S01E01.mkv"),
        };
        const QStringList expected{QString(), QString(), QString(), QStringLiteral("1:1")};
        QCOMPARE(decisions(paths, videos), expected);
    }
};

QTEST_GUILESS_MAIN(tst_vault_episode_matcher)
#include "tst_vault_episode_matcher.moc"
