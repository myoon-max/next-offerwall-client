# Changelog

All five packages (Android, iOS, Flutter, React Native, Unity) carry the same version.

## 1.0.0

First release.

- One line in the button: `show(placement, defaultWall)` opens the offerwall chosen for that tap — a web offerwall in
  its own screen, or an offerwall the app already integrated and registered with `registerSdkWall`.
- The offerwall button is never blocked: when no answer arrives in time (1.5 seconds) or anything fails, the button's
  own offerwall opens, exactly as before.
- `setTag` hands the decision ID to an offerwall's own field right before it opens.
- `setUserId` and `setAdvertisingId`. The advertising ID never leaves the device as it is.
- A web offerwall's address can carry the advertising ID as 32 characters without hyphens, for offerwalls that take
  it in that form.
- It can also carry the advertising ID in upper case, with or without hyphens.
- No dependency on any offerwall company's SDK.
- Android 5.0 (API 21) and later; iOS 13.0 and later.

Known limits

- One saved web offerwall per device is kept for opening without a connection.
- A button whose own offerwall is a web offerwall opens it only with an address the server gave.
