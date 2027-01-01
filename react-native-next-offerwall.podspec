# iOS side of react-native-next-offerwall, for apps that build with CocoaPods.
require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "react-native-next-offerwall"
  s.version      = package["version"]
  s.summary      = "NEXT Offerwall Mediation for React Native."
  s.description  = package["description"]
  s.homepage     = package["homepage"]
  s.license      = package["license"]
  s.author       = "Nextwave Lab"
  s.platforms    = { :ios => "13.4" }
  s.source       = { :git => "https://github.com/myoon-max/next-offerwall-client.git", :tag => "#{s.version}" }
  s.source_files = "react-native/ios/**/*.{h,m,mm}"
  # The core, built from the same source as this repository.
  s.vendored_frameworks = "react-native/Frameworks/NextOfferwall.xcframework"

  install_modules_dependencies(s)
end
