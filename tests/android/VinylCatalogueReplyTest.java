package org.colosseum.vinyl;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

public final class VinylCatalogueReplyTest {
    public static void main(String[] args) throws Exception {
        if (!"vinyl/python-arm64-v8a".equals(CatalogueWorker.runtimeAsset(new File("lib/arm64")))
                || !"vinyl/python-x86_64".equals(CatalogueWorker.runtimeAsset(new File("lib/x86_64")))) {
            throw new AssertionError("Vinyl must select Python for the installed native library ABI");
        }
        try {
            CatalogueWorker.runtimeAsset(new File("lib/arm"));
            throw new AssertionError("Vinyl must reject an unsupported installed ABI");
        } catch (IOException expected) {
            // An unsupported ABI has no packaged Python runtime to load.
        }

        String json = "{\"ok\":true,\"data\":{\"items\":[\"A song\"]}}";
        ByteArrayInputStream reply = new ByteArrayInputStream((json + "\n").getBytes(StandardCharsets.UTF_8));
        InputStream openChildPipe = new InputStream() {
            @Override public int read() {
                int value = reply.read();
                if (value < 0) throw new AssertionError("Catalogue reply waited for the child to exit");
                return value;
            }

            @Override public int read(byte[] data, int offset, int size) {
                data[offset] = (byte) read();
                return 1;
            }
        };
        ByteArrayOutputStream receiver = new ByteArrayOutputStream();
        if (!CatalogueWorker.writeReply(openChildPipe, receiver)
                || !json.equals(receiver.toString(StandardCharsets.UTF_8))) {
            throw new AssertionError("The complete JSON reply should be forwarded before Python exits");
        }

        for (String invalid : new String[]{"\n", json, json + "\n{}\n", "x".repeat(4 * 1024 * 1024 + 1) + "\n"}) {
            receiver.reset();
            if (CatalogueWorker.writeReply(new ByteArrayInputStream(invalid.getBytes(StandardCharsets.UTF_8)), receiver)
                    || receiver.size() != 0) {
                throw new AssertionError("An invalid or incomplete reply must not be published");
            }
        }
        System.out.println("VINYL_CATALOGUE_REPLY_OK");
    }
}
