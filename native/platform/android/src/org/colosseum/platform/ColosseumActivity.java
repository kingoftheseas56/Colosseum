package org.colosseum.platform;

import android.content.Intent;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.FrameLayout;
import org.qtproject.qt.android.bindings.QtActivity;

public final class ColosseumActivity extends QtActivity {
    private final PlayerOrientationRequest playerOrientation = new PlayerOrientationRequest();
    private long backBridgeHandle;
    private Object backCallback;
    private boolean playbackBrightnessOwned;
    private float previousWindowBrightness;
    private QtSurfaceRedrawGate surfaceRedrawGate;
    private QtLayoutSizeResync layoutSizeResync;
    private final Handler rotationHandler = new Handler(Looper.getMainLooper());
    private final Runnable rotationTimeout = this::hideRotationSheet;
    private View rotationSheet;
    private int lastOrientation = Configuration.ORIENTATION_UNDEFINED;
    private long rotationStartToken;
    private static native void nativeBackGesture(long handle, int phase, float progress, int edge);
    private static native void nativePlaybackBrightness(long handle, float value);
    private static native void nativeFontScale(long handle, float value);

    public void setPlayerLandscape(boolean enabled) {
        final int current = getRequestedOrientation();
        final int requested = playerOrientation.update(enabled, current);
        if (requested != current) setRequestedOrientation(requested);
    }

    @Override public void onResume() {
        super.onResume();
        if (layoutSizeResync != null) layoutSizeResync.onFocusOrResume();
        if (playerOrientation.active()) setPlayerLandscape(true);
    }

    public void beginPlaybackBrightness() {
        if (!playbackBrightnessOwned) {
            previousWindowBrightness = getWindow().getAttributes().screenBrightness;
            playbackBrightnessOwned = true;
        }
        float level = getWindow().getAttributes().screenBrightness;
        if (level < 0f) level = android.provider.Settings.System.getInt(getContentResolver(),
            android.provider.Settings.System.SCREEN_BRIGHTNESS, 128) / 255f;
        if (backBridgeHandle != 0) nativePlaybackBrightness(backBridgeHandle, level);
    }

    public void setPlaybackBrightness(float value) {
        if (!playbackBrightnessOwned) beginPlaybackBrightness();
        android.view.WindowManager.LayoutParams attributes = getWindow().getAttributes();
        attributes.screenBrightness = Math.max(0.01f, Math.min(1f, value));
        getWindow().setAttributes(attributes);
    }

    public void restorePlaybackBrightness() {
        if (!playbackBrightnessOwned) return;
        android.view.WindowManager.LayoutParams attributes = getWindow().getAttributes();
        attributes.screenBrightness = previousWindowBrightness;
        getWindow().setAttributes(attributes);
        playbackBrightnessOwned = false;
    }

    // Called on Android's UI thread only after the Qt Runtime exists. Do not synthesize a
    // KEYCODE_BACK: that would dispatch the same gesture again through Qt's legacy path.
    public void setBackBridgeHandle(long handle) {
        if (surfaceRedrawGate != null) surfaceRedrawGate.setBridgeHandle(handle);
        if (handle != 0) nativeFontScale(handle, getResources().getConfiguration().fontScale);
        if (Build.VERSION.SDK_INT < 33) { backBridgeHandle = handle; return; }
        if (backCallback != null) BackApi33.remove(this, backCallback);
        backCallback = null;
        backBridgeHandle = handle;
        if (handle != 0) backCallback = BackApi33.install(this);
    }

    private void sendBack(int phase, float progress, int edge) {
        if (backBridgeHandle != 0)
            nativeBackGesture(backBridgeHandle, phase, progress, edge);
    }

    private static class BackApi33 {
        static Object install(ColosseumActivity host) {
            android.window.OnBackInvokedCallback callback = Build.VERSION.SDK_INT >= 34
                ? BackApi34.create(host) : () -> host.sendBack(3, 1f, 0);
            // The IME has higher priority, so its Back continues to dismiss just the keyboard.
            host.getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
            return callback;
        }
        static void remove(ColosseumActivity host, Object callback) {
            host.getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(
                (android.window.OnBackInvokedCallback) callback);
        }
    }

    private static class BackApi34 {
        static android.window.OnBackInvokedCallback create(ColosseumActivity host) {
            return new android.window.OnBackAnimationCallback() {
                @Override public void onBackStarted(android.window.BackEvent event) {
                    host.sendBack(0, event.getProgress(), event.getSwipeEdge());
                }
                @Override public void onBackProgressed(android.window.BackEvent event) {
                    host.sendBack(1, event.getProgress(), event.getSwipeEdge());
                }
                @Override public void onBackCancelled() { host.sendBack(2, 0f, 0); }
                @Override public void onBackInvoked() { host.sendBack(3, 1f, 0); }
            };
        }
    }

    @Override public void onCreate(Bundle state) {
        configureDesktopScale();
        super.onCreate(state);
        // Ask Android to crossfade instead of stretching the old frame while Qt relays out.
        android.view.WindowManager.LayoutParams attributes = getWindow().getAttributes();
        attributes.rotationAnimation = android.view.WindowManager.LayoutParams.ROTATION_ANIMATION_CROSSFADE;
        getWindow().setAttributes(attributes);
        surfaceRedrawGate = new QtSurfaceRedrawGate(this);
        layoutSizeResync = new QtLayoutSizeResync(this);
        lastOrientation = getResources().getConfiguration().orientation;
        // Attach to the decor so Qt can replace its content without replacing the sheet.
        View decor = getWindow().getDecorView();
        if (decor instanceof FrameLayout) {
            rotationSheet = new View(this);
            rotationSheet.setBackgroundColor(0xff05060a); // qml/Main.qml: win.color
            rotationSheet.setClickable(true); // Consume touches, but never take focus.
            rotationSheet.setFocusable(false);
            rotationSheet.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            rotationSheet.setVisibility(View.GONE);
            ((FrameLayout) decor).addView(rotationSheet, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        }
        DownloadService.handleIntent(getIntent());
    }

    @SuppressWarnings("deprecation")
    private void configureDesktopScale() {
        android.util.DisplayMetrics metrics = new android.util.DisplayMetrics();
        getWindowManager().getDefaultDisplay().getMetrics(metrics);
        int[] drawable = Build.VERSION.SDK_INT >= 30
            ? DesktopBoundsApi30.read(this)
            : new int[] {metrics.widthPixels, metrics.heightPixels, metrics.widthPixels, metrics.heightPixels};
        int width = Math.max(drawable[0], drawable[1]);
        int height = Math.min(drawable[0], drawable[1]);
        // Keep desktop size when the canvas fits; preserve the fitted phone composition otherwise.
        // The non-persistent colosseum_visual_zoom extra still overrides either default (0.9-1.6).
        float baselineScale = DesktopPresentationScale.forBounds(width, height, metrics.density);
        float visualZoom = DesktopPresentationScale.defaultVisualZoom(baselineScale);
        Intent launchIntent = getIntent();
        if (launchIntent != null) {
            float requestedZoom = launchIntent.getFloatExtra("colosseum_visual_zoom", visualZoom);
            if (Float.isFinite(requestedZoom) && requestedZoom >= 0.9f && requestedZoom <= 1.6f) {
                visualZoom = requestedZoom;
            }
        }
        float scale = baselineScale * visualZoom;
        try {
            android.system.Os.setenv("QT_SCALE_FACTOR", Float.toString(scale), true);
            // Keep Qt fields in-app; Gboard's fullscreen extracted editor can lose sync.
            android.system.Os.setenv("QT_ANDROID_NO_FULLSCREEN_KEYBOARD", "1", true);
        } catch (android.system.ErrnoException error) {
            throw new IllegalStateException("Could not establish the desktop presentation scale", error);
        }
        android.util.Log.i("ColosseumPresentation", "startup window=" + drawable[2] + "x" + drawable[3]
            + " drawable=" + drawable[0] + "x" + drawable[1] + " landscape-reference=" + width + "x" + height
            + " density=" + metrics.density + " baselineScale=" + baselineScale
            + " visualZoom=" + visualZoom + " scale=" + scale
            + (Build.VERSION.SDK_INT >= 30 ? " cutout-aware" : " legacy-app-metrics; verify cutout geometry"));
    }

    private static final class DesktopBoundsApi30 {
        static int[] read(ColosseumActivity activity) {
            android.view.WindowMetrics metrics = activity.getWindowManager().getCurrentWindowMetrics();
            android.graphics.Rect bounds = metrics.getBounds();
            android.graphics.Insets cutout = metrics.getWindowInsets()
                .getInsetsIgnoringVisibility(android.view.WindowInsets.Type.displayCutout());
            return new int[] {Math.max(0, bounds.width() - cutout.left - cutout.right),
                Math.max(0, bounds.height() - cutout.top - cutout.bottom), bounds.width(), bounds.height()};
        }
    }

    // Qt's keyboard rectangle can move below the docked IME when its input
    // connection is replaced between fields. Read the current Android insets.
    public int dockedKeyboardTop() {
        if (Build.VERSION.SDK_INT < 30) return -1;
        android.view.WindowInsets insets = getWindow().getDecorView().getRootWindowInsets();
        int type = android.view.WindowInsets.Type.ime();
        if (insets == null || !insets.isVisible(type)) return -1;
        int bottom = insets.getInsets(type).bottom;
        return bottom > 0 ? getWindowManager().getCurrentWindowMetrics().getBounds().height() - bottom : -1;
    }

    @Override public void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        DownloadService.handleIntent(intent);
    }

    @Override public void onConfigurationChanged(Configuration configuration) {
        int orientation = configuration.orientation;
        if ((orientation == Configuration.ORIENTATION_PORTRAIT
                || orientation == Configuration.ORIENTATION_LANDSCAPE)
                && orientation != lastOrientation) {
            boolean hadOrientation = lastOrientation != Configuration.ORIENTATION_UNDEFINED;
            lastOrientation = orientation;
            if (hadOrientation && rotationSheet != null && !isInPictureInPictureMode()) {
                // Cover before Qt handles the turn. A redraw from before this flip (even
                // one with the right shape after a quick turn back) must not uncover it.
                rotationStartToken = surfaceRedrawGate.latestRequestedToken();
                rotationSheet.setVisibility(View.VISIBLE);
                rotationHandler.removeCallbacks(rotationTimeout);
                rotationHandler.postDelayed(rotationTimeout, 1500);
            }
        }
        super.onConfigurationChanged(configuration);
        if (backBridgeHandle != 0) nativeFontScale(backBridgeHandle, configuration.fontScale);
    }

    private void hideRotationSheet() {
        rotationHandler.removeCallbacks(rotationTimeout);
        if (rotationSheet != null) rotationSheet.setVisibility(View.GONE);
    }

    @Override public void onPictureInPictureModeChanged(boolean inPip, Configuration configuration) {
        if (inPip) hideRotationSheet();
        super.onPictureInPictureModeChanged(inPip, configuration);
    }

    @Override public void onRequestPermissionsResult(int requestCode, String[] permissions,
                                                    int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        DownloadService.permissionResult(requestCode, grantResults);
    }

    @Override public void onDestroy() {
        hideRotationSheet();
        setPlayerLandscape(false);
        if (surfaceRedrawGate != null) surfaceRedrawGate.dispose();
        if (layoutSizeResync != null) layoutSizeResync.dispose();
        restorePlaybackBrightness();
        setBackBridgeHandle(0);
        super.onDestroy();
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && layoutSizeResync != null) layoutSizeResync.onFocusOrResume();
    }

    // PlatformRuntime delivers the Qt acknowledgement on the Android UI thread.
    public void onSurfaceRedrawComplete(long token) {
        if (surfaceRedrawGate == null) return;
        int presentedOrientation = surfaceRedrawGate.framePresented(token);
        if (rotationSheet != null && rotationSheet.getVisibility() == View.VISIBLE
                && token > rotationStartToken && presentedOrientation == lastOrientation)
            hideRotationSheet();
    }
}
