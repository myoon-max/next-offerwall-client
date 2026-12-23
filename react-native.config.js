// Tells the React Native tools where the Android and iOS code of react-native-next-offerwall is.
// This repository holds five platforms; the React Native package is the repository root plus the react-native folder.
module.exports = {
  dependency: {
    platforms: {
      android: {
        sourceDir: './react-native/android',
        packageImportPath: 'import io.nextwavelab.nextofferwall.reactnative.NextOfferwallPackage;',
        packageInstance: 'new NextOfferwallPackage()',
      },
      ios: {},
    },
  },
};
