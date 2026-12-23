using UnityEngine;

/// <summary>
/// Part of NEXT Offerwall Mediation; apps do not use it. One hidden object that lives for the whole run of the app
/// and, once per frame, runs on Unity's main thread what the Android or iOS side asked for (the app's open calls).
/// </summary>
internal sealed class NextOfferwallPump : MonoBehaviour
{
    private static NextOfferwallPump instance;

    [RuntimeInitializeOnLoadMethod(RuntimeInitializeLoadType.BeforeSceneLoad)]
    internal static void Ensure()
    {
        if (instance != null) return;
        var holder = new GameObject("NextOfferwall");
        holder.hideFlags = HideFlags.HideInHierarchy;
        DontDestroyOnLoad(holder);
        instance = holder.AddComponent<NextOfferwallPump>();
    }

    private void Update()
    {
        NextOfferwall.RunForMainThread();
    }
}
