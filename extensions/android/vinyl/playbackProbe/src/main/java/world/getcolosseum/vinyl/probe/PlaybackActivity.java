package world.getcolosseum.vinyl.probe;

import android.app.Activity;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import java.util.HashMap;
import java.util.Iterator;
import org.json.JSONObject;

public final class PlaybackActivity extends Activity {
    private static final String TAG = "VinylPlaybackProbe";
    private static final String DEFAULT_VIDEO_ID = "dQw4w9WgXcQ";
    private final Handler handler = new Handler(Looper.getMainLooper());
    private ExoPlayer player;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        String requested = getIntent().getStringExtra("videoId");
        final String videoId = requested == null ? DEFAULT_VIDEO_ID : requested;
        new Thread(() -> {
            try {
                Log.i(TAG, "Resolving " + videoId);
                Bundle track = getContentResolver().call(Uri.parse("content://world.getcolosseum.vinyl.resolver"),
                        "resolve", videoId, null);
                if (track == null || track.containsKey("error")) {
                    Log.e(TAG, track == null ? "Empty reply" : track.getString("error"));
                    return;
                }
                JSONObject headers = new JSONObject(track.getString("headers"));
                HashMap<String,String> values = new HashMap<>();
                for (Iterator<String> it = headers.keys(); it.hasNext();) {
                    String key = it.next();
                    values.put(key, headers.getString(key));
                }
                runOnUiThread(() -> {
                    if (isDestroyed() || isFinishing()) return;
                    DefaultHttpDataSource.Factory http = new DefaultHttpDataSource.Factory().setDefaultRequestProperties(values);
                    player = new ExoPlayer.Builder(this).setMediaSourceFactory(new DefaultMediaSourceFactory(http)).build();
                    player.addListener(new Player.Listener() {
                        private boolean measuring;
                        @Override public void onPlayerError(PlaybackException e) { Log.e(TAG, e.getErrorCodeName()); }
                        @Override public void onIsPlayingChanged(boolean playing) {
                            if (!playing || measuring) return;
                            measuring = true;
                            handler.postDelayed(() -> {
                                long before = player.getCurrentPosition();
                                player.pause();
                                handler.postDelayed(() -> {
                                    long paused = player.getCurrentPosition();
                                    player.play();
                                    handler.postDelayed(() -> {
                                        long after = player.getCurrentPosition();
                                        boolean passed = player.isPlaying() && player.getAudioFormat() != null
                                                && before > 1500 && Math.abs(paused - before) < 250 && after > paused + 1500;
                                        Log.i(TAG, (passed ? "PASS " : "FAIL ") + videoId + " positions(ms) "
                                                + before + "/" + paused + "/" + after);
                                        finish();
                                    }, 3000);
                                }, 1500);
                            }, 3000);
                        }
                    });
                    player.setMediaItem(MediaItem.fromUri(track.getString("url")));
                    player.prepare();
                    player.play();
                });
            } catch (Exception e) { Log.e(TAG, "Resolver call failed", e); }
        }, "vinyl-resolve").start();
    }
    @Override public void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        if (player != null) player.release();
        super.onDestroy();
    }
}
