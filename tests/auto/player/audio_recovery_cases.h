    void automaticPcmRecovery()
    {
        struct RecordingIo : Fake {
            QStringList changes;
            bool write(const char *key, const QString &value)
            {
                changes.append(QString::fromLatin1(key) + '=' + value);
                return Fake::write(key, value);
            }
        };
        for (bool encoded : {false, true}) {
            RecordingIo io;
            io.values["audio-device"] = "wasapi/headset";
            io.values["aid"] = "17";
            MpvOutput::Policy policy;
            auto request = receiver;
            if (!encoded)
                request.codecs.clear();
            policy.configure(request);
            QVERIFY(policy.sync(io, true)["deviceSelected"].toBool());
            io.changes.clear();
            io.endpoints.clear();
            io.values["current-ao"] = "";
            policy.refreshDevices();
            const auto lost = policy.sync(io, true);
            QVERIFY(!lost["audioAccepted"].toBool());
            QStringList expected{"audio-device=auto", "aid=no", "aid=17"};
            if (encoded)
                expected = {"aid=no", "audio-spdif=", "audio-device=auto", "aid=17"};
            QCOMPARE(io.changes, expected);
            policy.refreshDevices();
            policy.sync(io, true);
            QCOMPARE(io.changes, expected);
            io.endpoints[receiver.device] = "Receiver";
            io.values["current-ao"] = "wasapi";
            policy.refreshDevices();
            QVERIFY(!policy.sync(io, true)["audioAccepted"].toBool());
            if (encoded) {
                policy.configure(receiver);
                QVERIFY(policy.sync(io, true)["audioAccepted"].toBool());
            }
        }
    }

    void pcmRecoveryGuards()
    {
        for (bool loaded : {false, true}) {
            Fake io;
            MpvOutput::Policy policy;
            policy.configure({"default", receiver.device, {}});
            policy.sync(io, loaded);
            if (loaded)
                io.values["aid"] = "no";
            io.endpoints.clear();
            policy.refreshDevices();
            const int before = io.writes;
            policy.sync(io, loaded);
            QCOMPARE(io.read("audio-device"), "auto");
            QCOMPARE(io.writes, before + 1);
        }
    }
