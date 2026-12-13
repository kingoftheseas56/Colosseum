package org.colosseum.platform;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import java.util.ArrayList;

// Supplements Qt 6.11's Callback with Android's asynchronous redraw handshake.
// Qt still receives all its own create/change/destroy callbacks unchanged.
final class QtSurfaceRedrawGate implements SurfaceHolder.Callback2,
        ViewTreeObserver.OnGlobalLayoutListener {
    private static final String TAG = "ColosseumSurface";
    private final View root;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ArrayList<Runnable> completions = new ArrayList<>();
    private SurfaceView surfaceView;
    private long bridgeHandle;
    // Even tokens belong to Android's drawingFinished handshake; odd tokens belong
    // to the activity's rotation sheet. Counters survive activity recreation.
    private static long lastAndroidToken;
    private long pendingToken;
    private Runnable timeout;
    static native void nativeRequestRedraw(long handle, long token, int width, int height);

    QtSurfaceRedrawGate(Activity activity) {
        root = activity.getWindow().getDecorView();
        root.getViewTreeObserver().addOnGlobalLayoutListener(this);
        onGlobalLayout();
    }

    void setBridgeHandle(long handle) {
        if (handle != bridgeHandle) cancelPending();
        bridgeHandle = handle;
    }

    @Override public void onGlobalLayout() {
        rebindSurface();
    }

    void rebindSurface() {
        SurfaceView current = findSurface(QtLayoutSizeResync.findQtWindow(root));
        if (current == surfaceView) return;
        if (surfaceView != null) surfaceView.getHolder().removeCallback(this);
        surfaceView = current;
        cancelPending();
        if (surfaceView != null) {
            surfaceView.getHolder().addCallback(this);
            Log.i(TAG, "observing Qt redraws");
        }
    }

    private static SurfaceView findSurface(View view) {
        if (view == null || !view.isShown()) return null;
        // Only the main Qt window; native reader/player views keep their owner.
        if (view instanceof SurfaceView
                && "org.qtproject.qt.android.QtSurface".equals(view.getClass().getName()))
            return (SurfaceView) view;
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = group.getChildCount() - 1; i >= 0; --i) {
                SurfaceView found = findSurface(group.getChildAt(i));
                if (found != null) return found;
            }
        }
        return null;
    }

    private boolean isBoundHolder(SurfaceHolder holder) {
        return surfaceView != null && holder == surfaceView.getHolder();
    }

    @Override public void surfaceCreated(SurfaceHolder holder) { rebindSurface(); }
    @Override public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {}
    @Override public void surfaceDestroyed(SurfaceHolder holder) {
        if (isBoundHolder(holder)) cancelPending();
    }

    @Override public void surfaceRedrawNeeded(SurfaceHolder holder) {
        // API 26+ always calls the async override; Colosseum requires API 28+.
        if (isBoundHolder(holder)) surfaceView.invalidate();
    }

    @Override public void surfaceRedrawNeededAsync(SurfaceHolder holder, Runnable drawingFinished) {
        if (!isBoundHolder(holder) || bridgeHandle == 0 || !holder.getSurface().isValid()
                || holder.getSurfaceFrame().isEmpty()) {
            drawingFinished.run();
            return;
        }
        completions.add(drawingFinished);
        lastAndroidToken += 2;
        long requested = pendingToken = lastAndroidToken;
        if (timeout != null) handler.removeCallbacks(timeout);
        timeout = () -> {
            if (requested != pendingToken) return;
            Log.w(TAG, "redraw acknowledgement timed out token=" + requested);
            cancelPending();
        };
        // A teardown or failed renderer must not freeze Android's window transaction.
        handler.postDelayed(timeout, 2000);
        int width = holder.getSurfaceFrame().width();
        int height = holder.getSurfaceFrame().height();
        Log.i(TAG, "redraw requested token=" + requested + " size=" + width + "x" + height);
        nativeRequestRedraw(bridgeHandle, requested, width, height);
    }

    void framePresented(long completedToken) {
        if (pendingToken == 0 || completedToken != pendingToken) return;
        Log.i(TAG, "redraw presented token=" + completedToken);
        finishPending();
    }

    private void cancelPending() {
        if (pendingToken != 0 && bridgeHandle != 0) nativeRequestRedraw(bridgeHandle, 0, 0, 0);
        finishPending();
    }

    private void finishPending() {
        if (timeout != null) handler.removeCallbacks(timeout);
        timeout = null;
        pendingToken = 0;
        ArrayList<Runnable> finished = new ArrayList<>(completions);
        completions.clear();
        for (Runnable completion : finished) completion.run();
    }

    void dispose() {
        if (root.getViewTreeObserver().isAlive())
            root.getViewTreeObserver().removeOnGlobalLayoutListener(this);
        if (surfaceView != null) surfaceView.getHolder().removeCallback(this);
        surfaceView = null;
        setBridgeHandle(0);
    }
}
