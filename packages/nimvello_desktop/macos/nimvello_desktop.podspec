Pod::Spec.new do |s|
  s.name             = 'nimvello_desktop'
  s.version          = '0.0.1'
  s.summary          = 'Desktop lifecycle for Nimvello apps on macOS.'
  s.description      = <<-DESC
  macOS plugin support for nimvello_desktop single-instance activation, reopen events, and dock visibility.
                       DESC
  s.homepage         = 'https://github.com/nimvello/nimvello'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Nimvello' => 'dev@nimvello.dev' }
  s.source           = { :path => '.' }
  s.source_files     = 'nimvello_desktop/Sources/nimvello_desktop/**/*.swift'
  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.14'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
