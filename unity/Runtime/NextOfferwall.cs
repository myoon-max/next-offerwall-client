// NEXT Offerwall Mediation for Unity.
//
//   NextOfferwall.Init("YOUR_APP_ID", "YOUR_APP_KEY");
//   NextOfferwall.SetUserId(userId);
//   NextOfferwall.SetAdvertisingId(adId);
//   NextOfferwall.RegisterSdkWall("adjoe", () => { /* existing open call */ }, isDefault: true);
//   NextOfferwall.Show("main");
//
// Nothing in this file decides which offerwall opens. Settings, the decision, addresses, link rules, events and
// the web page screen are all done by the Android and iOS code underneath; this file passes calls on and runs
// the open calls you registered, on Unity's main thread.
using System;
using System.Collections.Generic;
using UnityEngine;
#if UNITY_IOS && !UNITY_EDITOR
using System.Runtime.InteropServices;
#endif

/// <summary>Options for <see cref="NextOfferwall.Init"/>.</summary>
public sealed class NextOfferwallOptions
{
    /// <summary>Server address. Leave it empty; set it only for tests against a local mock server. Leave it out of release builds.</summary>
    public string BaseUrl;

    /// <summary>Prints detailed log lines with the tag "NextOfferwall".</summary>
    public bool DebugLogging;
}

/// <summary>NEXT Offerwall Mediation. No function here throws.</summary>
public static class NextOfferwall
{
    private static readonly object Gate = new object();
    private static readonly Dictionary<long, Action> OpenCalls = new Dictionary<long, Action>();
    /// <summary>The same open calls by offerwall name (trimmed, lower case), for a button that names its own default offerwall.</summary>
    private static readonly Dictionary<string, Action> OpenCallsByName = new Dictionary<string, Action>();
    private static readonly Dictionary<long, Action<string>> TagCalls = new Dictionary<long, Action<string>>();
    /// <summary>The same tag calls by offerwall name (trimmed, lower case), for an open made here without the Android or iOS side.</summary>
    private static readonly Dictionary<string, Action<string>> TagCallsByName = new Dictionary<string, Action<string>>();
    private static readonly HashSet<long> Cancelled = new HashSet<long>();
    private static readonly Queue<Action> ForMainThread = new Queue<Action>();
    private static Action defaultOpenCall;
    private static string defaultWallName;
    private static long lastNumber;
    private static bool passedOn;

    /// <summary>Step 2. Call once when the app starts.</summary>
    public static void Init(string appId, string appKey, NextOfferwallOptions options = null)
    {
        Guarded("Init", () =>
        {
            NextOfferwallPump.Ensure();
            Native.Configure(appId ?? "", appKey ?? "", options != null ? options.BaseUrl : null, options != null && options.DebugLogging);
            passedOn = true;
        });
    }

    /// <summary>Step 2. The ID your app uses for this user with its offerwalls. It is passed on unchanged.</summary>
    public static void SetUserId(string userId)
    {
        Guarded("SetUserId", () => Native.SetUserId(userId));
    }

    /// <summary>
    /// Step 2. The advertising ID (GAID on Android, IDFA on iOS) your app already reads.
    /// This package does not read it and does not show the tracking prompt.
    /// </summary>
    public static void SetAdvertisingId(string advertisingId)
    {
        Guarded("SetAdvertisingId", () => Native.SetAdvertisingId(advertisingId));
    }

    /// <summary>
    /// Step 3. Registers an offerwall your app already opens, under the name set for it on the server.
    /// Mark the one your button opens today with isDefault. The open call runs on Unity's main thread.
    /// </summary>
    public static void RegisterSdkWall(string wall, Action open, bool isDefault = false)
    {
        if (open == null)
        {
            Debug.LogWarning("NextOfferwall: RegisterSdkWall needs an open call");
            return;
        }
        long number;
        lock (Gate)
        {
            number = ++lastNumber;
            OpenCalls[number] = open;
            string name = (wall ?? "").Trim().ToLowerInvariant();
            OpenCallsByName[name] = open;
            if (isDefault)
            {
                defaultOpenCall = open;
                defaultWallName = name;
            }
        }
        Guarded("RegisterSdkWall", () =>
        {
            NextOfferwallPump.Ensure();
            Native.RegisterSdkWall(wall ?? "", isDefault, number);
        });
    }

    /// <summary>
    /// Optional. The tag call gets the decision ID right before the open call of the same offerwall runs
    /// (an empty string when the offerwall opens without a decision).
    /// </summary>
    public static void SetTag(string wall, Action<string> tag)
    {
        if (tag == null) return;
        long number;
        lock (Gate)
        {
            number = ++lastNumber;
            TagCalls[number] = tag;
            TagCallsByName[(wall ?? "").Trim().ToLowerInvariant()] = tag;
        }
        Guarded("SetTag", () => Native.SetTag(wall ?? "", number));
    }

    /// <summary>
    /// Step 4. Call this where your button opened the offerwall before.
    /// An app with more than one offerwall button passes defaultWall: the name of the offerwall this button opened
    /// before the integration. It opens for this button whenever a decision is not available (instead of the one
    /// registered with isDefault). Leave it out for an app with one button.
    /// </summary>
    public static void Show(string placement = "default", string defaultWall = null)
    {
        bool shown = false;
        if (passedOn)
        {
            shown = Guarded("Show", () => Native.Show(string.IsNullOrEmpty(placement) ? "default" : placement, defaultWall));
        }
        // The Android or iOS side could not be reached (the Unity Editor, another platform, an error): open the default offerwall here.
        if (!shown) OpenDefaultHere(defaultWall);
    }

    // ---------------------------------------------------------------- internals

    private static bool Guarded(string name, Action call)
    {
        try
        {
            call();
            return true;
        }
        catch (Exception error)
        {
            Debug.LogWarning("NextOfferwall: " + name + ": check that the Android and iOS parts of this package are in the app build (" + error.GetType().Name + ": " + error.Message + ")");
            return false;
        }
    }

    private static void OpenDefaultHere(string defaultWall)
    {
        // The button's own default offerwall when the app registered it, otherwise the one registered with isDefault.
        Action open = null;
        Action<string> tag = null;
        lock (Gate)
        {
            string name = string.IsNullOrEmpty(defaultWall) ? null : defaultWall.Trim().ToLowerInvariant();
            if (name != null) OpenCallsByName.TryGetValue(name, out open);
            if (open == null)
            {
                open = defaultOpenCall;
                name = defaultWallName;
            }
            if (open != null && name != null) TagCallsByName.TryGetValue(name, out tag);
        }
        if (open == null)
        {
            Debug.LogError("NextOfferwall: no default offerwall to open. Register the offerwall your button opens today: RegisterSdkWall(name, open, isDefault: true)");
            return;
        }
        // It opens without a decision: its tag call gets an empty string first, so that an earlier decision ID is not sent again.
        if (tag != null)
        {
            try
            {
                tag("");
            }
            catch (Exception error)
            {
                Debug.LogWarning("NextOfferwall: the tag call failed (" + error.GetType().Name + ": " + error.Message + ")");
            }
        }
        try
        {
            open();
        }
        catch (Exception error)
        {
            Debug.LogError("NextOfferwall: check the open call of your default offerwall (" + error + ")");
        }
    }

    /// <summary>The core asks for an open call. May arrive on any thread; the call itself runs on Unity's main thread.</summary>
    internal static void OnOpenRequest(long requestId, long number, long tagNumber, string decisionId)
    {
        lock (Gate) ForMainThread.Enqueue(() => RunOpenCall(requestId, number, tagNumber, decisionId ?? ""));
    }

    /// <summary>The wait for a request ended and the default offerwall opened instead: an open call that has not started is skipped.</summary>
    internal static void OnOpenCancelled(long requestId)
    {
        lock (Gate)
        {
            Cancelled.Add(requestId);
            if (Cancelled.Count > 64) Cancelled.Clear();
        }
    }

    private static void RunOpenCall(long requestId, long number, long tagNumber, string decisionId)
    {
        Action open;
        Action<string> tag;
        lock (Gate)
        {
            OpenCalls.TryGetValue(number, out open);
            TagCalls.TryGetValue(tagNumber, out tag);
        }
        if (open == null)
        {
            Guarded("failed", () => Native.Failed(requestId, "no_open_call"));
            return;
        }
        if (tag != null)
        {
            try
            {
                tag(decisionId);
            }
            catch (Exception error)
            {
                Debug.LogWarning("NextOfferwall: the tag call failed (" + error.GetType().Name + ": " + error.Message + ")");
            }
        }
        bool skip;
        lock (Gate) skip = Cancelled.Remove(requestId);
        if (skip) return;
        try
        {
            open();
        }
        catch (Exception error)
        {
            Debug.LogWarning("NextOfferwall: the open call failed (" + error.GetType().Name + ": " + error.Message + ")");
            Guarded("failed", () => Native.Failed(requestId, error.GetType().Name));
            return;
        }
        Guarded("opened", () => Native.Opened(requestId));
    }

    /// <summary>Runs what the core asked for. Called by NextOfferwallPump on Unity's main thread, once per frame.</summary>
    internal static void RunForMainThread()
    {
        for (;;)
        {
            Action work;
            lock (Gate)
            {
                if (ForMainThread.Count == 0) return;
                work = ForMainThread.Dequeue();
            }
            try
            {
                work();
            }
            catch (Exception error)
            {
                Debug.LogWarning("NextOfferwall: " + error);
            }
        }
    }

#if UNITY_ANDROID && !UNITY_EDITOR
    /// <summary>NEXT Offerwall Mediation for Android (the core), reached through Unity's Java calls.</summary>
    private static class Native
    {
        private const string Core = "io.nextwavelab.nextofferwall.NextOfferwall";
        private const string Layer = "io.nextwavelab.nextofferwall.layer.NextOfferwallLayer";

        private static AndroidJavaObject Activity()
        {
            using (var player = new AndroidJavaClass("com.unity3d.player.UnityPlayer"))
            {
                return player.GetStatic<AndroidJavaObject>("currentActivity");
            }
        }

        internal static void Configure(string appId, string appKey, string baseUrl, bool debugLogging)
        {
            using (var core = new AndroidJavaClass(Core))
            using (var layer = new AndroidJavaClass(Layer))
            using (var activity = Activity())
            using (var context = activity.Call<AndroidJavaObject>("getApplicationContext"))
            {
                string address = string.IsNullOrEmpty(baseUrl) ? core.GetStatic<string>("DEFAULT_BASE_URL") : baseUrl;
                using (var options = new AndroidJavaObject("io.nextwavelab.nextofferwall.NextOfferwallOptions", address, debugLogging))
                {
                    core.CallStatic("init", context, appId, appKey, options);
                }
                layer.CallStatic("setOpenCancelListener", new CancelListener());
            }
        }

        internal static void SetUserId(string userId)
        {
            // Unity cannot pass null to a Java text parameter; for the core an empty ID is the same as none.
            using (var core = new AndroidJavaClass(Core)) core.CallStatic("setUserId", userId ?? "");
        }

        internal static void SetAdvertisingId(string advertisingId)
        {
            using (var core = new AndroidJavaClass(Core)) core.CallStatic("setAdvertisingId", advertisingId ?? "");
        }

        internal static void RegisterSdkWall(string wall, bool isDefault, long number)
        {
            using (var layer = new AndroidJavaClass(Layer)) layer.CallStatic("registerSdkWall", wall, isDefault, new Opener(number));
        }

        internal static void SetTag(string wall, long number)
        {
            using (var layer = new AndroidJavaClass(Layer)) layer.CallStatic("setTag", wall, number);
        }

        internal static void Opened(long requestId)
        {
            using (var layer = new AndroidJavaClass(Layer)) layer.CallStatic("opened", requestId);
        }

        internal static void Failed(long requestId, string reason)
        {
            using (var layer = new AndroidJavaClass(Layer)) layer.CallStatic("failed", requestId, reason ?? "error");
        }

        internal static void Show(string placement, string defaultWall)
        {
            using (var core = new AndroidJavaClass(Core))
            using (var activity = Activity())
            {
                if (activity == null) throw new InvalidOperationException("no activity");
                // Without defaultWall the call is the same as before; a null text is never handed to the Java side.
                if (string.IsNullOrEmpty(defaultWall)) core.CallStatic("show", activity, placement);
                else core.CallStatic("show", activity, placement, defaultWall);
            }
        }

        private sealed class Opener : AndroidJavaProxy
        {
            private readonly long number;

            internal Opener(long number) : base("io.nextwavelab.nextofferwall.layer.LayerSdkWallOpener")
            {
                this.number = number;
            }

            // Called by the core on Android's main thread.
            public void open(AndroidJavaObject activity, AndroidJavaObject request)
            {
                try
                {
                    long id = request.Call<long>("getId");
                    long tagNumber = request.Call<long>("getTagToken");
                    string decisionId = request.Call<string>("getDecisionId");
                    OnOpenRequest(id, number, tagNumber, decisionId);
                }
                catch (Exception error)
                {
                    Debug.LogWarning("NextOfferwall: an open request could not be read (" + error.Message + ")");
                }
            }
        }

        private sealed class CancelListener : AndroidJavaProxy
        {
            internal CancelListener() : base("io.nextwavelab.nextofferwall.layer.LayerOpenCancelListener")
            {
            }

            public void onOpenCancelled(long requestId, string wall)
            {
                OnOpenCancelled(requestId);
            }
        }
    }
#elif UNITY_IOS && !UNITY_EDITOR
    /// <summary>NEXT Offerwall Mediation for iOS (the core), reached through Plugins/iOS/NextOfferwallUnity.mm.</summary>
    private static class Native
    {
        private delegate void OpenCallback(long requestId, long number, long tagNumber, string decisionId);
        private delegate void CancelCallback(long requestId);

        [DllImport("__Internal")] private static extern void NextOfferwallUnity_configure(string appId, string appKey, string baseUrl, int debugLogging, OpenCallback open, CancelCallback cancel);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_setUserId(string userId);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_setAdvertisingId(string advertisingId);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_registerSdkWall(string wall, int isDefault, long number);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_setTag(string wall, long number);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_opened(long requestId);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_failed(long requestId, string reason);
        [DllImport("__Internal")] private static extern void NextOfferwallUnity_show(string placement, string defaultWall);

        [AOT.MonoPInvokeCallback(typeof(OpenCallback))]
        private static void OnOpen(long requestId, long number, long tagNumber, string decisionId)
        {
            OnOpenRequest(requestId, number, tagNumber, decisionId);
        }

        [AOT.MonoPInvokeCallback(typeof(CancelCallback))]
        private static void OnCancel(long requestId)
        {
            OnOpenCancelled(requestId);
        }

        internal static void Configure(string appId, string appKey, string baseUrl, bool debugLogging)
        {
            NextOfferwallUnity_configure(appId, appKey, baseUrl ?? "", debugLogging ? 1 : 0, OnOpen, OnCancel);
        }

        internal static void SetUserId(string userId) { NextOfferwallUnity_setUserId(userId); }
        internal static void SetAdvertisingId(string advertisingId) { NextOfferwallUnity_setAdvertisingId(advertisingId); }
        internal static void RegisterSdkWall(string wall, bool isDefault, long number) { NextOfferwallUnity_registerSdkWall(wall, isDefault ? 1 : 0, number); }
        internal static void SetTag(string wall, long number) { NextOfferwallUnity_setTag(wall, number); }
        internal static void Opened(long requestId) { NextOfferwallUnity_opened(requestId); }
        internal static void Failed(long requestId, string reason) { NextOfferwallUnity_failed(requestId, reason); }
        internal static void Show(string placement, string defaultWall) { NextOfferwallUnity_show(placement, defaultWall ?? ""); }
    }
#else
    /// <summary>The Unity Editor and other platforms: there is no core here, so Show opens the default offerwall directly.</summary>
    private static class Native
    {
        private static Exception None() { return new PlatformNotSupportedException("NEXT Offerwall Mediation runs on Android and iOS devices"); }
        internal static void Configure(string appId, string appKey, string baseUrl, bool debugLogging) { throw None(); }
        internal static void SetUserId(string userId) { }
        internal static void SetAdvertisingId(string advertisingId) { }
        internal static void RegisterSdkWall(string wall, bool isDefault, long number) { }
        internal static void SetTag(string wall, long number) { }
        internal static void Opened(long requestId) { }
        internal static void Failed(long requestId, string reason) { }
        internal static void Show(string placement, string defaultWall) { throw None(); }
    }
#endif
}
