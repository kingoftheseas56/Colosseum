package org.colosseum.vinyl;

import android.content.Context;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import android.system.OsConstants;
import android.system.StructPollfd;
import android.util.Log;

import java.io.DataInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;
import java.util.Iterator;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.Semaphore;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/** Runs the shared provider in app-owned Python. The signed resolver is optional. */
public final class CatalogueWorker {
    private static final String TAG = "VinylCatalogue";
    private static final int REQUEST_LIMIT = 1024 * 1024;
    private static final int REPLY_LIMIT = 4 * REQUEST_LIMIT;
    private static final ThreadPoolExecutor WORKERS = new ThreadPoolExecutor(4, 4, 30,
            TimeUnit.SECONDS, new ArrayBlockingQueue<>(12));
    private static final ScheduledExecutorService DEADLINES = Executors.newSingleThreadScheduledExecutor();
    private static final Semaphore ENRICHMENT_SLOT = new Semaphore(1);
    private static final ExecutorService ENRICHMENT = Executors.newSingleThreadExecutor();
    private static File runtime;

    private CatalogueWorker() {}

    private static long networkCheckedAt;
    private static boolean ipv4;

    private static boolean reachable(InetAddress address) {
        try (Socket socket = new Socket()) {
            socket.connect(new InetSocketAddress(address, 443), 1500);
            return true;
        } catch (IOException unavailable) { return false; }
    }

    private static synchronized boolean preferIpv4() {
        long now = android.os.SystemClock.elapsedRealtime();
        if (networkCheckedAt != 0 && now - networkCheckedAt < 60000) return ipv4;
        ipv4 = false;
        try {
            InetAddress[] addresses = InetAddress.getAllByName("www.youtube.com");
            if (addresses.length > 0 && addresses[0] instanceof Inet6Address) {
                for (InetAddress address : addresses) {
                    if (address instanceof Inet4Address) {
                        ipv4 = !reachable(addresses[0]) && reachable(address);
                        break;
                    }
                }
            }
        } catch (IOException unavailable) {
            // The provider reports lookup failures through its normal reply.
        }
        networkCheckedAt = now;
        return ipv4;
    }

    private static void unpack(Context context, String asset, File directory, JSONObject links) throws Exception {
        String base = directory.getCanonicalPath() + File.separator;
        try (ZipInputStream zip = new ZipInputStream(context.getAssets().open(asset))) {
            ZipEntry entry;
            byte[] buffer = new byte[32768];
            while ((entry = zip.getNextEntry()) != null) {
                File path = new File(directory, entry.getName());
                if (!path.getCanonicalPath().startsWith(base)) throw new IOException("Invalid Vinyl asset");
                if (entry.isDirectory() || links.has(entry.getName())) continue;
                Files.createDirectories(path.toPath().getParent());
                try (OutputStream output = new FileOutputStream(path)) {
                    int count;
                    while ((count = zip.read(buffer)) != -1) output.write(buffer, 0, count);
                }
            }
        }
        for (Iterator<String> names = links.keys(); names.hasNext();) {
            String name = names.next();
            String target = links.getString(name);
            File path = new File(directory, name);
            File destination = new File(path.getParentFile(), target);
            if (Paths.get(target).isAbsolute() || !path.getCanonicalPath().startsWith(base)
                    || !destination.getCanonicalPath().startsWith(base)) {
                throw new IOException("Invalid Vinyl runtime link");
            }
            Files.createDirectories(path.toPath().getParent());
            Files.deleteIfExists(path.toPath());
            Files.createSymbolicLink(path.toPath(), Paths.get(target));
        }
    }

    static String runtimeAsset(File libraries) throws IOException {
        // Package Manager names this directory after the app's instruction set.
        // The device can prefer a different ABI when running a translated app.
        switch (libraries.getName()) {
            case "arm64": return "vinyl/python-arm64-v8a";
            case "x86_64": return "vinyl/python-x86_64";
            default: throw new IOException("Unsupported Vinyl runtime ABI");
        }
    }

    private static synchronized File prepare(Context context, File libraries) throws Exception {
        if (runtime != null && new File(runtime, ".ready").isFile()) return runtime;
        long updated = context.getPackageManager().getPackageInfo(context.getPackageName(), 0).lastUpdateTime;
        File directory = new File(context.getCodeCacheDir(), "vinyl-runtime/" + updated);
        File marker = new File(directory, ".ready");
        if (!marker.isFile()) {
            String asset = runtimeAsset(libraries);
            JSONObject links;
            try (InputStream input = context.getAssets().open(asset + ".links.json")) {
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                byte[] buffer = new byte[1024];
                int count;
                while ((count = input.read(buffer)) != -1) {
                    if (bytes.size() + count > 16384) throw new IOException("Invalid Vinyl runtime links");
                    bytes.write(buffer, 0, count);
                }
                links = new JSONObject(new String(bytes.toByteArray(), StandardCharsets.UTF_8));
            }
            unpack(context, asset + ".zip", new File(directory, "python"), links);
            unpack(context, "vinyl/catalogue.zip", new File(directory, "catalogue"), new JSONObject());
            Files.createFile(marker.toPath());
        }
        runtime = directory;
        return directory;
    }

    public static int open(Context context, String archive) {
        ParcelFileDescriptor[] pair = null;
        try {
            pair = ParcelFileDescriptor.createSocketPair();
            ParcelFileDescriptor worker = pair[1];
            Context application = context.getApplicationContext();
            WORKERS.execute(() -> run(application, archive, worker));
            return pair[0].detachFd();
        } catch (IOException | RejectedExecutionException failure) {
            if (pair != null) for (ParcelFileDescriptor socket : pair) {
                try { socket.close(); } catch (IOException ignored) {}
            }
            return -1;
        }
    }

    static boolean writeReply(InputStream stdout, OutputStream output) throws IOException {
        ByteArrayOutputStream reply = new ByteArrayOutputStream();
        byte[] buffer = new byte[16384];
        int count;
        while ((count = stdout.read(buffer)) != -1) {
            int length = 0;
            while (length < count && buffer[length] != '\n') ++length;
            if (reply.size() + length > REPLY_LIMIT) return false;
            reply.write(buffer, 0, length);
            if (length < count) {
                if (length != count - 1 || reply.size() == 0) return false;
                reply.writeTo(output);
                return true;
            }
        }
        return false;
    }

    private static void finishEnrichment(Process child) {
        // The reply is already complete. A single detached child can finish filling
        // the artwork cache without using one of the request slots.
        ENRICHMENT.execute(() -> {
            try {
                if (!child.waitFor(90, TimeUnit.SECONDS)) child.destroyForcibly();
            } catch (InterruptedException interrupted) {
                child.destroyForcibly();
                Thread.currentThread().interrupt();
            } finally {
                ENRICHMENT_SLOT.release();
            }
        });
    }

    private static void run(Context context, String archive, ParcelFileDescriptor socket) {
        Process child = null;
        ScheduledFuture<?> cancellation = null;
        boolean enrichmentSlot = false;
        ScheduledFuture<?> deadline = DEADLINES.schedule(() -> {
            try { socket.close(); } catch (IOException ignored) {}
        }, 90, TimeUnit.SECONDS);
        try (ParcelFileDescriptor owner = socket;
             DataInputStream input = new DataInputStream(new FileInputStream(owner.getFileDescriptor()));
             OutputStream output = new FileOutputStream(owner.getFileDescriptor())) {
            int size = input.readInt();
            if (size <= 0 || size > REQUEST_LIMIT) return;
            byte[] request = new byte[size];
            input.readFully(request);
            JSONObject operation = new JSONObject(new String(request, StandardCharsets.UTF_8));
            String name = operation.optString("operation");
            boolean artwork = "resolveCatalogueArt".equals(name) && !"lastfm".equals(operation.optString("value"));
            boolean genres = "browseCatalogue".equals(name) && "vinyl".equals(operation.optString("catalogueSource"))
                    && !"all".equals(operation.optString("genre", "all"));
            enrichmentSlot = (artwork || genres) && ENRICHMENT_SLOT.tryAcquire();
            File libraries = new File(context.getApplicationInfo().nativeLibraryDir);
            File directory = prepare(context, libraries);
            File python = new File(directory, "python/usr");
            ProcessBuilder builder = new ProcessBuilder(new File(libraries, "libpython.so").getPath(),
                    new File(directory, "catalogue/provider.py").getPath(), "--serve");
            builder.directory(new File(directory, "catalogue"));
            builder.environment().put("PYTHONHOME", python.getPath());
            builder.environment().put("PYTHONDONTWRITEBYTECODE", "1");
            builder.environment().put("LD_LIBRARY_PATH", new File(python, "lib").getPath());
            builder.environment().put("SSL_CERT_FILE", new File(python, "etc/tls/cert.pem").getPath());
            builder.environment().put("TMPDIR", context.getCacheDir().getPath());
            builder.environment().put("HOME", context.getCacheDir().getPath());
            builder.environment().put("COLOSSEUM_VINYL_DISCOVER_CACHE_DIR",
                    new File(context.getCacheDir(), "discover-v1").getPath());
            if (!enrichmentSlot) builder.environment().put("COLOSSEUM_VINYL_ART_POLL_ONLY", "1");
            if (!archive.isEmpty()) builder.environment().put("COLOSSEUM_VINYL_RESOLVER_ARCHIVE", archive);
            builder.environment().put("COLOSSEUM_VINYL_ANDROID_QJS", new File(libraries, "libqjs.so").getPath());
            if (preferIpv4()) builder.environment().put("COLOSSEUM_VINYL_IPV4", "1");
            builder.redirectError(new File("/dev/null"));
            child = builder.start();
            Process running = child;
            // Closing a cancelled native request must also stop its Python work.
            cancellation = DEADLINES.scheduleWithFixedDelay(() -> {
                try {
                    StructPollfd poll = new StructPollfd();
                    poll.fd = owner.getFileDescriptor();
                    poll.events = (short) (OsConstants.POLLHUP | OsConstants.POLLERR);
                    Os.poll(new StructPollfd[]{poll}, 0);
                    if (poll.revents != 0) running.destroyForcibly();
                } catch (Exception closed) { running.destroyForcibly(); }
            }, 0, 250, TimeUnit.MILLISECONDS);
            try (OutputStream stdin = child.getOutputStream()) {
                stdin.write(request);
                stdin.write('\n');
            }
            try (InputStream stdout = child.getInputStream()) {
                if (!writeReply(stdout, output)) {
                    Log.w(TAG, "Catalogue helper returned an incomplete reply");
                    return;
                }
            }
            if (enrichmentSlot && child.isAlive()) {
                cancellation.cancel(false);
                finishEnrichment(child);
                child = null;
                enrichmentSlot = false;
            }
        } catch (Exception failure) {
            Log.w(TAG, "Catalogue request ended: " + failure.getClass().getSimpleName());
        } finally {
            deadline.cancel(false);
            if (cancellation != null) cancellation.cancel(false);
            if (child != null) child.destroyForcibly();
            if (enrichmentSlot) ENRICHMENT_SLOT.release();
        }
    }
}
