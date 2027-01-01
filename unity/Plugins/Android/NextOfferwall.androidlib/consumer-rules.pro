# A Unity game reads the advertising ID through the class name (AndroidJavaClass). A code shrinker cannot see that use:
# with Minify on it removes the class, and the game passes an advertising ID of zeros.
-keep class com.google.android.gms.ads.identifier.** { *; }
