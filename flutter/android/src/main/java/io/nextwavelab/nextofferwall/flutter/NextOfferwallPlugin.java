package io.nextwavelab.nextofferwall.flutter;

import android.app.Activity;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.nextwavelab.nextofferwall.NextOfferwall;
import io.nextwavelab.nextofferwall.NextOfferwallOptions;
import io.nextwavelab.nextofferwall.layer.NextOfferwallLayer;

/**
 * Passes the calls of the Dart side on to NEXT Offerwall Mediation for Android and asks the Dart side to run
 * the app's open calls. It decides nothing itself.
 */
public class NextOfferwallPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private static final String TAG = "NextOfferwall";
    private static final String CHANNEL = "io.nextwavelab.nextofferwall/flutter";

    private final Handler main = new Handler(Looper.getMainLooper());
    private MethodChannel channel;
    private Context context;
    private Activity activity;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), CHANNEL);
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override
    public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        activity = null;
    }

    @Override
    public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        activity = binding.getActivity();
    }

    @Override
    public void onDetachedFromActivity() {
        activity = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        boolean passedOn = false;
        try {
            passedOn = handle(call);
        } catch (Throwable t) {
            Log.e(TAG, call.method + " failed", t);
        }
        try {
            result.success(passedOn);
        } catch (Throwable ignored) {
            // The Dart side is gone; nothing to answer.
        }
    }

    private boolean handle(MethodCall call) {
        switch (call.method) {
            case "init": {
                Context c = context;
                if (c == null) return false;
                String baseUrl = call.argument("baseUrl");
                Boolean debugLogging = call.argument("debugLogging");
                NextOfferwallOptions options = baseUrl == null || baseUrl.isEmpty()
                        ? new NextOfferwallOptions(NextOfferwall.DEFAULT_BASE_URL, Boolean.TRUE.equals(debugLogging))
                        : new NextOfferwallOptions(baseUrl, Boolean.TRUE.equals(debugLogging));
                NextOfferwall.init(c, string(call, "appId"), string(call, "appKey"), options);
                NextOfferwallLayer.setOpenCancelListener((requestId, wall) -> {
                    Map<String, Object> message = new HashMap<>();
                    message.put("id", requestId);
                    send("cancel", message);
                });
                return true;
            }
            case "setUserId":
                NextOfferwall.setUserId(call.<String>argument("userId"));
                return true;
            case "setAdvertisingId":
                NextOfferwall.setAdvertisingId(call.<String>argument("advertisingId"));
                return true;
            case "registerSdkWall": {
                final long number = number(call, "number");
                NextOfferwallLayer.registerSdkWall(string(call, "wall"), Boolean.TRUE.equals(call.<Boolean>argument("isDefault")), (host, request) -> {
                    Map<String, Object> message = new HashMap<>();
                    message.put("id", request.getId());
                    message.put("number", number);
                    message.put("tagNumber", request.getTagToken());
                    message.put("decisionId", request.getDecisionId());
                    send("open", message);
                });
                return true;
            }
            case "setTag":
                NextOfferwallLayer.setTag(string(call, "wall"), number(call, "number"));
                return true;
            case "opened":
                NextOfferwallLayer.opened(number(call, "id"));
                return true;
            case "failed":
                NextOfferwallLayer.failed(number(call, "id"), call.<String>argument("reason"));
                return true;
            case "show": {
                Activity host = activity;
                // No screen to open from: the Dart side opens the default offerwall itself.
                if (host == null) return false;
                String placement = call.argument("placement");
                // defaultWall: the offerwall this button opened before the integration; absent when the app did not pass it.
                String defaultWall = call.argument("defaultWall");
                NextOfferwall.show(host, placement == null || placement.isEmpty() ? "default" : placement, defaultWall);
                return true;
            }
            default:
                return false;
        }
    }

    private void send(final String method, final Map<String, Object> message) {
        Runnable work = () -> {
            MethodChannel c = channel;
            if (c == null) return;
            try {
                c.invokeMethod(method, message);
            } catch (Throwable t) {
                Log.e(TAG, method + " could not be passed on to the Dart side", t);
            }
        };
        if (Looper.myLooper() == Looper.getMainLooper()) work.run(); else main.post(work);
    }

    private static String string(MethodCall call, String name) {
        String value = call.argument(name);
        return value == null ? "" : value;
    }

    private static long number(MethodCall call, String name) {
        Number value = call.argument(name);
        return value == null ? 0L : value.longValue();
    }
}
