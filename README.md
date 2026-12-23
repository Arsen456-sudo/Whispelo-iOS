# Whispelo for iOS

<img src="Brand/Whispelo.svg" width="104" alt="Whispelo" />

Whispelo is an independent, experimental iPhone messaging client maintained by [Arsen456-sudo](https://github.com/Arsen456-sudo). It is a modified version of [Signal for iOS](https://github.com/signalapp/Signal-iOS). Signal Messenger, LLC and Signal Technology Foundation do not operate, endorse or support this fork.

**Modified 23 December 2026.** Changes include the Whispelo name and artwork, chat navigation, contact browsing, optional profile layouts, appearance settings, localizations and manual iPhone preview packaging. The donation and support screens are disabled. See [changes and attribution](CHANGES.md).

## Before using this code

This is a source preview. The initial public snapshot has not been verified on an iPhone. It has no independent security audit. Use a test device and protect your existing message history before installing any build.

The client still targets third-party Signal services. Registration, notifications, account access and other service features may be unavailable. No network access authorization is supplied with this repository. Review [service dependencies and privacy](PRIVACY.md) and the [service terms](https://signal.org/legal/) before connecting. Whispelo provides no hosted messaging service.

## Source and builds

- [Build instructions](BUILDING.md) and [contribution guide](CONTRIBUTING.md)
- [Security reporting](SECURITY.md)
- [Artwork source](Scripts/whispelo/art.cjs) and [application acknowledgements](Signal/Settings.bundle/Acknowledgements.plist)

Each preview artifact includes a link to the corresponding source for that commit. In the app, open Settings → About Whispelo for attribution, source and license links.

## License

Copyright 2013–2026 Signal Messenger, LLC and respective contributors. Whispelo modifications © 2026 Whispelo contributors.

You may redistribute and modify this work under the [GNU Affero General Public License version 3 only](LICENSE). It is provided without warranty, to the extent permitted by law. Preserve the original notices and applicable third-party terms, including [blurhash](ThirdParty/blurhash/License.txt). Signal and its logos are trademarks of Signal Technology Foundation. References identify upstream software and services.

## Upstream cryptography notice

The following notice was supplied by the upstream project. It describes the upstream distribution. Anyone distributing modified builds should independently check the rules applicable to their distribution.

This distribution includes cryptographic software. The country in which you currently reside may have restrictions on the import, possession, use, and/or re-export to another country, of encryption software.
BEFORE using any encryption software, please check your country's laws, regulations and policies concerning the import, possession, or use, and re-export of encryption software, to see if this is permitted.
See <http://www.wassenaar.org/> for more information.

The U.S. Government Department of Commerce, Bureau of Industry and Security (BIS), has classified this software as Export Commodity Control Number (ECCN) 5D002.C.1, which includes information security software using or performing cryptographic functions with asymmetric algorithms.
The form and manner of this distribution makes it eligible for export under the License Exception ENC Technology Software Unrestricted (TSU) exception (see the BIS Export Administration Regulations, Section 740.13) for both object code and source code.
