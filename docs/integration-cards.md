# Integration cards

One card = one offerwall on one platform. Each card lists every line you add for that offerwall, in order.
The offerwall's own SDK stays in your app exactly as it is today; nothing is removed.

**What you add, on every platform**

| Step | Line | What it is for |
|---|---|---|
| Start | `init` (iOS: `configure`), `setUserId`, `setAdvertisingId` | At app start, again after a login, and on iOS again after the user answers the tracking prompt (the ID is all zeros until then). Call `setAdvertisingId` again when your app returns to the foreground, so a changed tracking setting is picked up. Never leave the advertising ID empty: when the user has turned ad tracking off, pass the all-zero ID the system gives you as it is. NEXT Offerwall Mediation needs it for every tap. |
| Open code | `registerSdkWall("<name>") { the open call your app already uses }` | Tells NEXT Offerwall Mediation how to open that offerwall. |
| Decision ID | `setTag("<name>") { id -> the offerwall's own field }` | One line. It runs right before your open call. |
| Button | `show(placement, defaultWall)` | Replaces the open call in your button. `defaultWall` is the offerwall this button opened before. |

**Two things to get right**

1. **Same user ID.** Pass the *same variable* to `setUserId` and to the offerwall's SDK. Do the same for the advertising ID. Show the offerwall button only to users who have a user ID, so every reward reaches someone. When a user logs out, call setUserId(null). The user ID is not stored on the device, so call setUserId again each time your app starts.
2. **The decision ID line.** Copy it exactly as the card shows it. It is called with an empty string when there is
   nothing to pass, so an earlier ID is never sent again. Do not add an `if` around it.

Use `show` on every button that opens an offerwall without naming one. A button that shows an offerwall's name (for
example a "Tapjoy" tile in a list of offerwalls) keeps opening that offerwall as it does today. Wherever your app opens
an offerwall's SDK directly, run the same decision ID line with an empty string right before that open call, so that an
earlier ID is not sent again.

Rewards and revenue are counted the same with or without the decision ID.

**How to check your integration:** finish one offer on a test device, then look at the integration check in the portal.
It turns green when the offer in the "What counts" column below has arrived. Where a card has a decision ID line, that
offer must also carry the decision ID. TNK, adjoe on Unity and Tapjoy's basic way have no decision ID line and turn
green without one.

| Offerwall | Only checks the wiring | What counts |
|---|---|---|
| MyChips | The sandbox Test Offer (it carries no decision ID) | One real offer finished on a live ad unit |
| BitLabs | The Callback Tester in BitLabs' dashboard | One real offer finished |
| Tapjoy | — | Register the test device's advertising ID as a test device at Tapjoy, then finish one test offer |
| adjoe | — | Register the test device (GAID or IDFA) at adjoe, then finish one game |
| TNK | — | Register the advertising ID (32 characters, lower case) at TNK, then finish one real offer while the app is in "test" status |

Offerwall names used in the cards: `mychips`, `bitlabs`, `tapjoy`, `adjoe`, `tnk`.

- [MyChips](#mychips) · [BitLabs](#bitlabs) · [Tapjoy](#tapjoy) · [adjoe](#adjoe) · [TNK](#tnk)

In every card, `userId` and `advertisingId` are your app's own variables.

---

## MyChips

The decision ID goes into `aff_sub5`.

> Add the `aff_sub5` line. MyChips works both ways: through the web view, and through the MyChips SDK your app already has.
> If your app already uses `aff_sub5` for something else, leave the decision ID line out. Rewards and revenue are counted the same.

**If your app gives MyChips rewards itself today** (`CheckReward` on Android, `checkReward` on Flutter, `getReward` on iOS, `GetReward` on React Native, `OnRewardReceived` on Unity), move them to your server in this order:

1. Create a new ad unit without Self-Managed Currency and put it in your next app update. If you open MyChips in a webview, enter the new ad unit in the portal too. On Unity, leave the ad unit in your MyChips settings as it is and enter the new one in the portal only. Give the new ad unit the same Margin and Virtual Currency settings as your current one, or the same offer pays a different reward.
2. Before you release that update, pick the new ad unit in the list at the top of MyChips Settings and paste the reward postback URL there only. Leave the global postback as it is.
3. Keep your current ad unit and that reward code in the update too, so users still get rewards for offers they already started.
4. Add the chargeback postback URL once most of your users are on the new version.

If your app gives MyChips rewards itself and doesn't set a MyChips user ID today, leave the MyChips user ID line out (`MCOfferwallSDK.SetUserId` or `setUserId`) and use the web view for MyChips. A new user ID hides the rewards of offers users already started.

### MyChips · Android

Official guide: <https://docs.mychips.io/android/install-sdk> · checked with `io.mychips:offerwall:1.3.0`

```kotlin
// Start
MCOfferwallSDK.Init(context, "YOUR_MYCHIPS_API_KEY")
MCOfferwallSDK.SetUserId(userId)
MCOfferwallSDK.SetAdvertisingId(advertisingId)
NextOfferwall.init(context, "YOUR_APP_ID", "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code
NextOfferwall.registerSdkWall("mychips") { activity ->
    MCOfferwallController(activity).Show("YOUR_AD_UNIT_ID")
}

// Decision ID
NextOfferwall.setTag("mychips") { id -> MCOfferwallSDK.SetAffSub5(id) }

// Button
NextOfferwall.show(activity, "main", "mychips")
```

- The method is `SetAffSub5` with a capital `S`. MyChips' guide shows `setAffSub5`, which SDK 1.3.0 does not have.

### MyChips · iOS

Official guide: <https://docs.mychips.io/ios/install-sdk> · checked with `mychips-ios-sdk` 1.2.0

```swift
// Start
MCOfferwallSDK.shared.configure(apiKey: "YOUR_MYCHIPS_API_KEY")
MCOfferwallSDK.shared.setUserId(userId: userId)
MCOfferwallSDK.shared.setIdfa(idfa: advertisingId)
NextOfferwall.configure(appId: "YOUR_APP_ID", appKey: "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code
NextOfferwall.registerSdkWall("mychips") { viewController in
    viewController.present(MCWebViewController(adunitId: "YOUR_AD_UNIT_ID"), animated: true)
}

// Decision ID
NextOfferwall.setTag("mychips") { id in MCOfferwallSDK.shared.setAffSub5(id) }

// Button
NextOfferwall.show(from: viewController, placement: "main", defaultWall: "mychips")
```

### MyChips · React Native

Official guide: <https://docs.mychips.io/react-native/install-sdk> · checked with `mychips-react-sdk` 1.1.0

```tsx
// Start
MCOfferwallSDK.init('YOUR_MYCHIPS_API_KEY');
await MCOfferwallSDK.setUserId(userId);
await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code: go to your screen that shows <MCOfferwallView adunitId="YOUR_AD_UNIT_ID" />
NextOfferwall.registerSdkWall('mychips', { open: () => openMyChipsScreen() });

// Decision ID
NextOfferwall.setTag('mychips', (id) => MCOfferwallSDK.setAffSub5(id));

// Button
NextOfferwall.show({ placement: 'main', defaultWall: 'mychips' });
```

- Write the decision ID line exactly like this (the arrow function returns the promise). This plugin keeps `aff_sub5`
  on the device, also across app restarts; the line overwrites it before every open.

### MyChips · Flutter

Official guide: <https://docs.mychips.io/flutter/install-sdk> · checked with `my_chips_flutter_sdk` 1.2.0

```dart
// Start
await MCOfferwallSdk.instance.init('YOUR_MYCHIPS_API_KEY');
await MCOfferwallSdk.instance.setUserId(userId);
await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code
NextOfferwall.registerSdkWall('mychips', open: () {
  navigator.push(MaterialPageRoute(builder: (context) => OfferwallPage(adunitId: 'YOUR_AD_UNIT_ID')));
});

// Decision ID
NextOfferwall.setTag('mychips', (id) => MCOfferwallSdk.instance.setAffSub5(id));

// Button
NextOfferwall.show(placement: 'main', defaultWall: 'mychips');
```

- `setAffSub5` is a method of `MCOfferwallSdk.instance`. MyChips' guide writes it as `MCOfferwallSDK.setAffSub5`, which does not compile.
- pub.dev lists this plugin for Android. On iOS, register the open call your app already uses for MyChips under the same
  name, so that the button can open MyChips on both systems:

  ```dart
  NextOfferwall.registerSdkWall('mychips', open: () {
    if (Platform.isIOS) { openYourMyChipsPageOnIos(); } else { navigator.push(MaterialPageRoute(builder: (context) => OfferwallPage(adunitId: 'YOUR_AD_UNIT_ID'))); }
  });
  ```

  If your app has no MyChips on iOS, choose the web view for MyChips in the portal instead, and register the open call
  on Android only (`if (Platform.isAndroid) { NextOfferwall.registerSdkWall('mychips', ...); }`). Android and iOS then
  both open MyChips in the web view, and your Android MyChips SDK stays as the Android button's own offerwall.

### MyChips · Unity

Keep the MyChips SDK your app already has; nothing is removed. On Unity, NEXT Offerwall Mediation opens MyChips in the
web view: set MyChips up as a web view offerwall in the portal (its web view link saved). Register the open call your
app already uses all the same, as the button's own offerwall:

```csharp
NextOfferwall.RegisterSdkWall("mychips", () => OpenMyChipsAsYourAppDoesToday());
NextOfferwall.Show("main", "mychips");
```

---

## BitLabs

Add the card for your platform, and choose the web view for BitLabs in the portal. `show` then opens BitLabs in the web
view, and the BitLabs SDK your app already has stays as the button's own offerwall.

The decision ID goes into the tag `next_did`.

### BitLabs · Android

Official guide: <https://developer.bitlabs.ai/docs/android-sdk-v3> · checked with `com.prodege.bitlabs:core:5.1.0`

```kotlin
// Start
val bitlabs = BitLabs.OFFERWALL.create("YOUR_BITLABS_APP_TOKEN", userId)
NextOfferwall.init(context, "YOUR_APP_ID", "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code
NextOfferwall.registerSdkWall("bitlabs") { activity -> bitlabs.launch(activity) }

// Decision ID
NextOfferwall.setTag("bitlabs") { id ->
    if (id.isEmpty()) bitlabs.tags.remove("next_did") else bitlabs.tags["next_did"] = id
}

// Button
NextOfferwall.show(activity, "main", "bitlabs")
```

- Create the offerwall object again with the new user ID after a login.

### BitLabs · iOS

Official SDK: <https://github.com/BitBurst-GmbH/bitlabs-ios-sdk> · checked with 4.2.0

```swift
// Start
let bitlabs = BitLabs.OFFERWALL.create(token: "YOUR_BITLABS_APP_TOKEN", uid: userId)
NextOfferwall.configure(appId: "YOUR_APP_ID", appKey: "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code
NextOfferwall.registerSdkWall("bitlabs") { viewController in bitlabs.launch(parent: viewController) }

// Decision ID
NextOfferwall.setTag("bitlabs") { id in
    if id.isEmpty { bitlabs.tags.removeValue(forKey: "next_did") } else { bitlabs.tags["next_did"] = id }
}

// Button
NextOfferwall.show(from: viewController, placement: "main", defaultWall: "bitlabs")
```

### BitLabs · React Native

Official guide: <https://developer.bitlabs.ai/docs/react-native-sdk> · checked with `bitlabs` 2.1.1

```tsx
// Start
BitLabsOfferwall.init('YOUR_BITLABS_APP_TOKEN', userId);
await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code
NextOfferwall.registerSdkWall('bitlabs', { open: () => BitLabsOfferwall.launch() });

// Decision ID
NextOfferwall.setTag('bitlabs', (id) => BitLabsOfferwall.setTags({ next_did: id }));

// Button
NextOfferwall.show({ placement: 'main', defaultWall: 'bitlabs' });
```

- If your app sets other BitLabs tags, pass them in the same `setTags` call: on iOS this plugin replaces all tags with the ones you pass.

### BitLabs · Flutter

Official plugin: <https://pub.dev/packages/bitlabs> · checked with 4.1.1

```dart
// Start
BitLabs.instance.init('YOUR_BITLABS_APP_TOKEN', userId);
await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code
NextOfferwall.registerSdkWall('bitlabs', open: () => BitLabs.instance.launchOfferWall(context));

// Decision ID
NextOfferwall.setTag('bitlabs', (id) => BitLabs.instance.addTag('next_did', id));

// Button
NextOfferwall.show(placement: 'main', defaultWall: 'bitlabs');
```

### BitLabs · Unity

Official plugin: <https://github.com/BitBurst-GmbH/bitlabs-unity> · checked with 4.1.0

```csharp
// Start
BitLabs.Init("YOUR_BITLABS_APP_TOKEN", userId);
NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
NextOfferwall.SetUserId(userId);
NextOfferwall.SetAdvertisingId(advertisingId);

// Open code
NextOfferwall.RegisterSdkWall("bitlabs", () => BitLabs.LaunchOfferWall());

// Decision ID
NextOfferwall.SetTag("bitlabs", id => BitLabs.AddTag("next_did", id));

// Button
NextOfferwall.Show("main", "bitlabs");
```

---

## Tapjoy

For apps that use a self-managed currency in Tapjoy: the kind that sends rewards to your own server.

There are two ways. **Use the basic one** unless Tapjoy's newer reward callback is already on for your app.

| | Basic | With the decision ID (optional) |
|---|---|---|
| Your Tapjoy reward callback | Stays exactly as it is today | Tapjoy's newer reward callback must already be on for your app |
| Decision ID line | None | `setCustomParameter` |
| Anything to ask Tapjoy support | Nothing | Nothing new, if the newer callback is already on |

Both ways count rewards and revenue the same. If your app already uses `setCustomParameter` for something else, leave the decision ID line out.

**When Tapjoy has nothing to show**, the button's own offerwall opens right away. The `nothing to show` line in each card does this.

**Add that line only on a button whose own offerwall is another offerwall.** On a button that opened Tapjoy before
(`defaultWall` is `"tapjoy"`), register your open code exactly as it is today, without that line. Each card shows both.

Tapjoy's guides (they moved to Unity's site) show user ID calls that the current SDK does not have. Use the calls in the cards.

### Tapjoy · Android

Official guide: <https://docs.unity.com/en-us/grow/offerwall/android/introduction/quickstart> · checked with `com.tapjoy:tapjoy-android-sdk:14.9.0`

```kotlin
// Start
val flags = Hashtable<String, Any>()
flags[TapjoyConnectFlag.USER_ID] = userId
Tapjoy.connect(context.applicationContext, "YOUR_TAPJOY_SDK_KEY", flags)
Tapjoy.setUserID(userId, null)          // again after a login
NextOfferwall.init(context, "YOUR_APP_ID", "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code (offerwall is the TJPlacement your app requests ahead, as it does today)
NextOfferwall.registerSdkWall("tapjoy") { _ ->
    check(offerwall.isContentReady) { "Tapjoy has nothing to show" }   // the button's own offerwall opens
    offerwall.showContent()
}

// Button (this button opened MyChips before)
NextOfferwall.show(activity, "main", "mychips")
```

On a button that opened Tapjoy before, leave the `nothing to show` line out — the open code is what your app runs today:

```kotlin
NextOfferwall.registerSdkWall("tapjoy") { activity -> openTapjoyAsYourAppDoesToday(activity) }
NextOfferwall.show(activity, "main", "tapjoy")
```

Optional, with the decision ID — replace the open code above with these two:

```kotlin
// Decision ID
NextOfferwall.setTag("tapjoy") { id -> Tapjoy.setCustomParameter(id) }

// Open code: request here, after the line above has run; show when ready
NextOfferwall.registerSdkWall("tapjoy") { activity ->
    Tapjoy.getPlacement("YOUR_PLACEMENT_NAME", object : TJPlacementListener {
        override fun onContentReady(placement: TJPlacement) { placement.showContent() }
        override fun onRequestSuccess(placement: TJPlacement) {
            if (!placement.isContentAvailable) openYourDefaultOfferwall(activity)
        }
        override fun onRequestFailure(placement: TJPlacement, error: TJError) { openYourDefaultOfferwall(activity) }
        override fun onContentShow(placement: TJPlacement) {}
        override fun onContentDismiss(placement: TJPlacement) {}
    }).requestContent()
}
```

- Tapjoy attaches the custom parameter to placement requests made *after* it is set. A placement requested earlier does not carry it.
- `openYourDefaultOfferwall` is the open call your app already has for the offerwall this button opened before. If your app
  gives Tapjoy a time limit, call it when the limit runs out too, and do not show Tapjoy after that.
- On a button that opened Tapjoy before, there is no other offerwall to open: in those callbacks do what your app does today.
- The user ID call is `Tapjoy.setUserID(userId, listener)`. `Tapjoy.setUserId(userId)` from Tapjoy's guide does not exist in 14.9.0.
- Tapjoy SDK 14.9.0 opens only on Android 7.0 (API 24) or later.

### Tapjoy · iOS

Official guide: <https://docs.unity.com/en-us/grow/offerwall/ios/introduction/quickstart> · checked with Tapjoy SDK 14.9.0

```swift
// Start
Tapjoy.connect("YOUR_TAPJOY_SDK_KEY", options: [TJC_OPTION_USER_ID: userId])
Tapjoy.setUserIDWithCompletion(userId) { _, _ in }      // again after a login
NextOfferwall.configure(appId: "YOUR_APP_ID", appKey: "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Open code (offerwall is the TJPlacement your app requests ahead, as it does today)
struct TapjoyHasNothingToShow: Error {}
NextOfferwall.registerSdkWall("tapjoy") { viewController in
    guard offerwall.isContentReady else { throw TapjoyHasNothingToShow() }   // the button's own offerwall opens
    offerwall.showContent(with: viewController)
}

// Button (this button opened MyChips before)
NextOfferwall.show(from: viewController, placement: "main", defaultWall: "mychips")
```

On a button that opened Tapjoy before, leave the `nothing to show` line out — the open code is what your app runs today:

```swift
NextOfferwall.registerSdkWall("tapjoy") { viewController in openTapjoyAsYourAppDoesToday(from: viewController) }
NextOfferwall.show(from: viewController, placement: "main", defaultWall: "tapjoy")
```

Optional, with the decision ID — replace the open code above with these two:

```swift
// Decision ID
NextOfferwall.setTag("tapjoy") { id in Tapjoy.setCustomParameter(id) }

// Open code: request here, after the line above has run; your TJPlacementDelegate shows it when it is ready
NextOfferwall.registerSdkWall("tapjoy") { viewController in
    TJPlacement(name: "YOUR_PLACEMENT_NAME", delegate: showWhenReady)?.requestContent()
}
```

- Tapjoy attaches the custom parameter to placement requests made *after* it is set. A placement requested earlier does not carry it.
- In your `TJPlacementDelegate`, when the request fails, comes back without content, or your time limit runs out, call the
  open call your app already has for the offerwall this button opened before, and do not show Tapjoy after that.
- On a button that opened Tapjoy before, there is no other offerwall to open: in those callbacks do what your app does today.
- The user ID call is `Tapjoy.setUserIDWithCompletion`. `Tapjoy.setUserID(userId)` from Tapjoy's guide is not in SDK 14.9.0.

### Tapjoy · React Native

Official guide: <https://docs.unity.com/en-us/grow/offerwall/react-native/introduction/quickstart> · checked with `tapjoy-react-native-sdk` 14.9.0

```tsx
// Start
await Tapjoy.connect('YOUR_TAPJOY_SDK_KEY', { TJC_OPTION_USER_ID: userId });
await Tapjoy.setUserId(userId);          // again after a login
await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code (offerwall is the TJPlacement your app requests ahead, as it does today)
NextOfferwall.registerSdkWall('tapjoy', {
  open: () => {
    if (!offerwall.isContentReady()) throw new Error('Tapjoy has nothing to show');   // the button's own offerwall opens
    offerwall.showContent();
  },
});

// Button (this button opened MyChips before)
NextOfferwall.show({ placement: 'main', defaultWall: 'mychips' });
```

On a button that opened Tapjoy before, leave the `nothing to show` line out — the open code is what your app runs today:

```tsx
NextOfferwall.registerSdkWall('tapjoy', { open: () => openTapjoyAsYourAppDoesToday() });
NextOfferwall.show({ placement: 'main', defaultWall: 'tapjoy' });
```

Optional, with the decision ID — replace the open code above with these two:

```tsx
// Decision ID
NextOfferwall.setTag('tapjoy', (id) => Tapjoy.setCustomParameter(id));

// Open code: request here, after the line above has run; show when ready, give up after 2 seconds
NextOfferwall.registerSdkWall('tapjoy', {
  open: () => new Promise<void>((resolve, reject) => {
    const placement = new TJPlacement('YOUR_PLACEMENT_NAME');
    let done = false;
    const giveUp = () => { if (!done) { done = true; reject(new Error('Tapjoy has nothing to show')); } };
    const timer = setTimeout(giveUp, 2000);
    placement.on(TJPlacement.CONTENT_IS_READY, () => {
      if (done) return;                  // too late: the button's own offerwall is already open
      done = true; clearTimeout(timer); placement.showContent(); resolve();
    });
    placement.on(TJPlacement.REQUEST_DID_FAIL, giveUp);
    placement.on(TJPlacement.REQUEST_DID_SUCCEED, () => { if (!placement.isContentAvailable()) giveUp(); });
    placement.requestContent();
  }),
});
```

- Keep the 2 seconds. After a longer wait the button's own offerwall opens by itself, and Tapjoy must not appear on top of it.
- On a button that opened Tapjoy before, keep the 2 seconds as well, and turn on at least one web offerwall in the portal.
  It opens when Tapjoy has nothing to show.
- The user ID call is `Tapjoy.setUserId`. `Tapjoy.setUserID` from Tapjoy's guide does not exist in 14.9.0.

### Tapjoy · Flutter

Official guide: <https://docs.unity.com/en-us/grow/offerwall/flutter/introduction/quickstart> · checked with `tapjoy_offerwall` 14.6.0

```dart
// Start
await Tapjoy.connect(sdkKey: 'YOUR_TAPJOY_SDK_KEY', options: {});
await Tapjoy.setUserID(userId: userId);  // again after a login
await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Open code (offerwall is the TJPlacement your app requests ahead, as it does today)
NextOfferwall.registerSdkWall('tapjoy', open: () async {
  if (!await offerwall.isContentReady()) throw StateError('Tapjoy has nothing to show');   // the button's own offerwall opens
  await offerwall.showContent();
});

// Button (this button opened MyChips before)
NextOfferwall.show(placement: 'main', defaultWall: 'mychips');
```

On a button that opened Tapjoy before, leave the `nothing to show` line out — the open code is what your app runs today:

```dart
NextOfferwall.registerSdkWall('tapjoy', open: () => openTapjoyAsYourAppDoesToday());
NextOfferwall.show(placement: 'main', defaultWall: 'tapjoy');
```

Optional, with the decision ID — replace the open code above with these two:

```dart
// Decision ID
NextOfferwall.setTag('tapjoy', (id) => Tapjoy.setCustomParameter(id));

// Open code: request here, after the line above has run; show when ready, give up after 2 seconds
NextOfferwall.registerSdkWall('tapjoy', open: () async {
  final ready = Completer<bool>();
  void answer(bool value) { if (!ready.isCompleted) ready.complete(value); }
  final placement = await TJPlacement.getPlacement(
    placementName: 'YOUR_PLACEMENT_NAME',
    onContentReady: (placement) => answer(true),
    onRequestFailure: (placement, error) => answer(false),
  );
  await placement.requestContent();
  final show = await ready.future.timeout(const Duration(seconds: 2), onTimeout: () => false);
  if (!show) throw StateError('Tapjoy has nothing to show');   // the button's own offerwall opens
  await placement.showContent();
});
```

- Keep the 2 seconds. After a longer wait the button's own offerwall opens by itself, and Tapjoy must not appear on top of it.
- On a button that opened Tapjoy before, keep the 2 seconds as well, and turn on at least one web offerwall in the portal.
  It opens when Tapjoy has nothing to show.

### Tapjoy · Unity

Official guide: <https://docs.unity.com/en-us/grow/offerwall/unity/introduction/quickstart> · checked with Tapjoy Unity plugin 14.9.0

```csharp
// Start
var flags = new Dictionary<string, object> { { "TJC_OPTION_USER_ID", userId } };
Tapjoy.Connect("YOUR_TAPJOY_SDK_KEY", flags);
Tapjoy.SetUserID(userId);               // again after a login
NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
NextOfferwall.SetUserId(userId);
NextOfferwall.SetAdvertisingId(advertisingId);

// Open code (offerwall is the TJPlacement your app requests ahead, as it does today)
NextOfferwall.RegisterSdkWall("tapjoy", () =>
{
    if (!offerwall.IsContentReady()) throw new InvalidOperationException("Tapjoy has nothing to show");   // the button's own offerwall opens
    offerwall.ShowContent();
});

// Button (this button opened MyChips before)
NextOfferwall.Show("main", "mychips");
```

On a button that opened Tapjoy before, leave the `nothing to show` line out — the open code is what your app runs today:

```csharp
NextOfferwall.RegisterSdkWall("tapjoy", () => OpenTapjoyAsYourAppDoesToday());
NextOfferwall.Show("main", "tapjoy");
```

Optional, with the decision ID — replace the open code above with these two:

```csharp
// Decision ID
NextOfferwall.SetTag("tapjoy", id => Tapjoy.SetCustomParameter(id));

// Open code: request here, after the line above has run; your placement callbacks show it when it is ready
NextOfferwall.RegisterSdkWall("tapjoy", () => TJPlacement.CreatePlacement("YOUR_PLACEMENT_NAME").RequestContent());
```

- Tapjoy attaches the custom parameter to placement requests made *after* it is set. A placement requested earlier does not carry it.
- In your placement callbacks, when the request fails, comes back without content, or your time limit runs out, call the
  open call your app already has for the offerwall this button opened before, and do not show Tapjoy after that.
- On a button that opened Tapjoy before, there is no other offerwall to open: in those callbacks do what your app does today.
- The connect flags are a `Dictionary<string, object>`. Tapjoy's guide shows `Dictionary<string, string>`, which plugin 14.9.0 does not accept.

---

## adjoe

Playtime SDK 5. The decision ID goes into `metadata1` of the catalog options, each time the catalog opens.

- Give adjoe the *same* `userId` variable you pass to `setUserId`, so rewards arrive under your own user IDs. After a
  login, initialize Playtime again with the new user ID.
- If your app already passes `CatalogOptions`, keep its values and add `metadata` to it.
- adjoe needs iOS 14.0 or later and App Attest set up for your app (see adjoe's guide).
- If your app already uses `metadata1` for something else, leave the decision ID line out. Rewards and revenue are counted the same.
- Playtime SDK 4 and Unity need no decision ID line: register the open call your app already uses. Rewards and revenue
  are counted the same.

### adjoe · Android

Official guide: <https://docs.adjoe.io/rewarded-solutions/sdks/standard-integration/use-the-sdk-android/> · written for Playtime SDK 5.1.7

```kotlin
// Start (initListener is your PlaytimeInitListener)
Playtime.initPlaytime(context, InitOptions(sdkHash = "YOUR_SDK_HASH", userId = userId), initListener)
NextOfferwall.init(context, "YOUR_APP_ID", "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Decision ID
var adjoeDecisionId: String? = null
NextOfferwall.setTag("adjoe") { id -> adjoeDecisionId = id.ifEmpty { null } }

// Open code (launchListener is your PlaytimeCatalogLaunchListener)
NextOfferwall.registerSdkWall("adjoe") { activity ->
    val options = CatalogOptions(metadata = PlaytimeMetadata(metadata1 = adjoeDecisionId, metadata2 = null))
    Playtime.showCatalog(activity, options, launchListener)
}

// Button
NextOfferwall.show(activity, "main", "adjoe")
```

### adjoe · iOS

Official guide: <https://docs.adjoe.io/rewarded-solutions/sdks/standard-integration/use-the-sdk-ios/> · written for Playtime SDK 5.1.7

```swift
// Start
try await Playtime.initPlaytime(options: InitOptions(sdkHash: "YOUR_SDK_HASH", userId: userId))
NextOfferwall.configure(appId: "YOUR_APP_ID", appKey: "YOUR_APP_KEY")
NextOfferwall.setUserId(userId)
NextOfferwall.setAdvertisingId(advertisingId)

// Decision ID
var adjoeDecisionId: String?
NextOfferwall.setTag("adjoe") { id in adjoeDecisionId = id.isEmpty ? nil : id }

// Open code
NextOfferwall.registerSdkWall("adjoe") { _ in
    let options = CatalogOptions(metadata: PlaytimeMetadata(metadata1: adjoeDecisionId, metadata2: nil))
    Task { try? await Playtime.showCatalog(catalogOptions: options) }
}

// Button
NextOfferwall.show(from: viewController, placement: "main", defaultWall: "adjoe")
```

### adjoe · React Native

Official guide: <https://docs.adjoe.io/rewarded-solutions/sdks/standard-integration/use-the-sdk-react-native/> · written for `@adjoe/react-native-adjoe-sdk` 5.1.7

```tsx
// Start
await Playtime.initPlaytime({ sdkHash: 'YOUR_SDK_HASH', userId });
await NextOfferwall.init({ appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY' });
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Decision ID
let adjoeDecisionId: string | null = null;
NextOfferwall.setTag('adjoe', (id) => { adjoeDecisionId = id || null; });

// Open code
NextOfferwall.registerSdkWall('adjoe', {
  open: () => Playtime.showCatalog({ category: AppCategory.GAMING, metadata: { metadata1: adjoeDecisionId } }),
});

// Button
NextOfferwall.show({ placement: 'main', defaultWall: 'adjoe' });
```

### adjoe · Flutter

Official guide: <https://docs.adjoe.io/rewarded-solutions/sdks/standard-integration/use-the-sdk-flutter/> · written for the `adjoe` plugin v5.1.7

```dart
// Start
await Playtime.initPlaytime(InitOptions(sdkHash: 'YOUR_SDK_HASH', userId: userId));
await NextOfferwall.init(appId: 'YOUR_APP_ID', appKey: 'YOUR_APP_KEY');
NextOfferwall.setUserId(userId);
NextOfferwall.setAdvertisingId(advertisingId);

// Decision ID
String? adjoeDecisionId;
NextOfferwall.setTag('adjoe', (id) { adjoeDecisionId = id.isEmpty ? null : id; });

// Open code
NextOfferwall.registerSdkWall('adjoe', open: () => Playtime.showCatalog(CatalogOptions(
  category: AppCategory.gaming,
  metadata: PlaytimeMetadata(metadata1: adjoeDecisionId),
)));

// Button
NextOfferwall.show(placement: 'main', defaultWall: 'adjoe');
```

### adjoe · Unity

Official guide: <https://docs.adjoe.io/rewarded-solutions/sdks/standard-integration/use-the-sdk-unity/> · written for Playtime SDK 5.1.7

```csharp
// Start
Playtime.InitPlaytime(new InitOptions().SetSdkHash("YOUR_SDK_HASH").SetUserId(userId), () => { }, error => { });
NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
NextOfferwall.SetUserId(userId);
NextOfferwall.SetAdvertisingId(advertisingId);

// Open code
NextOfferwall.RegisterSdkWall("adjoe", () =>
    Playtime.ShowCatalog(new CatalogOptions().SetCategory(AppCategory.GAMING), () => { }, error => { }));

// Button
NextOfferwall.Show("main", "adjoe");
```

- Unity needs no decision ID line.

---

## TNK

For apps whose 포인트 관리 (point management) at TNK is set to 자체서버에서 관리 (your own server), so that rewards arrive at your server.

TNK is a web view offerwall. There is no app code to add for it: once TNK is set up for your app, `show` from your
button opens it. If your app already has the TNK SDK, keep it, register the open call you use today under the name
`tnk`, and pass `tnk` as the `defaultWall` of the button that opened it before.
