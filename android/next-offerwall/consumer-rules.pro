# NEXT Offerwall Mediation: keep the public entry points.
-keep class io.nextwavelab.nextofferwall.NextOfferwall { *; }
-keep class io.nextwavelab.nextofferwall.NextOfferwallOptions { *; }
-keep interface io.nextwavelab.nextofferwall.SdkWallOpener { *; }
-keep interface io.nextwavelab.nextofferwall.DecisionTagger { *; }
-keep class io.nextwavelab.nextofferwall.NextOfferwallActivity { *; }
# The entry for the Flutter, React Native and Unity packages. Unity reaches these classes by name (not through
# compiled code), so an app that shrinks its code must not remove or rename them.
-keep class io.nextwavelab.nextofferwall.layer.** { *; }
