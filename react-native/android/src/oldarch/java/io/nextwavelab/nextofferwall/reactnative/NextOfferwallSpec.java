package io.nextwavelab.nextofferwall.reactnative;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;

/** Old architecture: the same methods as src/NativeNextOfferwall.ts, written out by hand. */
abstract class NextOfferwallSpec extends ReactContextBaseJavaModule {
    NextOfferwallSpec(ReactApplicationContext context) {
        super(context);
    }

    public abstract void configure(String appId, String appKey, String baseUrl, boolean debugLogging, Promise promise);

    public abstract void setUserId(String userId);

    public abstract void setAdvertisingId(String advertisingId);

    public abstract void registerSdkWall(String wall, boolean isDefault, double number);

    public abstract void setTag(String wall, double number);

    public abstract void opened(double id);

    public abstract void failed(double id, String reason);

    public abstract void show(String placement, String defaultWall, Promise promise);

    public abstract void nextRequest(Promise promise);
}
