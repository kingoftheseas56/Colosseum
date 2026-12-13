package org.colosseum.player;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.os.Handler;
import android.os.SystemClock;
import android.util.Log;
import android.view.Gravity;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.widget.FrameLayout;

import androidx.media3.common.VideoSize;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.ExoPlayer;

import org.colosseum.platform.ColosseumActivity;

/** A main-looper presenter for the full-window Qt player, not for embedded video items. */
@UnstableApi
final class NativeVideoSurface {
    static final String TAG = "ColosseumVideo";
    private static final long RETRY_MS = 60;
    private static final long ATTACH_WINDOW_MS = 1800;
    private static final int TOP_LEFT = Gravity.TOP | Gravity.LEFT;

    private final Activity activity;
    private final Handler handler;
    private final ExoPlayer player;
    private final Runnable onAttached;
    private final Runnable onFailed;
    private final Runnable retry = this::attachWhenReady;
    private final ViewTreeObserver.OnGlobalLayoutListener layoutListener = this::onLayout;
    private final int[] qtOrigin = new int[2];
    private final int[] frameOrigin = new int[2];
    private FrameLayout content;
    private SurfaceView qtSurface;
    private FrameLayout viewport;
    private SurfaceView videoSurface;
    private Drawable previousBackground;
    private boolean qtRaised;
    private boolean bound;
    private long deadline;
    private VideoSize videoSize = VideoSize.UNKNOWN;
    private String mode = "fit";

    NativeVideoSurface(Activity activity, Handler handler, ExoPlayer player,
                       Runnable onAttached, Runnable onFailed) {
        this.activity = activity;
        this.handler = handler;
        this.player = player;
        this.onAttached = onAttached;
        this.onFailed = onFailed;
    }

    void attach() {
        deadline = SystemClock.uptimeMillis() + ATTACH_WINDOW_MS;
        // Run outside Media3's listener dispatch; binding output can emit more events.
        handler.post(retry);
    }

    private void attachWhenReady() {
        if (activity == null || activity.isDestroyed() || activity.isFinishing()) {
            onFailed.run();
            return;
        }
        try {
            if (viewport == null) {
                View root = activity.findViewById(android.R.id.content);
                SurfaceView qt = findQtSurface(root);
                if (root instanceof FrameLayout && qt != null && qt.isShown()
                        && qt.getWidth() > 0 && qt.getHeight() > 0
                        && qt.getHolder().getSurface().isValid()) {
                    install((FrameLayout) root, qt);
                }
            }
            if (viewport != null && qtSurface.isAttachedToWindow()
                    && videoSurface.getHolder().getSurface().isValid()) {
                player.setVideoSurfaceView(videoSurface);
                bound = true;
                Log.i(TAG, "attach presenter=surface");
                onAttached.run();
                return;
            }
        } catch (RuntimeException error) {
            onFailed.run();
            return;
        }
        if (SystemClock.uptimeMillis() < deadline)
            handler.postDelayed(retry, RETRY_MS);
        else
            onFailed.run();
    }

    private void install(FrameLayout frame, SurfaceView qt) {
        content = frame;
        qtSurface = qt;
        previousBackground = activity.getWindow().getDecorView().getBackground();
        qtRaised = true;
        qtSurface.setZOrderOnTop(true);
        qtSurface.getHolder().setFormat(PixelFormat.TRANSLUCENT);
        // The Qt window clears to transparent; the Android window supplies the black bars.
        activity.getWindow().setBackgroundDrawable(new ColorDrawable(Color.BLACK));
        if (activity instanceof ColosseumActivity)
            ((ColosseumActivity) activity).setNativeVideoSurfaceActive(true);

        viewport = new FrameLayout(activity);
        viewport.setClipChildren(true);
        viewport.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        videoSurface = new SurfaceView(activity);
        videoSurface.setClickable(false);
        videoSurface.setFocusable(false);
        viewport.addView(videoSurface, new FrameLayout.LayoutParams(1, 1, TOP_LEFT));
        content.addView(viewport, 0, new FrameLayout.LayoutParams(1, 1, TOP_LEFT));
        content.getViewTreeObserver().addOnGlobalLayoutListener(layoutListener);
        positionVideo();
    }

    void setVideoSize(VideoSize size) {
        videoSize = size;
        positionVideo();
    }

    void setFillMode(String mode) {
        this.mode = mode;
        positionVideo();
    }

    private void onLayout() {
        if (!qtSurface.isAttachedToWindow()) {
            onFailed.run(); // Qt replaced the view; don't leave a hole with no video behind it.
            return;
        }
        positionVideo();
    }

    private void positionVideo() {
        if (viewport == null || qtSurface.getWidth() <= 0 || qtSurface.getHeight() <= 0)
            return;
        final int width = qtSurface.getWidth();
        final int height = qtSurface.getHeight();
        qtSurface.getLocationInWindow(qtOrigin);
        content.getLocationInWindow(frameOrigin);
        layout(viewport, width, height, qtOrigin[0] - frameOrigin[0] - content.getPaddingLeft(),
                qtOrigin[1] - frameOrigin[1] - content.getPaddingTop());

        double pixelRatio = videoSize.pixelWidthHeightRatio;
        if (!(pixelRatio > 0.0) || !Double.isFinite(pixelRatio))
            pixelRatio = 1.0;
        double aspect = videoSize.width > 0 && videoSize.height > 0
            ? videoSize.width * pixelRatio / videoSize.height : (double) width / height;
        switch (mode) {
            case "16:9": aspect = 16.0 / 9.0; break;
            case "4:3": aspect = 4.0 / 3.0; break;
            case "scope": aspect = 2.39; break;
            default: break;
        }
        // Work in units of video height. Fit uses min, Fill uses max (center crop),
        // Zoom is the same 2^0.35 multiplier as PlayerPage's mpv mode, starting from Fit.
        double scaledHeight = "fill".equals(mode) ? Math.max(width / aspect, height)
                                                 : Math.min(width / aspect, height);
        if ("zoom".equals(mode))
            scaledHeight *= Math.pow(2.0, 0.35);
        int videoWidth = Math.max(1, (int) Math.round(scaledHeight * aspect));
        int videoHeight = Math.max(1, (int) Math.round(scaledHeight));
        // Clip the SurfaceView's hole punch with the Qt-sized parent. The video layer
        // sits below the Android window, so the opaque window masks any overshoot.
        layout(videoSurface, videoWidth, videoHeight, (width - videoWidth) / 2,
                (height - videoHeight) / 2);
    }

    private static void layout(View view, int width, int height, int left, int top) {
        FrameLayout.LayoutParams old = (FrameLayout.LayoutParams) view.getLayoutParams();
        if (old.width == width && old.height == height && old.leftMargin == left && old.topMargin == top)
            return;
        FrameLayout.LayoutParams next = new FrameLayout.LayoutParams(width, height, TOP_LEFT);
        next.leftMargin = left;
        next.topMargin = top;
        view.setLayoutParams(next);
    }

    private static SurfaceView findQtSurface(View view) {
        if (view == null || !view.isShown())
            return null;
        if (view instanceof SurfaceView && view.getClass().getName().endsWith(".QtSurface"))
            return (SurfaceView) view;
        SurfaceView best = null;
        long bestArea = 0;
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); ++i) {
                SurfaceView child = findQtSurface(group.getChildAt(i));
                if (child != null) {
                    long area = (long) child.getWidth() * child.getHeight();
                    if (area > bestArea) {
                        best = child;
                        bestArea = area;
                    }
                }
            }
        }
        return best;
    }

    void detach() {
        handler.removeCallbacks(retry);
        if (content != null && content.getViewTreeObserver().isAlive())
            content.getViewTreeObserver().removeOnGlobalLayoutListener(layoutListener);
        if (videoSurface != null)
            player.clearVideoSurfaceView(videoSurface);
        if (viewport != null && viewport.getParent() == content)
            content.removeView(viewport);
        if (qtRaised) {
            qtSurface.setZOrderOnTop(false);
            // QtSurface's normal format in the RGBA Qt Quick window.
            qtSurface.getHolder().setFormat(PixelFormat.RGBA_8888);
            activity.getWindow().setBackgroundDrawable(previousBackground);
            if (activity instanceof ColosseumActivity)
                ((ColosseumActivity) activity).setNativeVideoSurfaceActive(false);
        }
        if (bound)
            Log.i(TAG, "detach presenter=surface");
    }
}
