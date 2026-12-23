# NEXT Offerwall Mediation for Flutter, React Native and Unity — notes

What a Flutter, React Native or Unity app should know besides the lines in the [integration cards](integration-cards.md).
The iOS notes (`docs/notes-ios.md`) apply to these three as well: the same Android and iOS code runs underneath.

## What is the same in all three

- The same 4 steps as on Android and iOS: add the package, initialise and pass the user ID and the advertising ID,
  register the offerwalls your app already opens, call `show` where your button opened the offerwall before.
- Your app keeps its offerwalls. Nothing is removed. The one you mark as default opens whenever anything goes wrong.
- The advertising ID is passed in by your app. NEXT Offerwall Mediation does not read it and does not show the
  tracking prompt on iOS.
- No function throws.
- Open calls. The open call you register runs in your language (Dart, JavaScript, C#). Return, or finish the returned
  future or promise, once the offerwall's own show call has been made. Do not wait for the offerwall to be closed.
  - If the open call throws or its future or promise fails, the default offerwall opens instead.
  - If the open call has not finished within the time the server sets (`open_ack_timeout_ms`, 3 seconds unless
    changed) and your app's screen is still in front, the default offerwall opens instead. An open call that has not
    started by then is skipped.
- `setTag(wall, fn)` is optional. `fn` gets the decision ID right before the open call of the same offerwall runs
  (an empty text when the offerwall opens without a decision).

## Flutter

```yaml
dependencies:
  next_offerwall:
    git:
      url: https://github.com/myoon-max/next-offerwall-client.git
      path: flutter
```

```dart
await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(adId);
NextOfferwall.registerSdkWall('adjoe', isDefault: true, open: () => showAdjoe());
NextOfferwall.show(placement: 'main');
```

- Flutter 3.41 or later.
- Tested on Android and iOS with Flutter 3.50.3 and 3.41.9 (an empty project plus these lines builds and starts).
- iOS: Swift Package Manager (the default since Flutter 3.44; tested with 3.50.3) and CocoaPods (tested with 3.41.9).

## React Native

```sh
npm install github:myoon-max/next-offerwall-client
```

```js
import NextOfferwall from 'react-native-next-offerwall';

await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(adId);
NextOfferwall.registerSdkWall('tapjoy', { isDefault: true, open: () => showTapjoy() });
NextOfferwall.show({ placement: 'main' });
```

- New architecture and old architecture. TypeScript types are included.
- Tested on Android and iOS with React Native 0.89.0 (new architecture) and 0.81.6 (old architecture).
- iOS: CocoaPods. New projects of React Native 0.89 use Swift Package Manager unless they are created with
  `--skip-spm`. With Swift Package Manager the React Native tools stop with "Package.swift is missing for library
  react-native-next-offerwall": the package has no Swift package manifest yet. Until it has, create the project with
  `--skip-spm`, or run `npx react-native spm deinit` and then `pod install`.
- React Native 0.81 with Xcode 26.6: a project does not build as it is, with or without this package (the `fmt` library
  that React Native 0.81 brings along fails to compile). The test project used the common fix in the Podfile, which
  compiles that one library as C++17.
- Expo: use a development build (`npx expo prebuild`, or EAS Build). Expo Go cannot load this package because it
  contains native code. The package can be listed under `plugins` in `app.json`; it needs no settings.
  Tested on Android and iOS with Expo 58 (an empty project plus the 4 steps builds and starts).

## Unity

Package Manager > Add package from git URL:

```
https://github.com/myoon-max/next-offerwall-client.git?path=/unity
```

```csharp
NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
NextOfferwall.SetUserId(userId);
NextOfferwall.SetAdvertisingId(adId);
NextOfferwall.RegisterSdkWall("adjoe", () => { /* existing open call */ }, isDefault: true);
NextOfferwall.Show("main");
```

- Open calls run on Unity's main thread.
- In the Unity Editor there is no Android or iOS underneath: `Show` opens your default offerwall directly.

## TyrAds

In these three, TyrAds is used through the TyrAds integration your app already has: register its open call with
`registerSdkWall`.
