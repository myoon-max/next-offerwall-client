# Changelog

All five packages (Android, iOS, Flutter, React Native, Unity) carry the same version.

## 1.0.1

- Works in Android apps that use Kotlin 1.8 or later.
- Web offerwalls open in their mobile layout on iPad.
- Integration cards: how to register the offerwall a button opened before on MyChips (Flutter, Unity) and TNK.
- README: minimum versions for every platform.
- The default server address is now https://nextofferwall.com. The previous address keeps working.
- Android 7.0 and lower use https://next-offerwall.vercel.app, because the system TLS of Android 7.0 cannot connect to
  https://nextofferwall.com.
- Android: a server answer that arrives a few bytes at a time no longer holds up later requests.
- Setting the device clock forward and back no longer delays the next settings update.
- Opens recorded on the device are no longer all lost when their saved copy is damaged.
- Opens recorded on the device are still sent after the settings were turned off or the app ID was changed.
- A log line names a user ID longer than 255 characters, and a placement that is not 1-64 characters of
  A-Z, a-z, 0-9, _ . : -.
- Update from 1.0.0 by changing the version number. Your existing calls stay the same. If your app uses MyChips on
  Flutter or Unity, or TNK, read its card once more.

## 1.0.0

First release.

- One line in the button: `show(placement, defaultWall)` opens the offerwall chosen for that tap — a web offerwall in
  its own screen, or an offerwall the app already integrated and registered with `registerSdkWall`.
- When no other offerwall is chosen for a tap, the button's own offerwall opens, exactly as before.
- `setTag` hands the decision ID to an offerwall's own field right before it opens.
- `setUserId` and `setAdvertisingId`. The advertising ID never leaves the device as it is.
- A web offerwall's address can carry the advertising ID as 32 characters without hyphens, for offerwalls that take
  it in that form.
- It can also carry the advertising ID in upper case, with or without hyphens.
- No dependency on any offerwall company's SDK.
- Android 5.0 (API 21) and later; iOS 13.0 and later.

Good to know

- If a button's own offerwall is a web offerwall, turn it on in the portal.
