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

The lyrics must be in the local track's LRC lyrics tag and shown by a lyrics provider such as MusicLRC. This tweak does not edit song tags and does not change Apple Music catalog lyrics. Use a lyrics/tag editor to add the directives to the LRC text stored with the local track.

## Build

Requires Theos and a rootless iOS SDK. Run:

```sh
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

GitHub Actions runs the same package build on a macOS runner and stores the resulting `.deb` as a workflow artifact.

## Compatibility notes

The package is built for rootless arm64/arm64e devices with an iOS deployment target of 17.6.1. The source captures LRC text exposed through `MPMediaItem` or `AVMetadataItem`, then applies alignment when a matching lyric row is rendered by `UILabel`. Some Music builds or lyric providers may use a different private rendering path; on-device validation is needed to confirm that path on a particular setup.
