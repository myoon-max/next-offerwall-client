# NEXT Offerwall Mediation — iOS notes

What an iOS app should know besides the lines in the [integration cards](integration-cards.md).

## Web views in your app

Offerwall pages always load their newest version. For this, the cached files of the default website data store are
cleared while an offerwall page is open.

- Cookies, local storage and sign-ins stay, in offerwalls and in your own web views.
- Your own web views load their files from the network again the next time they open.
- Add `NSCameraUsageDescription` to your Info.plist. Receipt and survey offers let users take a photo, and iOS closes an app that opens the camera without it.

## adjoe

- The default way on iOS is adjoe's web page (PlaytimeWeb). You add nothing to your app for it.
- If your app already integrates adjoe's SDK, keep it and register your existing open call:

  ```swift
  NextOfferwall.registerSdkWall("<the offerwall's name as shown in the portal>") { viewController in
      // your existing call that opens this offerwall
  }
  ```

- Your app must show the App Tracking Transparency prompt (the system's "Allow tracking?" question).
- adjoe's own rule: a user needs to turn iCloud Private Relay off to use adjoe.
