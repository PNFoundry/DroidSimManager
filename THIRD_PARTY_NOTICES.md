# Distribution boundaries

PN: DroidSim Manager is an independent, open-source graphical frontend for the experimental apksim tool distributed through Google's Android CLI.

This project is not affiliated with, endorsed by, or sponsored by Google LLC.

Android is a trademark of Google LLC.

Apache-2.0 covers the original project code, including the demo source. The program dynamically uses macOS system frameworks and invokes separately installed programs. The release includes no Google executable, runtime, framework image, APK, SDK, SDL library or Homebrew distribution.

[Android CLI](https://developer.android.com/cli) is installed by the user. The Homebrew tap's own license concerns its recipe. It does not establish a license for downloaded payloads. The installed pack carries an SDL2 license under lib/apksim/licenses. A separate general permission to redistribute apksim was not identified.

Under the [SDK agreement](https://developer.android.com/studio/terms), acceptance, purpose restrictions for compatible Android development, limitations on copying, modification and redistribution, and separate OSS terms matter. The wrapper invokes the public CLI externally. This does not resolve every licensing question. Before publishing, verify the click-through terms for the actual CLI and pack, permitted use of the tooling in a desktop frontend, brand clearance, and any notices applicable to the intended channel. No permission to sublicense Google tools is asserted. This is an engineering risk assessment, not legal advice.

Static inspection links system zlib, CryptoKit and ImageIO. It can invoke aapt2 and the apksigner JAR from the user's SDK via Android Studio's installed Java runtime. These tools, their licenses and any development signing keys remain outside the application bundle.

The 0.3.0 frontend links Apple's system AVKit, AVFoundation and WebKit frameworks. The synthetic PN-Test.mp4 is generated locally by scripts/media-sample.sh. That optional authoring step uses an independently installed FFmpeg. The application contains no FFmpeg executable or codec library. No Chrome or Chromium runtime is redistributed.
