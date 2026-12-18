# Sumlet security

## Installing the first copy

Download **Sumlet-arm64.zip** from [GitHub Releases](https://github.com/GutWulf/Sumlet/releases). This is an ad-hoc signed macOS application. Apple has not notarized it or verified the developer. Gatekeeper may block opening it. Keep system protections enabled. Only proceed if you have independently established trust in the download. See [Apple’s instructions](https://support.apple.com/en-us/102445).

To check a download, run `shasum -a 256 ~/Downloads/Sumlet-arm64.zip` and compare the entire result with a trusted copy of the release digest. A checksum obtained from the same website as the ZIP can detect corruption but cannot establish who published the app.

## Updates

The installed app pins this Ed25519 public key in its Info.plist.

```text
3wlv9ZoWaSunPWWjWCtTubygzkQK2z9NMmznx+Vcae4=
```

Sumlet gets a small signed manifest from GitHub Releases. It verifies the signature with CryptoKit before reading the release fields. The signed bytes include the platform, build, version, byte count and SHA-256 digest. The app builds the versioned download URL itself and limits redirects to HTTPS on GitHub release hosts. Downloads are bounded to 1 KiB for the manifest and 4 MiB for the app.

Both build and version must increase. Sumlet verifies the size and digest before extraction, then checks the bundle structure, signature, identity, version and public key. It stages the update in a private directory on the same volume and performs an atomic exchange. It requests no administrator privileges. If macOS reports a launch failure or the new process exits during the initial one-second check, Sumlet attempts to swap back. Later crashes and power loss are outside that recovery window.

The update key protects users who already have a trusted app. Someone who controls only GitHub can withhold an update or replay an older signed release. Sumlet tracks the highest build it has seen and will not install a downgrade. A compromised signing key or a compromised Mac requires separate recovery. There is no remote key replacement. Moving to a new key requires a manually verified installation.

## Data

Notebook text and preferences are stored locally in plain text. Avoid storing secrets in notebooks. Update requests use temporary sessions without cookies or stored credentials. They do not send notebook content. GitHub and the exchange rate providers receive normal network metadata such as the IP address.

## Maintainers

The private key must stay outside the repository. The release tool reads a 32-byte file owned by the publisher at `~/Library/Application Support/Sumlet Release/ed25519.key`. Keep it private with mode 0600, FileVault and an encrypted offline backup. Anyone who can read the key can sign updates. Keep the trusted release Mac and the code you build on it secure. GitHub receives no signing credentials.

Please report security concerns privately to the maintainer. Avoid sharing notebooks or sensitive data in a public issue.
