package world.getcolosseum.vinyl.resolver;

import android.content.Context;
import android.os.ParcelFileDescriptor;
import java.io.*;
import java.nio.file.Files;
import java.util.concurrent.*;
import java.util.zip.*;

final class CatalogueWorker {
    private static final int REQUEST_LIMIT = 1024 * 1024;
    private static final int REPLY_LIMIT = 4 * REQUEST_LIMIT;
    private final ThreadPoolExecutor workers = new ThreadPoolExecutor(4, 4, 30, TimeUnit.SECONDS,
            new ArrayBlockingQueue<>(12));
    private final ScheduledExecutorService deadlines = Executors.newSingleThreadScheduledExecutor();
    private final Context context;
    private File catalogue;

    CatalogueWorker(Context context) { this.context = context; }

    private synchronized File unpack() throws IOException {
        if (catalogue != null) return catalogue;
        File dir = new File(context.getCodeCacheDir(), "vinyl-catalogue-" + BuildConfig.VERSION_CODE);
        File marker = new File(dir, ".ready");
        if (!marker.isFile()) {
            String base = dir.getCanonicalPath() + File.separator;
            try (ZipInputStream zip = new ZipInputStream(context.getAssets().open("catalogue.zip"))) {
                ZipEntry entry;
                byte[] buffer = new byte[32768];
                while ((entry = zip.getNextEntry()) != null) {
                    File path = new File(dir, entry.getName());
                    if (!path.getCanonicalPath().startsWith(base)) throw new IOException("Invalid catalogue asset");
                    if (entry.isDirectory()) continue;
                    Files.createDirectories(path.toPath().getParent());
                    try (OutputStream out = new FileOutputStream(path)) {
                        int count;
                        while ((count = zip.read(buffer)) != -1) out.write(buffer, 0, count);
                    }
                }
            }
            Files.createFile(marker.toPath());
        }
        catalogue = dir;
        return dir;
    }

    ParcelFileDescriptor open(Runnable initialize) throws IOException {
        ParcelFileDescriptor[] pair = ParcelFileDescriptor.createSocketPair();
        try {
            workers.execute(() -> run(pair[1], initialize));
        } catch (RejectedExecutionException e) {
            pair[0].close();
            pair[1].close();
            throw new IOException("Catalogue is busy", e);
        }
        return pair[0];
    }

    private void run(ParcelFileDescriptor socket, Runnable initialize) {
        Process child = null;
        ScheduledFuture<?> timeout = null;
        try (ParcelFileDescriptor owner = socket;
             DataInputStream input = new DataInputStream(new FileInputStream(owner.getFileDescriptor()));
             OutputStream out = new FileOutputStream(owner.getFileDescriptor())) {
            int size = input.readInt();
            if (size <= 0 || size > REQUEST_LIMIT) return;
            byte[] request = new byte[size];
            input.readFully(request);
            initialize.run();
            File dir = unpack();
            File base = new File(context.getNoBackupFilesDir(), "youtubedl-android");
            File python = new File(base, "packages/python/usr");
            File lib = new File(context.getApplicationInfo().nativeLibraryDir);
            ProcessBuilder builder = new ProcessBuilder(new File(lib, "libpython.so").getPath(),
                    new File(dir, "provider.py").getPath());
            builder.directory(dir);
            builder.environment().put("PYTHONHOME", python.getPath());
            builder.environment().put("PYTHONDONTWRITEBYTECODE", "1");
            builder.environment().put("LD_LIBRARY_PATH", new File(python,"lib").getPath());
            builder.environment().put("SSL_CERT_FILE", new File(python,"etc/tls/cert.pem").getPath());
            builder.environment().put("TMPDIR", context.getCacheDir().getPath());
            builder.environment().put("COLOSSEUM_VINYL_DISCOVER_CACHE_DIR",
                    new File(context.getCacheDir(),"discover-v1").getPath());
            builder.environment().put("COLOSSEUM_VINYL_RESOLVER_ARCHIVE",new File(base,"yt-dlp/yt-dlp").getPath());
            builder.environment().put("COLOSSEUM_VINYL_ANDROID_QJS",new File(lib,"libqjs.so").getPath());
            if (TrackProvider.preferIpv4()) builder.environment().put("COLOSSEUM_VINYL_IPV4", "1");
            builder.redirectError(new File("/dev/null"));
            child = builder.start();
            Process running = child;
            timeout = deadlines.schedule(running::destroyForcibly, 90, TimeUnit.SECONDS);
            try (OutputStream stdin = child.getOutputStream()) { stdin.write(request); }
            try (InputStream stdout = child.getInputStream()) {
                byte[] buffer = new byte[16384];
                int count, total = 0;
                while ((count = stdout.read(buffer)) != -1) {
                    total += count;
                    if (total > REPLY_LIMIT) return;
                    out.write(buffer, 0, count);
                }
            }
        } catch (Exception e) {
            // A cancelled request closes the socket. The client treats an incomplete reply as a failure.
        } finally {
            if (timeout != null) timeout.cancel(false);
            if (child != null) child.destroyForcibly();
        }
    }
}
