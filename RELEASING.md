# Publishing Sumlet

Run the following on the trusted release Mac. The local release tool signs update metadata. No private signing credentials are uploaded to GitHub.

Before staging screenshots, run `swift tools/PreviewMetadata.swift --clean previews/*.png`. Review the images for personal content. The filter keeps the original pixel data and removes metadata such as embedded display profiles. Run `./tools/check-previews.sh` after staging. The release script runs the same check. To check automatically before commits, install `tools/check-previews.sh` as a local pre-commit hook or invoke it from an existing hook.

1. Increase both CFBundleVersion and the three-part CFBundleShortVersionString in `mac/Info.plist`. Never reuse a build or version.
2. Run the tests in [README](README.md#development). Review the source and verify the working tree is clean. Commit and push the changes after testing.
3. Run `./tools/release.sh`. This builds a fresh arm64 bundle, packages it, signs a manifest, and tests validation, rejection, atomic replacement and rollback in a scratch directory. The script prints the package path and ZIP digest. Run `build/update-tests <package-directory> --launch` to test a real temporary launch.
4. Tag the tested commit, push that tag and create a release. Include the digest, a description of the changes and the Gatekeeper notice in the release notes. The filenames and lowercase v prefix are required.

```sh
version=$(plutil -extract CFBundleShortVersionString raw mac/Info.plist)
git tag "v$version"
git push origin "v$version"
gh release create "v$version" --verify-tag --latest --title "Sumlet $version" \
    --notes-file build/release/notes.md build/release/Sumlet-arm64.zip build/release/Sumlet.update
```

5. Run `build/update-tests <package-directory> --online` to compare both public assets against the exact files tested locally.

For the existing project, restore the original key from your encrypted backup if needed. A newly generated key cannot sign updates for an existing installation. See [SECURITY.md](SECURITY.md) for key handling and recovery.

For an independent fork, change the repository URL, bundle identity and signing identity in the app, tests and tooling. Run `swift tools/SignRelease.swift generate` once under a separate release account, then pin the printed public key in the fork. The command refuses to overwrite an existing key.
