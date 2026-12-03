# iOS side of the nexpdf Flutter plugin. The reader UI and the core come from the NexPdfUI / NexPdf
# pods (sdks/swift); add them to the app's ios/Podfile:
#   pod 'NexPdf',   :path => '<NexPDF SDK>/sdks/swift'
#   pod 'NexPdfUI', :path => '<NexPDF SDK>/sdks/swift'
Pod::Spec.new do |s|
  s.name             = "nexpdf_flutter"
  s.version          = "1.1.1"
  s.summary          = "NexPDF for Flutter: the native NexPDF reader, customised with the shared UI configuration"
  s.license          = { :type => "Commercial" }
  s.authors          = "NexPDF"
  s.homepage         = "https://nexpdf.dev"
  s.source           = { :path => "." }
  s.platform         = :ios, "15.0"
  s.swift_version    = "5.9"
  s.source_files     = "Classes/**/*.swift"
  s.dependency "Flutter"
  s.dependency "NexPdfUI"
end
