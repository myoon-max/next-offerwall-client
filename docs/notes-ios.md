# NEXT Offerwall Mediation — iOS notes

What an iOS app should know besides the lines in the [integration cards](integration-cards.md).

## Web cache of your app

While an offerwall web page is open, NEXT Offerwall Mediation empties the web cache of your app (the files
`WKWebView` keeps on disk and in memory for the default website data store). It does this when the page opens
and again after each page has loaded, so that an offerwall page is always loaded from its server.

- Cookies and local storage are kept. A user stays signed in to an offerwall between openings.
- If your app has other web views that use the default website data store, their cached files are removed too.
  Those web views keep working; they load their files from the network again the next time. Nothing else of
  theirs is changed.

## adjoe

- The default way on iOS is adjoe's web page (PlaytimeWeb). You add nothing to your app for it.
- If your app already integrates adjoe's SDK, keep it and register your existing open call:

  ```swift
  NextOfferwall.registerSdkWall("<the offerwall's name as shown in the portal>") { viewController in
      // your existing call that opens this offerwall
  }
  ```

- Your app must show the App Tracking Transparency prompt (the system's "Allow tracking?" question).
- Users who have iCloud Private Relay turned on cannot use adjoe.

## TyrAds

- TyrAds is supported in apps built with Unity, Flutter or React Native. TyrAds publishes no SDK for a native
  (Swift or Objective-C) app.
- In those apps, keep your TyrAds integration and register your existing open call with `registerSdkWall`.

