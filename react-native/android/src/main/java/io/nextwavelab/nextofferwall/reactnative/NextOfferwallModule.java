package io.nextwavelab.nextofferwall.reactnative;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactMethod;

import org.json.JSONObject;

import java.util.ArrayDeque;

import io.nextwavelab.nextofferwall.NextOfferwall;
import io.nextwavelab.nextofferwall.NextOfferwallOptions;
import io.nextwavelab.nextofferwall.layer.NextOfferwallLayer;

/**
 * Passes the calls of the JavaScript side on to NEXT Offerwall Mediation for Android and hands the core's
 * requests (run this open call, skip that one) to the JavaScript side. It decides nothing itself.
 */
public class NextOfferwallModule extends NextOfferwallSpec {
    public static final String NAME = "NextOfferwall";
    private static final String TAG = "NextOfferwall";

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Object lock = new Object();
    private final ArrayDeque<String> requests = new ArrayDeque<>();
    private Promise waiting;

    NextOfferwallModule(ReactApplicationContext context) {
        super(context);
    }

    @Override
    public String getName() {
        return NAME;
    }

    @Override
    @ReactMethod
    public void configure(String appId, String appKey, String baseUrl, boolean debugLogging, Promise promise) {
        try {
            NextOfferwallOptions options = baseUrl == null || baseUrl.isEmpty()
                    ? new NextOfferwallOptions(NextOfferwall.DEFAULT_BASE_URL, debugLogging)
                    : new NextOfferwallOptions(baseUrl, debugLogging);
            NextOfferwall.init(getReactApplicationContext().getApplicationContext(), appId, appKey, options);
            NextOfferwallLayer.setOpenCancelListener((requestId, wall) -> hand("cancel", requestId, 0, 0, ""));
            promise.resolve(true);
        } catch (Throwable t) {
            Log.e(TAG, "init failed", t);
            promise.resolve(false);
        }
    }

    @Override
    @ReactMethod
    public void setUserId(String userId) {
        try { NextOfferwall.setUserId(userId); } catch (Throwable t) { Log.e(TAG, "setUserId failed", t); }
    }

    @Override
    @ReactMethod
    public void setAdvertisingId(String advertisingId) {
        try { NextOfferwall.setAdvertisingId(advertisingId); } catch (Throwable t) { Log.e(TAG, "setAdvertisingId failed", t); }
    }

    @Override
    @ReactMethod
    public void registerSdkWall(String wall, boolean isDefault, double number) {
        try {
            final long openNumber = (long) number;
            NextOfferwallLayer.registerSdkWall(wall, isDefault, (host, request) ->
                    hand("open", request.getId(), openNumber, request.getTagToken(), request.getDecisionId()));
        } catch (Throwable t) {
            Log.e(TAG, "registerSdkWall failed", t);
        }
    }

    @Override
    @ReactMethod
    public void setTag(String wall, double number) {
        try { NextOfferwallLayer.setTag(wall, (long) number); } catch (Throwable t) { Log.e(TAG, "setTag failed", t); }
    }

    @Override
    @ReactMethod
    public void opened(double id) {
        NextOfferwallLayer.opened((long) id);
    }

    @Override
    @ReactMethod
    public void failed(double id, String reason) {
        NextOfferwallLayer.failed((long) id, reason);
    }

    @Override
    @ReactMethod
    public void show(String placement, String defaultWall, Promise promise) {
        try {
            final Activity host = getReactApplicationContext().getCurrentActivity();
            if (host == null) {
                // No screen to open from: the JavaScript side opens the default offerwall itself.
                promise.resolve(false);
                return;
            }
            final String place = placement == null || placement.isEmpty() ? "default" : placement;
            // The offerwall this button opened before the integration; null when the app did not pass it.
            final String own = defaultWall == null || defaultWall.isEmpty() ? null : defaultWall;
            main.post(() -> {
                try { NextOfferwall.show(host, place, own); } catch (Throwable t) { Log.e(TAG, "show failed", t); }
            });
            promise.resolve(true);
        } catch (Throwable t) {
            Log.e(TAG, "show failed", t);
            promise.resolve(false);
        }
    }

    @Override
    @ReactMethod
    public void nextRequest(Promise promise) {
        String ready;
        synchronized (lock) {
            ready = requests.poll();
            // A newer call replaces an older one that is still waiting (the JavaScript side was loaded again).
            if (ready == null) waiting = promise;
        }
        if (ready != null) promise.resolve(ready);
    }

    /** Hands one request of the core to the JavaScript side, now or as soon as it asks for the next one. */
    private void hand(String kind, long id, long number, long tagNumber, String decisionId) {
        String text;
        try {
            text = new JSONObject().put("kind", kind).put("id", id).put("number", number).put("tagNumber", tagNumber)
                    .put("decisionId", decisionId == null ? "" : decisionId).toString();
        } catch (Throwable t) {
            Log.e(TAG, "a request could not be written", t);
            return;
        }
        Promise promise;
        synchronized (lock) {
            promise = waiting;
            waiting = null;
            if (promise == null) {
                requests.add(text);
                while (requests.size() > 64) requests.poll();
            }
        }
        if (promise != null) promise.resolve(text);
    }
}
