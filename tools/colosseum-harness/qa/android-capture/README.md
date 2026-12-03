# Colosseum Android Capture

This Windows QA launcher saves screenshots and recordings directly to the laptop from an Android phone connected over USB debugging. Place all three files in the same folder and double-click **Android Capture.bat**.

If the window reports that scrcpy is missing, run `winget install --id Genymobile.scrcpy -e` in PowerShell, then reopen the launcher. The scrcpy package includes ADB. Screenshots work with ADB alone.

1. Plug in the OnePlus or Nokia T20, unlock it, and approve USB debugging if prompted. Click **Refresh** and choose the phone.
2. Click **Screenshot**. **Open screenshots folder** opens `Pictures\Colosseum`, where the launcher saves `Android_<device>_<timestamp>.png`.
3. Click **Start recording**, then perform the steps on the phone. On Android 11, unlock the phone before starting. Android 11 and newer can capture phone playback audio. On Android 13 and newer, supported apps can keep playing audio on the phone while it is recorded. Older Android versions produce video only.
4. Click **Stop recording** and wait for **Video saved**. Open `Videos\Colosseum` using **Open videos folder**, then play the MP4 to check the picture and sound. Closing the read-only mirror window also stops the recording and finalizes the file.

Android or individual apps may block audio capture. See the [scrcpy audio guide](https://github.com/Genymobile/scrcpy/blob/master/doc/audio.md).

For a terminal check, run `powershell -File android-capture.ps1 -ListDevices`. In an interactive Windows session, `-SelfTest -Serial <adb-serial>` takes a screenshot and saves a short recording of the selected test device.
