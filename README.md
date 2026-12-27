# NEXT Offerwall Mediation

NEXT Offerwall Mediation lets an app open the offerwall chosen for each tap: a web offerwall in its own screen, or an offerwall the app already integrated.

Version 1.0.1 — see [CHANGELOG.md](CHANGELOG.md).

- **Integration cards** (every line to add, per offerwall and platform): [docs/integration-cards.md](docs/integration-cards.md)
- Platform notes: [iOS](docs/notes-ios.md) · [Flutter, React Native, Unity](docs/notes-flutter-react-native-unity.md)

## Requirements

- Android 5.0 (API 21) or later. Kotlin 1.8 or later in an app that uses Kotlin.
- iOS 13.0 or later.
- Flutter 3.41 or later (Dart 3.11).
- React Native 0.76 or later. Expo SDK 52 or later, with a development build.
- Unity 6 (6000.0) or later.

Get your App ID and App Key in the portal.

If your app targets Android 13 (API level 33) or higher: declare the `com.google.android.gms.permission.AD_ID` permission in your app, so that your app can
read the advertising ID.

Add `NSCameraUsageDescription` to your Info.plist. Receipt and survey offers let users take a photo, and iOS closes an app that opens the camera without it.

`baseUrl` (an option of `init`, on iOS `configure`) points the app at a test server. Leave it out of release builds.

## Install

All five packages come from this repository at the same tag. The tag is the version (`1.0.1`).

**Android** (Android 5.0 / API 21 or later) — `settings.gradle.kts` and your app's `build.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        maven { url = uri("https://jitpack.io") }
    }
}
```

```kotlin
dependencies {
    implementation("com.github.myoon-max:next-offerwall-client:1.0.1")
}
```

**iOS** (iOS 13.0 or later) — Xcode > File > Add Package Dependencies:

```
https://github.com/myoon-max/next-offerwall-client.git
```

**Flutter** (Flutter 3.41 or later) — `pubspec.yaml`:

```yaml
dependencies:
  next_offerwall:
    git:
      url: https://github.com/myoon-max/next-offerwall-client.git
      path: flutter
      ref: 1.0.1
```

**React Native**:

```sh
npm install github:myoon-max/next-offerwall-client#1.0.1
```

**Unity** — Package Manager > Add package from git URL:

```
https://github.com/myoon-max/next-offerwall-client.git?path=/unity#1.0.1
```

Flutter and React Native apps also add the JitPack line shown under Android to their Android project: the Android
part of both packages comes from there.

## What is in this repository

| Folder | Contents |
|---|---|
| `android/next-offerwall` | NEXT Offerwall Mediation for Android (Kotlin). No third-party dependencies. It never bundles or references another offerwall company's code. |
| `ios`, `Package.swift` | NEXT Offerwall Mediation for iOS (Swift). |
| `flutter` | NEXT Offerwall Mediation for Flutter (package `next_offerwall`). |
| `react-native`, `package.json` | NEXT Offerwall Mediation for React Native (package `react-native-next-offerwall`). The package is the repository root plus the `react-native` folder, because npm cannot install a subfolder of a git repository. |
| `unity` | NEXT Offerwall Mediation for Unity (package `com.nextwavelab.next-offerwall`). |
| `docs` | Integration cards and platform notes. |

## License

Copyright 2026 Nextwave Lab. Licensed under the [Apache License, Version 2.0](LICENSE).
