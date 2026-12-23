// Expo config plugin of react-native-next-offerwall.
// The package needs no change to the native projects beyond what autolinking does, so this plugin changes nothing.
// It exists so that the package can be listed under "plugins" in app.json. Expo Go cannot load this package:
// it contains native code, so the app needs a development build (npx expo prebuild / eas build).
module.exports = function withNextOfferwall(config) {
  return config;
};
