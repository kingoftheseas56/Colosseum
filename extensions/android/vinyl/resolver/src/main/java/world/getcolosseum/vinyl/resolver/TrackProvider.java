package world.getcolosseum.vinyl.resolver;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;
import com.yausername.youtubedl_android.YoutubeDL;
import com.yausername.youtubedl_android.YoutubeDLRequest;
import org.json.JSONObject;

public final class TrackProvider extends ContentProvider {
    @Override public boolean onCreate() { return true; }

    @Override public Bundle call(String method, String videoId, Bundle extras) {
        if (getContext().getPackageManager().checkSignatures(Process.myUid(), Binder.getCallingUid())
                != PackageManager.SIGNATURE_MATCH) {
            throw new SecurityException("Untrusted resolver client");
        }
        if (!"resolve".equals(method) || videoId == null || !videoId.matches("[A-Za-z0-9_-]{11}")) {
            throw new IllegalArgumentException("Expected a YouTube video ID");
        }
        Bundle result = new Bundle();
        try {
            YoutubeDL engine = YoutubeDL.getInstance();
            engine.init(getContext().getApplicationContext());
            YoutubeDLRequest request = new YoutubeDLRequest("https://www.youtube.com/watch?v=" + videoId);
            request.addOption("--no-playlist");
            request.addOption("--socket-timeout", 15);
            request.addOption("--retries", 1);
            request.addOption("--dump-single-json");
            request.addOption("-f", "bestaudio[protocol=https]/best[protocol=https]");
            JSONObject track = new JSONObject(engine.execute(request).getOut());
            String url = track.getString("url");
            if (!videoId.equals(track.getString("id")) || !"https".equals(Uri.parse(url).getScheme())) {
                throw new IllegalStateException("Unexpected resolver result");
            }
            result.putString("url", url);
            JSONObject headers = track.optJSONObject("http_headers");
            result.putString("headers", headers == null ? "{}" : headers.toString());
        } catch (Exception error) {
            String message = String.valueOf(error.getMessage()).replaceAll("https?://\\S+", "[url]");
            result.putString("error", error.getClass().getSimpleName() + ": " +
                    message.substring(Math.max(0, message.length() - 1800)));
        }
        return result;
    }
    @Override public Cursor query(Uri uri, String[] columns, String where, String[] args, String order) { throw new UnsupportedOperationException(); }
    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String where, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String where, String[] args) { throw new UnsupportedOperationException(); }
}
