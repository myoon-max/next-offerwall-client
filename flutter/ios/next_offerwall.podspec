# For apps that still build with CocoaPods. Apps on Swift Package Manager use next_offerwall/Package.swift.
Pod::Spec.new do |s|
  s.name             = 'next_offerwall'
  s.version          = '1.0.0'
  s.summary          = 'NEXT Offerwall Mediation for Flutter.'
  s.description      = 'One call opens the offerwall the server picks; your own offerwall stays the default.'
  s.homepage         = 'https://github.com/myoon-max/next-offerwall-client'
  s.author           = 'Nextwave Lab'
  s.source           = { :path => '.' }
  s.source_files     = 'next_offerwall/Sources/next_offerwall/**/*.swift'
  # The core, built by this repository's CI from the same commit.
  s.vendored_frameworks = 'next_offerwall/Frameworks/NextOfferwall.xcframework'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
