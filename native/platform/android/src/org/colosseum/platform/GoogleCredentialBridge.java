package org.colosseum.platform;

import android.app.Activity;
import android.content.Context;
import android.os.CancellationSignal;

import androidx.credentials.Credential;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.CustomCredential;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.exceptions.GetCredentialException;

import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;

import java.util.concurrent.ConcurrentHashMap;

public final class GoogleCredentialBridge {
    private static final class Attempt {
        final CancellationSignal cancellation = new CancellationSignal();
        volatile String result;
    }

    private static final ConcurrentHashMap<String, Attempt> attempts = new ConcurrentHashMap<>();

    private GoogleCredentialBridge() {}

    public static void begin(Context context, String clientId, String nonce) {
        Attempt attempt = new Attempt();
        if (attempts.putIfAbsent(nonce, attempt) != null) return;
        if (!(context instanceof Activity activity)) {
            attempt.result = "";
            return;
        }

        activity.runOnUiThread(() -> {
            if (attempt.cancellation.isCanceled()) return;
            try {
                GetSignInWithGoogleOption option = new GetSignInWithGoogleOption.Builder(clientId)
                    .setNonce(nonce)
                    .build();
                GetCredentialRequest request = new GetCredentialRequest.Builder()
                    .addCredentialOption(option)
                    .build();
                CredentialManager.create(activity).getCredentialAsync(activity, request,
                    attempt.cancellation, activity::runOnUiThread,
                    new CredentialManagerCallback<GetCredentialResponse, GetCredentialException>() {
                        @Override public void onResult(GetCredentialResponse response) {
                            Credential credential = response.getCredential();
                            if (!(credential instanceof CustomCredential)
                                    || !GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL.equals(credential.getType())) {
                                attempt.result = "";
                                return;
                            }
                            try {
                                attempt.result = GoogleIdTokenCredential.createFrom(credential.getData()).getIdToken();
                            } catch (RuntimeException ignored) {
                                attempt.result = "";
                            }
                        }

                        @Override public void onError(GetCredentialException error) {
                            attempt.result = "";
                        }
                    });
            } catch (RuntimeException ignored) {
                attempt.result = "";
            }
        });
    }

    public static String takeResult(String nonce) {
        Attempt attempt = attempts.get(nonce);
        if (attempt == null) return null;
        String result = attempt.result;
        return result != null && attempts.remove(nonce, attempt) ? result : null;
    }

    public static void cancel(String nonce) {
        Attempt attempt = attempts.remove(nonce);
        if (attempt != null) attempt.cancellation.cancel();
    }
}
