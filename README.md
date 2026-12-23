# NEXT Offerwall Mediation

NEXT Offerwall Mediation lets an app open the offerwall chosen for each tap: a web offerwall in its own screen, or an offerwall the app already integrated.

Version 1.0.0 — see [CHANGELOG.md](CHANGELOG.md).

- **Integration cards** (every line to add, per offerwall and platform): [docs/integration-cards.md](docs/integration-cards.md)
- Platform notes: [iOS](docs/notes-ios.md) · [Flutter, React Native, Unity](docs/notes-flutter-react-native-unity.md)

## Install

All five packages come from this repository at the same tag. The tag is the version (`1.0.0`).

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
    implementation("com.github.myoon-max:next-offerwall-client:1.0.0")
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
      ref: 1.0.0
```

**React Native**:

```sh
npm install github:myoon-max/next-offerwall-client#1.0.0
```

**Unity** — Package Manager > Add package from git URL:

```
https://github.com/myoon-max/next-offerwall-client.git?path=/unity#1.0.0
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
