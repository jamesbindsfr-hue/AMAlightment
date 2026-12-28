# Lyric Alignment

A rootless Apple Music tweak for iOS 17.6.1 that reads alignment directives in timed LRC lyrics for local tracks.

## LRC syntax

Place one directive on its own line. It applies to following timed lyric rows until another directive appears. Directive rows are removed before display.

```lrc
<left>
[00:00.00] Hey
<right>
[00:00.10] Yo
<center>
[00:00.20] Back to the default alignment
```

Supported directives are `<left>`, `<right>`, and `<center>` (case-insensitive). Unmarked lyrics retain Apple Music's normal alignment.

The lyrics must be in the local track's LRC lyrics tag and shown by a lyrics provider such as MusicLRC. This tweak does not edit song tags or change Apple Music catalog lyrics. Use a lyrics/tag editor to add the directives to the LRC text stored with the local track.

## Build

Requires Theos and a rootless iOS SDK. Run:

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

GitHub Actions runs the package build on Ubuntu 24.04 and uploads the resulting `.deb` as a workflow artifact.

## Release 0.1.1

This release removes `NSRegularExpression` construction from the tweak's load-time constructor and replaces it with a timestamp parser. It addresses the Music launch crash reported on the 0.1.0 package.

## Compatibility notes

The package targets rootless arm64/arm64e devices with an iOS deployment target of 17.6.1. It reads LRC text exposed through `MPMediaItem` or `AVMetadataItem`, then applies alignment when a matching lyric row is rendered by `UILabel`. Some Music builds or lyric providers may use a different private rendering path, so validate on the target setup.
