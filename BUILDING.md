# Building Whispelo

Clone the public repository and select the commit listed in the preview’s SOURCE.txt. Use the Xcode version in `.xcode-version` or the version selected in the run. Keep the Swift package resolution file.

```sh
git clone https://github.com/Arsen456-sudo/Whispelo-iOS.git
cd Whispelo-iOS
open Signal.xcworkspace
```

The workspace, internal scheme, storage names and Swift modules keep their upstream names for compatibility. Use your own signing team and identifiers. Never include signing keys in a commit. For the exact unsigned build and packaging commands see [.github/workflows/ios-device-build.yml](.github/workflows/ios-device-build.yml) and [the packaging script](Scripts/package-sideload-preview.py). Manual dispatch is restricted to the main branch of this project.

The Sideloadly preview preserves the previous preview bundle identifier for upgrade continuity. Use the same signing identity and bundle ID to test an upgrade. Changing either may produce a separate installation. This preview omits the notification and sharing extensions. It cannot provide all the capabilities of the official client. Do not use the preview as your only copy of important data.

All generated icon and illustration assets are checked in. To regenerate them with Node.js 22 or newer, run `npm ci --prefix Scripts/whispelo` followed by `node Scripts/whispelo/art.cjs` from the repository root.

## Xcode configuration from upstream

Open the `Signal.xcworkspace` in Xcode.

```
open Signal.xcworkspace
```

In the TARGETS area of the General tab, change the Team drop down to
your own. You will need to do that for all the listed targets, for ex.
Signal, SignalShareExtension, and SignalNSE. You will need an Apple
Developer account for this.

On the Capabilities tab, turn off Push Notifications, Apple Pay,
Communication Notifications, and Data Protection, while keeping Background Modes
on. The App Groups capability will need to remain on in order to access the
shared data storage. The best way to change the bundle ID for the app groups is
setting `SIGNAL_BUNDLEID_PREFIX` in the project's settings.

If you wish to test the Documents API, the iCloud capability will need to
be on with the iCloud Documents option selected.

Build and Run and you are ready to go!

## Known issues

Features related to push notifications are known to be not working for
third-party contributors since Apple's Push Notification service pushes
will only work with Open Whisper Systems production code signing
certificate.

Turn on Push Notifications on the Capabilities tab if you want to register a new Signal account using the application installed via XCode.
