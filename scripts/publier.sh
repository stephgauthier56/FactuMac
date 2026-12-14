#!/bin/zsh
# Publie une version de FactuMac : compilation Release universelle, DMG signé pour Sparkle,
# notice PDF, pré-version GitHub sur le dépôt public des mises à jour, et appcast mis à jour.
#
#   scripts/publier.sh 0.5.0 [--stable]
#
# Sans --stable, la version est publiée sur le canal « beta » (pré-version) : seules les
# installations qui acceptent les pré-versions la recevront.
set -euo pipefail

VERSION=${1:?Usage: scripts/publier.sh VERSION [--stable]}
STABLE=${2:-}
DEPOT_PUBLIC=stephgauthier56/FactuMac-releases
DEPOT_CODE=stephgauthier56/FactuMac
RACINE=${0:A:h:h}
TRAVAIL=${TMPDIR:-/tmp}/factumac-publication-$VERSION
DD=$TRAVAIL/dd
cd "$RACINE"

PROJET=FactuMac.xcodeproj/project.pbxproj
grep -q "MARKETING_VERSION = $VERSION;" $PROJET || { echo "MARKETING_VERSION n'est pas $VERSION dans le projet."; exit 1; }
grep -q 'SPARKLE_PUBLIC_KEY = "";' $PROJET && { echo "Clé publique Sparkle absente (SPARKLE_PUBLIC_KEY)."; exit 1; }

rm -rf "$TRAVAIL"; mkdir -p "$TRAVAIL/dmg"
echo "▸ Compilation Release"
xcodebuild -project FactuMac.xcodeproj -scheme FactuMac -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "$DD" build CODE_SIGN_IDENTITY=- ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO -quiet
APP=$DD/Build/Products/Release/FactuMac.app
BUILD=$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)
MINI=$(defaults read "$APP/Contents/Info.plist" LSMinimumSystemVersion)

echo "▸ DMG"
DMG=$TRAVAIL/FactuMac-$VERSION.dmg
cp -R "$APP" "$TRAVAIL/dmg/"; ln -s /Applications "$TRAVAIL/dmg/Applications"
hdiutil create -volname "FactuMac $VERSION" -srcfolder "$TRAVAIL/dmg" -ov -format UDZO "$DMG" >/dev/null

echo "▸ Notice PDF"
NOTICE=$TRAVAIL/Notice-FactuMac-$VERSION.pdf
pandoc docs/Notice.md -s --embed-resources -c docs/notice.css -o "$TRAVAIL/notice.html" --metadata pagetitle="Notice FactuMac"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu --no-first-run \
  --user-data-dir="$TRAVAIL/chrome" --no-pdf-header-footer --print-to-pdf="$NOTICE" "file://$TRAVAIL/notice.html" 2>/dev/null

echo "▸ Signature Sparkle (clé du trousseau)"
SIGNER=$(find "$DD/SourcePackages/artifacts" -name sign_update -type f | head -1)
SIGNATURE=$("$SIGNER" "$DMG")   # sparkle:edSignature="…" length="…"

echo "▸ Publication sur $DEPOT_PUBLIC"
NOTES=$TRAVAIL/notes.md
[[ -f docs/notes/$VERSION.md ]] && cp docs/notes/$VERSION.md "$NOTES" || echo "FactuMac $VERSION" > "$NOTES"
OPTION_PRE=(--prerelease); [[ "$STABLE" == "--stable" ]] && OPTION_PRE=()
TITRE="FactuMac $VERSION"; [[ "$STABLE" == "--stable" ]] || TITRE="$TITRE (pré-version)"
gh release create "v$VERSION" -R $DEPOT_PUBLIC "${OPTION_PRE[@]}" --title "$TITRE" --notes-file "$NOTES" "$DMG" "$NOTICE"
gh release create "v$VERSION" -R $DEPOT_CODE --target main "${OPTION_PRE[@]}" --title "$TITRE" --notes-file "$NOTES" "$DMG" "$NOTICE"

echo "▸ Appcast"
CLONE=$TRAVAIL/releases
gh repo clone $DEPOT_PUBLIC "$CLONE" -- -q
CANAL=""; [[ "$STABLE" == "--stable" ]] || CANAL="<sparkle:channel>beta</sparkle:channel>"
URL="https://github.com/$DEPOT_PUBLIC/releases/download/v$VERSION/FactuMac-$VERSION.dmg"
NOTES_URL="https://github.com/$DEPOT_PUBLIC/releases/tag/v$VERSION"
python3 - "$CLONE/appcast.xml" "$VERSION" "$BUILD" "$MINI" "$URL" "$NOTES_URL" "$SIGNATURE" "$CANAL" <<'PY'
import sys, os, email.utils
chemin, version, build, mini, url, notes, signature, canal = sys.argv[1:]
item = f"""    <item>
      <title>FactuMac {version}</title>
      <pubDate>{email.utils.formatdate(usegmt=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{mini}</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>{notes}</sparkle:releaseNotesLink>
      {canal}
      <enclosure url="{url}" type="application/octet-stream" {signature}/>
    </item>
"""
if os.path.exists(chemin):
    xml = open(chemin).read()
else:
    xml = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>FactuMac</title>
    <!-- ITEMS -->
  </channel>
</rss>
"""
xml = xml.replace("    <!-- ITEMS -->\n", "    <!-- ITEMS -->\n" + item, 1)
open(chemin, "w").write(xml)
PY
git -C "$CLONE" add appcast.xml
git -C "$CLONE" commit -qm "FactuMac $VERSION"
git -C "$CLONE" push -q

cp "$DMG" "$NOTICE" ~/Desktop/
echo "✓ FactuMac $VERSION publiée (build $BUILD). DMG et notice copiés sur le Bureau."
