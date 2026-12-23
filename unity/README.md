# NEXT Offerwall Mediation for Unity

Unity package `com.nextwavelab.next-offerwall` (Android and iOS). Add it in the Package Manager with the git address
of this repository and `?path=/unity`.

Requires Unity 6 (6000.0) or later. Unity 2022.3 and older are not supported: their Android build tools
cannot build the Kotlin 2 code the package uses.

```csharp
NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
NextOfferwall.SetUserId(userId);
NextOfferwall.SetAdvertisingId(adId);
NextOfferwall.RegisterSdkWall("adjoe", () => { /* your existing open call */ }, isDefault: true);
NextOfferwall.Show("main");
```

What is in the package:

- `Runtime/` C# code. It passes calls on and runs your open calls on Unity's main thread. It decides nothing.
- `Plugins/Android/next-offerwall.aar`, `Plugins/iOS/NextOfferwall.xcframework`: NEXT Offerwall Mediation for Android
  and iOS (the cores). Both files are built by this repository's CI from the same commit; they are not edited by hand.
- `Plugins/Android/NextOfferwall.androidlib`: adds the Kotlin standard library to the Android build.
- `Plugins/iOS/NextOfferwallUnity.mm`, `Editor/`: the connection to the iOS core and the step that embeds it in the app.

In the Unity Editor there is no Android or iOS underneath, so `Show` opens your default offerwall directly.
