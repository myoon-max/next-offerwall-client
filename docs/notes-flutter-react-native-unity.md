# NEXT Offerwall Mediation for Flutter, React Native and Unity — notes

What a Flutter, React Native or Unity app should know besides the lines in the [integration cards](integration-cards.md).
The iOS notes (`docs/notes-ios.md`) apply to these three as well: the same Android and iOS code runs underneath.

## What is the same in all three

- The same 4 steps as on Android and iOS: add the package, initialise and pass the user ID and the advertising ID,
  register the offerwalls your app already opens, call `show` where your button opened the offerwall before.
- Your app keeps its offerwalls. Nothing is removed. Mark the one your button opens today as default.
- The advertising ID is passed in by your app. NEXT Offerwall Mediation does not read it and does not show the
  tracking prompt on iOS.
- No function throws.
- Open calls. The open call you register runs in your language (Dart, JavaScript, C#). Return, or finish the returned
  future or promise, once the offerwall's own show call has been made. Do not wait for the offerwall to be closed.
  - Finish the open call within 3 seconds. If it throws or takes longer, the default offerwall opens.
- `setTag(wall, fn)` is optional. `fn` gets the decision ID right before the open call of the same offerwall runs
  (an empty text when there is none).

## Flutter

```yaml
dependencies:
  next_offerwall:
    git:
      url: https://github.com/myoon-max/next-offerwall-client.git
      path: flutter
      ref: 1.0.1
```

On Android, also add the JitPack repository line to android/build.gradle (see README).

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
- If your plugin returns an empty advertising ID (for example `advertising_id` when the user turned tracking off on iOS), pass `00000000-0000-0000-0000-000000000000` instead.

## React Native

```sh
npm install github:myoon-max/next-offerwall-client#1.0.1
```

On Android, also add the JitPack repository line to android/build.gradle (see README).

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
- iOS: CocoaPods. New projects of React Native 0.89 need one step on iOS, because this package uses CocoaPods: create
  the project with `--skip-spm`, or run `npx react-native spm deinit` and then `pod install`. The message "Package.swift
  is missing for library react-native-next-offerwall" means this step is left to do.
- React Native 0.81 with Xcode 26.6 needs one Podfile fix of its own, with or without this package: compile its `fmt`
  library as C++17.
- Expo: use a development build (`npx expo prebuild`, or EAS Build). Expo Go cannot load this package because it
  contains native code. The package can be listed under `plugins` in `app.json`; it needs no settings.
  Tested on Android and iOS with Expo 58 (an empty project plus the 4 steps builds and starts).

## Unity

Package Manager > Add package from git URL:

```
https://github.com/myoon-max/next-offerwall-client.git?path=/unity#1.0.1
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
