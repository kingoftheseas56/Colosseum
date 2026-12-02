package org.colosseum.vinyl;

import android.content.Context;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Bundle;
import org.json.JSONObject;

public final class ResolverClient {
    private static final String AUTHORITY = "world.getcolosseum.vinyl.resolver";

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
