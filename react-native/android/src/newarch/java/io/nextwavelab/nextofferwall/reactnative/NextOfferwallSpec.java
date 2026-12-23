package io.nextwavelab.nextofferwall.reactnative;

import com.facebook.react.bridge.ReactApplicationContext;

/** New architecture: the methods come from the class React Native generates from src/NativeNextOfferwall.ts. */
abstract class NextOfferwallSpec extends NativeNextOfferwallSpec {
    NextOfferwallSpec(ReactApplicationContext context) {
        super(context);
    }
}
