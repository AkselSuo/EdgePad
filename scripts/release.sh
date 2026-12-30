#!/bin/bash
# Makes the files of a release in build/release: EdgePad.zip, the signed list of versions that the
# Update button reads (appcast.xml), and the notes. GitHub runs this for every version tag.
#
#   SIGN_IDENTITY=<certificate> UPDATE_KEY_FILE=<private key> scripts/release.sh 1.2.0
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "The version has to look like 1.2.0"; exit 1; }
: "${SIGN_IDENTITY:?}" "${UPDATE_KEY_FILE:?}"

repo=https://github.com/AkselSuo/EdgePad
download=${DOWNLOAD_URL:-$repo/releases/download/v$version}
out=build/release
rm -rf "$out"
mkdir -p "$out"

awk -v v="## $version" '$0 == v {on = 1; next} /^## / {on = 0} on' CHANGELOG.md | sed '/./,$!d' > "$out/notes.md"
[ -s "$out/notes.md" ] || { echo "CHANGELOG.md has nothing under \"## $version\""; exit 1; }

VERSION=$version ARCHS=${ARCHS-"arm64 x86_64"} \
  UPDATE_FEED=${UPDATE_FEED:-$repo/releases/latest/download/appcast.xml} \
  UPDATE_KEY=${UPDATE_KEY:-$(cat scripts/update-key.pub)} \
  scripts/build.sh
ditto -c -k --keepParent build/EdgePad.app "$out/EdgePad.zip"

sign=.build/artifacts/sparkle/Sparkle/bin/sign_update
cat > "$out/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>EdgePad</title>
    <item>
      <title>EdgePad $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$version</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[$(cat "$out/notes.md")]]></description>
      <enclosure url="$download/EdgePad.zip" type="application/octet-stream" $("$sign" --ed-key-file "$UPDATE_KEY_FILE" "$out/EdgePad.zip")/>
    </item>
  </channel>
</rss>
XML
"$sign" --ed-key-file "$UPDATE_KEY_FILE" "$out/appcast.xml"
"$sign" --verify --ed-key-file "$UPDATE_KEY_FILE" "$out/appcast.xml"
echo "Made EdgePad $version in $out"
