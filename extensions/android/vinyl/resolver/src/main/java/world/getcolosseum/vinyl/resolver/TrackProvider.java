package world.getcolosseum.vinyl.resolver;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.math.BigInteger;
import java.net.Inet4Address;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.UnknownHostException;
import java.io.IOException;
import java.nio.file.Files;
import java.security.MessageDigest;
import com.yausername.youtubedl_android.YoutubeDL;
import com.yausername.youtubedl_android.YoutubeDLRequest;
import org.json.JSONObject;

public final class TrackProvider extends ContentProvider {
    private boolean initialized;
    private CatalogueWorker catalogue;
    @Override public boolean onCreate() {
        catalogue = new CatalogueWorker(getContext());
        return true;
    }

    @Override public android.os.ParcelFileDescriptor openFile(Uri uri, String mode) throws java.io.FileNotFoundException {
        if (getContext().getPackageManager().checkSignatures(Process.myUid(), Binder.getCallingUid())
                != PackageManager.SIGNATURE_MATCH) throw new SecurityException("Untrusted catalogue client");
        if (!"/catalogue".equals(uri.getPath()) || !"rw".equals(mode))
            throw new java.io.FileNotFoundException("Unknown catalogue route");
        try {
            return catalogue.open(() -> {
                try { initialize(YoutubeDL.getInstance()); }
                catch (Exception e) { throw new IllegalStateException(e); }
            });
        } catch (IOException e) { throw new java.io.FileNotFoundException("Catalogue worker unavailable"); }
    }
    private static long checkedAt;
    private static boolean ipv4;
    static synchronized boolean preferIpv4() {
        long now = android.os.SystemClock.elapsedRealtime();
        if (checkedAt == 0 || now - checkedAt > 60000) {
            ipv4 = needsIpv4Fallback();
            checkedAt = now;
        }
        return ipv4;
    }

    private static boolean reachable(InetAddress address) {
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress(address, 443), 1500);
            return true;
        } catch (IOException unavailable) {
            return false;
        }
    }

    private static boolean needsIpv4Fallback() {
        try {
            InetAddress[] addresses = InetAddress.getAllByName("www.youtube.com");
            if (addresses.length == 0 || !(addresses[0] instanceof Inet6Address)) return false;
            for (InetAddress address : addresses) {
                if (address instanceof Inet4Address) {
                    // A dual-stack network can advertise IPv6 while dropping its packets.
                    // Python otherwise waits for the timeout on each IPv6 address in turn.
                    return !reachable(addresses[0]) && reachable(address);
                }
            }
        } catch (UnknownHostException unavailable) {
            // Let the extractor report the actual lookup failure.
        }
        return false;
    }

    private synchronized void initialize(YoutubeDL engine) throws Exception {
        if (initialized) return;
        // The wrapper unpacks its script only on first install. Refresh that private
        // copy on APK upgrades before accepting any requests in this process.
        File directory = new File(getContext().getNoBackupFilesDir(), YoutubeDL.baseName + "/" + YoutubeDL.ytdlpDirName);
        Files.createDirectories(directory.toPath());
        File archive = new File(directory, YoutubeDL.ytdlpBin);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        BigInteger expected = new BigInteger(BuildConfig.EXTRACTOR_SHA256, 16);
        if (!archive.isFile() || !expected.equals(new BigInteger(1, digest.digest(Files.readAllBytes(archive.toPath()))))) {
            AtomicFile dest = new AtomicFile(archive);
            FileOutputStream output = dest.startWrite();
            try (InputStream input = getContext().getResources().openRawResource(R.raw.ytdlp)) {
                byte[] buffer = new byte[16384];
                int count;
                while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
                dest.finishWrite(output);
            } catch (Exception failure) {
                dest.failWrite(output);
                throw failure;
            }
        }
        engine.init(getContext().getApplicationContext());
        initialized = true;
    }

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
            initialize(engine);
            YoutubeDLRequest request = new YoutubeDLRequest("https://www.youtube.com/watch?v=" + videoId);
            if (needsIpv4Fallback()) request.addOption("--force-ipv4");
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
