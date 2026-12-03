package org.colosseum.vinyl;

import android.content.Context;
import android.content.ContentProviderClient;
import android.os.ParcelFileDescriptor;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Bundle;
import org.json.JSONObject;

public final class ResolverClient {
    private static final String AUTHORITY = "world.getcolosseum.vinyl.resolver";

    // The native client owns this reference for the full socket exchange. A file
    // descriptor alone does not keep Android's foreground provider binding alive.
    public static ContentProviderClient acquireCatalogue(Context context) {
        if (context.getPackageManager().checkSignatures(context.getPackageName(), AUTHORITY)
                != PackageManager.SIGNATURE_MATCH) return null;
        return context.getContentResolver().acquireContentProviderClient(AUTHORITY);
    }

    public static int openCatalogue(ContentProviderClient provider) {
        Uri uri = Uri.parse("content://" + AUTHORITY + "/catalogue");
        try (ParcelFileDescriptor channel = provider.openFile(uri, "rw")) {
            return channel == null ? -1 : channel.detachFd();
        } catch (Exception unavailable) { return -1; }
    }

    public static String resolve(Context context, String videoId) {
        PackageManager packages = context.getPackageManager();
        if (packages.checkSignatures(context.getPackageName(), AUTHORITY) != PackageManager.SIGNATURE_MATCH) {
            return "{\"error\":\"Install the matching Vinyl yt-dlp extension.\"}";
        }
        try {
            Bundle reply = context.getContentResolver().call(Uri.parse("content://" + AUTHORITY),
                    "resolve", videoId, null);
            if (reply != null && "https".equals(Uri.parse(reply.getString("url", "")).getScheme())) {
                return new JSONObject().put("url", reply.getString("url"))
                        .put("headers", new JSONObject(reply.getString("headers", "{}"))).toString();
            }
        } catch (Exception ignored) {
            // Provider removal or process death can race the package check.
        }
        return "{\"error\":\"Could not resolve this track. Try again or pick another track.\"}";
    }
}
