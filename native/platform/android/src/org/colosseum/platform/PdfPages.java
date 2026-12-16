package org.colosseum.platform;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.pdf.PdfRenderer;
import android.net.Uri;
import android.os.ParcelFileDescriptor;

import java.io.File;

// PDF pages for the comic reader (Biblio PDFs, 2026-12-16). Native side:
// native/comicreader/ComicReaderPdf_android.cpp. PdfRenderer allows one open page at a
// time per document, so every entry point is synchronized and one document stays open.
public final class PdfPages {
    private static String sPath;
    private static ParcelFileDescriptor sFd;
    private static PdfRenderer sRenderer;

    private PdfPages() {}

    private static PdfRenderer open(Context context, String path) throws Exception {
        if (sRenderer != null && path.equals(sPath))
            return sRenderer;
        close();
        ParcelFileDescriptor fd;
        if (path.startsWith("content://")) {
            fd = context.getContentResolver().openFileDescriptor(Uri.parse(path), "r");
        } else {
            fd = ParcelFileDescriptor.open(new File(path), ParcelFileDescriptor.MODE_READ_ONLY);
        }
        if (fd == null)
            throw new IllegalStateException("no descriptor for " + path);
        sFd = fd;
        sRenderer = new PdfRenderer(fd);
        sPath = path;
        return sRenderer;
    }

    private static void close() {
        try { if (sRenderer != null) sRenderer.close(); } catch (Exception ignored) {}
        try { if (sFd != null) sFd.close(); } catch (Exception ignored) {}
        sRenderer = null;
        sFd = null;
        sPath = null;
    }

    public static synchronized int pageCount(Context context, String path) {
        try {
            return open(context, path).getPageCount();
        } catch (Throwable t) {
            close();
            return -1;
        }
    }

    // Returns {width, height, pixels...} (packed ARGB), or null on failure.
    public static synchronized int[] render(Context context, String path, int index, int longEdge) {
        PdfRenderer.Page page = null;
        Bitmap bitmap = null;
        try {
            PdfRenderer renderer = open(context, path);
            if (index < 0 || index >= renderer.getPageCount())
                return null;
            page = renderer.openPage(index);
            int pw = Math.max(1, page.getWidth());
            int ph = Math.max(1, page.getHeight());
            double scale = (double) longEdge / Math.max(pw, ph);
            int w = Math.max(1, (int) Math.round(pw * scale));
            int h = Math.max(1, (int) Math.round(ph * scale));
            bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            bitmap.eraseColor(Color.WHITE);
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
            int[] out = new int[2 + w * h];
            out[0] = w;
            out[1] = h;
            bitmap.getPixels(out, 2, w, 0, 0, w, h);
            return out;
        } catch (Throwable t) {
            return null;
        } finally {
            if (page != null) {
                try { page.close(); } catch (Exception ignored) {}
            }
            if (bitmap != null)
                bitmap.recycle();
        }
    }
}
