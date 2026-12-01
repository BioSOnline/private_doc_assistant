// Generates the Android/iOS platform folders with the installed Flutter SDK
// (so they always match its templates) and applies this app's settings.
// Safe to run repeatedly.
//
//   dart run tool/bootstrap.dart                 # Android + iOS config
//   dart run tool/bootstrap.dart --ios-increased-memory
//       also adds the com.apple.developer.kernel.increased-memory-limit
//       entitlement (needs a paid Apple developer team).
//
// ignore_for_file: avoid_print

import 'dart:io';

const String org = 'com.biosonline';
const String projectName = 'private_doc_assistant';
const String appLabel = 'Private Docs';
const String iosBundleId = 'com.biosonline.privateDocAssistant';
const String iosDeploymentTarget = '16.4'; // llamadart's minimum
const int androidMinSdk = 26;

Future<void> main(List<String> args) async {
  final root = Directory.current;
  if (!File('${root.path}/pubspec.yaml').existsSync()) {
    stderr.writeln('Run from the project root.');
    exit(64);
  }
  await _ensurePlatforms();
  _patchAndroidManifest();
  _patchAndroidGradle();
  _patchIosInfoPlist();
  _patchIosProject(withEntitlements: args.contains('--ios-increased-memory'));
  _ensurePodfile();
  print('\nBootstrap complete.');
}

Future<void> _ensurePlatforms() async {
  final hasAndroid = File('android/app/src/main/AndroidManifest.xml').existsSync();
  final hasIos = File('ios/Runner.xcodeproj/project.pbxproj').existsSync();
  if (hasAndroid && hasIos) {
    print('Platform folders present.');
    return;
  }
  print('Generating platform folders with flutter create...');
  final result = await Process.run(
    Platform.isWindows ? 'flutter.bat' : 'flutter',
    [
      'create',
      '--org',
      org,
      '--project-name',
      projectName,
      '--platforms',
      'android,ios',
      '.',
    ],
  );
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  if (result.exitCode != 0) {
    exit(result.exitCode);
  }
}

String _read(String path) => File(path).readAsStringSync();

void _write(String path, String content, String what) {
  final file = File(path);
  if (file.existsSync() && file.readAsStringSync() == content) {
    print('ok      $what');
    return;
  }
  file.writeAsStringSync(content);
  print('patched $what');
}

void _patchAndroidManifest() {
  const path = 'android/app/src/main/AndroidManifest.xml';
  var xml = _read(path);
  const internet =
      '<uses-permission android:name="android.permission.INTERNET"/>';
  if (!xml.contains('android.permission.INTERNET')) {
    // Needed in release builds to download models (and for cloud fallback).
    xml = xml.replaceFirstMapped(
        RegExp(r'<manifest[^>]*>'), (m) => '${m[0]}\n    $internet');
  }
  xml = xml.replaceFirst(
      RegExp(r'android:label="[^"]*"'), 'android:label="$appLabel"');
  if (!xml.contains('android:allowBackup')) {
    // Keep the private document index out of cloud backups.
    xml = xml.replaceFirst(
        '<application', '<application\n        android:allowBackup="false"');
  }
  _write(path, xml, 'AndroidManifest.xml');
}

void _patchAndroidGradle() {
  for (final path in [
    'android/app/build.gradle.kts',
    'android/app/build.gradle',
  ]) {
    if (!File(path).existsSync()) {
      continue;
    }
    final gradle = _read(path)
        .replaceAll(RegExp(r'minSdk\s*=\s*flutter\.minSdkVersion'),
            'minSdk = $androidMinSdk')
        .replaceAll(RegExp(r'minSdkVersion\s+flutter\.minSdkVersion'),
            'minSdkVersion $androidMinSdk');
    _write(path, gradle, path);
  }
}

void _patchIosInfoPlist() {
  const path = 'ios/Runner/Info.plist';
  var plist = _read(path);
  plist = plist.replaceFirst(
    RegExp(r'<key>CFBundleDisplayName</key>\s*<string>[^<]*</string>'),
    '<key>CFBundleDisplayName</key>\n\t<string>$appLabel</string>',
  );
  const extra = {
    // Only HTTPS to Hugging Face / the user's endpoint: exempt encryption.
    'ITSAppUsesNonExemptEncryption': '<false/>',
    // Imported files are copied into the app; no in-place editing.
    'LSSupportsOpeningDocumentsInPlace': '<false/>',
  };
  for (final entry in extra.entries) {
    if (!plist.contains('<key>${entry.key}</key>')) {
      final index = plist.lastIndexOf('</dict>');
      plist = '${plist.substring(0, index)}\t<key>${entry.key}</key>\n'
          '\t${entry.value}\n${plist.substring(index)}';
    }
  }
  _write(path, plist, 'Info.plist');
}

void _patchIosProject({required bool withEntitlements}) {
  const path = 'ios/Runner.xcodeproj/project.pbxproj';
  var pbx = _read(path).replaceAll(
      RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;'),
      'IPHONEOS_DEPLOYMENT_TARGET = $iosDeploymentTarget;');
  if (withEntitlements) {
    const entitlementsPath = 'ios/Runner/Runner.entitlements';
    _write(entitlementsPath, '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
\t<key>com.apple.developer.kernel.increased-memory-limit</key>
\t<true/>
</dict>
</plist>
''', 'Runner.entitlements');
    if (!pbx.contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;')) {
      final bundleLine =
          RegExp('(\\s*)PRODUCT_BUNDLE_IDENTIFIER = ${RegExp.escape(iosBundleId)};');
      pbx = pbx.replaceAllMapped(
          bundleLine,
          (m) => '${m[1]}CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'
              '${m[0]}');
    }
  }
  _write(path, pbx, 'project.pbxproj (deployment target $iosDeploymentTarget)');
}

void _ensurePodfile() {
  const path = 'ios/Podfile';
  final file = File(path);
  if (file.existsSync()) {
    final podfile = _read(path).replaceAll(
        RegExp(r"^#?\s*platform :ios, '[0-9.]+'", multiLine: true),
        "platform :ios, '$iosDeploymentTarget'");
    _write(path, podfile, 'Podfile');
    return;
  }
  _write(path, '''
# Generated by tool/bootstrap.dart (standard Flutter Podfile).
platform :ios, '$iosDeploymentTarget'

ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{generated_xcode_build_settings_path} must exist. If you're running pod install manually, make sure flutter pub get is executed first"
  end

  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{generated_xcode_build_settings_path}. Try deleting Generated.xcconfig, then run flutter pub get"
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

flutter_ios_podfile_setup

target 'Runner' do
  use_frameworks!

  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '$iosDeploymentTarget'
    end
  end
end
''', 'Podfile (created)');
}
