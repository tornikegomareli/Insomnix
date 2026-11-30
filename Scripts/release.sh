#!/bin/bash
#
# Cuts an Insomnix release: builds and signs the app, packages a DMG, notarizes
# it, writes the Sparkle appcast, and publishes a GitHub release.
#
#   Scripts/release.sh 1.0.0            # build, notarize, publish
#   Scripts/release.sh 1.0.0 --dry-run  # build and package only, publish nothing
#
# The update-signing public key is compared against the last tagged release
# before anything is built. Changing it orphans every existing install, so a
# deliberate rotation has to say so:
#   Scripts/release.sh 1.1.0 --confirm-key-rotation
#
# Two copies of the same DMG ship with every release. Insomnix-vX.Y.Z.dmg says
# which version it is. Insomnix.dmg is a byte-identical copy that keeps
# github.com/<repo>/releases/latest/download/Insomnix.dmg resolving: install.sh,
# the README, and the landing page all use that URL.
#
# Notarization uses a notarytool keychain profile:
#   NOTARY_PROFILE   keychain profile name  (default: camus-notary)
#   SKIP_NOTARIZE=1  sign and package without notarizing (local testing only)

set -euo pipefail

VERSION="${1:-}"
DRY_RUN=false
CONFIRM_KEY_ROTATION=false
shift || true
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=true ;;
    --confirm-key-rotation) CONFIRM_KEY_ROTATION=true ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: Scripts/release.sh <version> [--dry-run] [--confirm-key-rotation]" >&2
  echo "the version must be semver, such as 1.0.0" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

REPO="tornikegomareli/Insomnix"
SITE="https://tornikegomareli.github.io/Insomnix/"
TAG="v$VERSION"
APP="$REPO_ROOT/Insomnix.app"
# Not .build/release: that name belongs to SwiftPM.
BUILD_DIR="$REPO_ROOT/.build/dist"
STAGE_DIR="$BUILD_DIR/dmg"
DMG="$BUILD_DIR/Insomnix-$TAG.dmg"
STABLE_DMG="$BUILD_DIR/Insomnix.dmg"
# Sparkle needs its own directory holding only the update ZIP.
SPARKLE_DIR="$BUILD_DIR/sparkle"
SPARKLE_ZIP="$SPARKLE_DIR/Insomnix-$TAG.zip"
SPARKLE_BIN="$REPO_ROOT/.build/artifacts/sparkle/Sparkle/bin"
APPCAST="$REPO_ROOT/appcast.xml"
NOTES="$REPO_ROOT/docs/release-notes/$VERSION.md"
TEAM_ID="539293JFA3"
NOTARY_PROFILE="${NOTARY_PROFILE:-camus-notary}"
SIGN_IDENTITY="Developer ID Application: Techzy LLC ($TEAM_ID)"

step() { printf '\n\033[1;33m▸ %s\033[0m\n' "$1"; }
fail() { printf '\033[1;31m✗ %s\033[0m\n' "$1" >&2; exit 1; }

# ---------------------------------------------------------------- preflight

step "Preflight"
security find-identity -v -p codesigning 2>/dev/null | grep -q "$TEAM_ID" \
  || fail "no Developer ID identity for team $TEAM_ID in the keychain"
if ! $DRY_RUN; then
  command -v gh >/dev/null || fail "gh not found; install the GitHub CLI"
  gh auth status >/dev/null 2>&1 || fail "gh is not authenticated; run 'gh auth login'"
fi

# Check the notary credentials before spending minutes on a build.
if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
  echo "  SKIP_NOTARIZE=1: the DMG will be signed but not notarized"
elif xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
  echo "  notary profile '$NOTARY_PROFILE' ready"
else
  fail "notarytool profile '$NOTARY_PROFILE' not found. Store it once with:
    xcrun notarytool store-credentials \"$NOTARY_PROFILE\" \\
      --apple-id <apple-id> --team-id $TEAM_ID --password <app-specific-password>
  or re-run with SKIP_NOTARIZE=1 to skip notarization."
fi

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if ! $DRY_RUN; then
  [[ "$BRANCH" == "main" ]] || fail "releases are cut from main (on '$BRANCH')"
  [[ -z "$(git status --porcelain)" ]] || fail "the working tree is dirty; commit or stash first"
fi
git rev-parse "$TAG" >/dev/null 2>&1 && fail "tag $TAG already exists"
echo "  version $VERSION, tag $TAG, branch $BRANCH"

# The public key every installed copy checks updates against. If it changes,
# those copies stop trusting anything signed with the new one.
read_public_key() { grep -A1 "SUPublicEDKey" | grep -o "<string>[^<]*" | cut -c9-; }
CURRENT_KEY="$(read_public_key < Scripts/package_app.sh)"
[[ -n "$CURRENT_KEY" ]] || fail "Scripts/package_app.sh has no SUPublicEDKey"
PREVIOUS_TAG="$(git tag --list 'v*' --sort=-v:refname | head -1)"
if [[ -z "$PREVIOUS_TAG" ]]; then
  echo "  no previous tag to compare the update key against (first release)"
else
  PREVIOUS_KEY="$(git show "$PREVIOUS_TAG:Scripts/package_app.sh" | read_public_key)"
  if [[ "$CURRENT_KEY" == "$PREVIOUS_KEY" ]]; then
    echo "  update key unchanged since $PREVIOUS_TAG"
  elif $CONFIRM_KEY_ROTATION; then
    echo "  update key CHANGED since $PREVIOUS_TAG, confirmed by flag"
  else
    fail "SUPublicEDKey changed since $PREVIOUS_TAG.
    was: $PREVIOUS_KEY
    now: $CURRENT_KEY
  Every existing install trusts the old key and refuses updates signed with
  the new one. For a deliberate rotation, re-run with --confirm-key-rotation."
  fi
fi

# ------------------------------------------------------------------- build

if $DRY_RUN; then
  step "Skipping the version bump (dry run)"
else
  step "Setting version to $VERSION"
  BUILD_NUMBER="$(git rev-list --count HEAD)"
  printf 'MARKETING_VERSION=%s\nBUILD_NUMBER=%s\n' "$VERSION" "$BUILD_NUMBER" > version.env
  echo "  marketing $VERSION, build $BUILD_NUMBER"
fi

step "Building and signing"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
APP_IDENTITY="$SIGN_IDENTITY" Scripts/package_app.sh release >/dev/null
[[ -d "$APP" ]] || fail "the build produced no Insomnix.app"

if ! $DRY_RUN; then
  BUILT="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
  [[ "$BUILT" == "$VERSION" ]] || fail "the built app reports version '$BUILT', not $VERSION"
fi

# Every nested binary must carry the team and the hardened runtime, or
# notarization fails after the DMG and the round trip have been paid for.
codesign --verify --deep --strict "$APP" || fail "the app fails signature verification"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
for nested in \
  "$SPARKLE/Versions/B/XPCServices/Downloader.xpc" \
  "$SPARKLE/Versions/B/XPCServices/Installer.xpc" \
  "$SPARKLE/Versions/B/Updater.app" \
  "$SPARKLE/Versions/B/Autoupdate" \
  "$SPARKLE" \
  "$APP"; do
  # Captured, not piped into grep -q: with pipefail, grep leaving early kills
  # codesign with SIGPIPE and the pipeline reports a failure.
  INFO="$(codesign -dvv "$nested" 2>&1 || true)"
  [[ "$INFO" == *"TeamIdentifier=$TEAM_ID"* ]] || fail "$(basename "$nested") is not signed with team $TEAM_ID"
  [[ "$INFO" == *"runtime"* ]] || fail "$(basename "$nested") is missing the hardened runtime"
done
echo "  app, framework, and helpers signed with $TEAM_ID"

# --------------------------------------------------------------------- dmg

step "Packaging the DMG"
mkdir -p "$STAGE_DIR"
cp -R "$APP" "$STAGE_DIR/Insomnix.app"
ln -s /Applications "$STAGE_DIR/Applications"
# hdiutil reports "Resource busy" while the copied bundle is still being
# indexed, so it gets a few attempts.
for attempt in 1 2 3 4 5; do
  if hdiutil create -volname "Insomnix $VERSION" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG" >/dev/null 2>&1; then
    break
  fi
  [[ $attempt == 5 ]] && fail "hdiutil could not create the DMG"
  echo "  hdiutil busy, retrying ($attempt)"
  sleep 3
done
hdiutil verify "$DMG" >/dev/null 2>&1 || fail "the DMG failed verification"

# The container is signed before notarization. Signing a stapled DMG rewrites
# the file and throws the ticket away.
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
echo "  container signed"

# ------------------------------------------------------------- notarization

if [[ "${SKIP_NOTARIZE:-0}" == "1" ]]; then
  step "Notarization skipped (SKIP_NOTARIZE=1)"
  echo "  Gatekeeper will refuse this DMG on other Macs."
else
  step "Notarizing with profile '$NOTARY_PROFILE'"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl -a -t open --context context:primary-signature -v "$DMG" 2>&1 | sed 's/^/  /'
  echo "  notarized and stapled"
fi

SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "  $DMG ($(du -h "$DMG" | cut -f1))"
echo "  sha256 $SHA"

# Copied after signing, notarizing, and stapling, so the stable-URL asset is the
# same bytes with the same ticket.
cp "$DMG" "$STABLE_DMG"

# ----------------------------------------------------------------- sparkle

# Sparkle updates from a ZIP. Notarizing the DMG notarized the app inside it,
# so the app can be stapled from Apple's records with no second submission.
step "Packaging the Sparkle update"
if [[ "${SKIP_NOTARIZE:-0}" != "1" ]]; then
  xcrun stapler staple "$APP" >/dev/null && echo "  app stapled"
fi
mkdir -p "$SPARKLE_DIR"
# ditto keeps the bundle's symlinks intact. `zip` does not, and a mangled
# bundle fails its signature check after the update lands.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$SPARKLE_ZIP"
echo "  $(basename "$SPARKLE_ZIP") ($(du -h "$SPARKLE_ZIP" | cut -f1))"

[[ -x "$SPARKLE_BIN/generate_appcast" ]] || fail "Sparkle's tools are missing; run 'swift build' once to fetch them"
# The private key lives in the login Keychain. The Keychain prompts the first
# time and blocks until it is answered: choose Always Allow.
"$SPARKLE_BIN/generate_appcast" \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
  --link "$SITE" \
  --full-release-notes-url "https://github.com/$REPO/releases" \
  --maximum-versions 5 \
  -o "$APPCAST" \
  "$SPARKLE_DIR"
grep -q "sparkle:edSignature" "$APPCAST" || fail "the appcast has no EdDSA signature"
echo "  appcast written, signature present"

if $DRY_RUN; then
  step "Dry run: nothing published"
  echo "  DMG:     $DMG"
  echo "  ZIP:     $SPARKLE_ZIP"
  echo "  appcast: $APPCAST (uncommitted; revert with: git checkout -- appcast.xml)"
  exit 0
fi

# ----------------------------------------------------------------- publish

step "Committing and tagging"
git add version.env appcast.xml
if git diff --cached --quiet; then
  echo "  nothing staged"
else
  git commit -q -m "Release $VERSION"
fi
git tag -a "$TAG" -m "Insomnix $VERSION"
git push -q origin main
git push -q origin "$TAG"
echo "  pushed $TAG"

step "Publishing the GitHub release"
NOTES_FILE="$BUILD_DIR/notes.md"
PREVIOUS="$(git describe --tags --abbrev=0 "$TAG^" 2>/dev/null || true)"
{
  echo "## Install"
  echo
  echo '```'
  echo "curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash"
  echo '```'
  echo
  echo "Or download **Insomnix.dmg** below. Requires macOS 26."
  echo
  echo "## Changes"
  echo
  # Written notes win when they exist: a commit log says what changed in the
  # code, which is not what changed for the person reading it.
  if [[ -f "$NOTES" ]]; then
    cat "$NOTES"
  elif [[ -n "$PREVIOUS" ]]; then
    git log --no-merges --pretty='- %s' "$PREVIOUS..$TAG"
  else
    echo "First release."
  fi
} > "$NOTES_FILE"

# The ZIP ships beside the DMG because the appcast's enclosure URL points at
# it. appcast.xml goes up too, as the fixed copy of what this tag published.
gh release create "$TAG" "$DMG" "$STABLE_DMG" "$SPARKLE_ZIP" "$APPCAST" \
  --repo "$REPO" --title "Insomnix $VERSION" --notes-file "$NOTES_FILE"

# The feed is live once the appcast on main names a release that exists.
step "Verifying the update feed"
FEED="https://raw.githubusercontent.com/$REPO/main/appcast.xml"
if curl -fsS "$FEED" | grep -q "$TAG"; then
  echo "  $FEED serves $TAG"
else
  echo "  WARNING: $FEED does not mention $TAG yet."
  echo "  raw.githubusercontent.com caches for a few minutes; check again."
fi
ENCLOSURE="$(grep -o 'url="[^"]*\.zip"' "$APPCAST" | head -1 | cut -d'"' -f2)"
if [[ -n "$ENCLOSURE" ]] && curl -fsSIL "$ENCLOSURE" >/dev/null 2>&1; then
  echo "  enclosure reachable"
else
  echo "  WARNING: the appcast enclosure is not reachable: $ENCLOSURE"
fi

step "Done"
echo "  release:  $(gh release view "$TAG" --repo "$REPO" --json url -q .url)"
echo "  download: https://github.com/$REPO/releases/latest/download/Insomnix.dmg"
echo "  feed:     $FEED"
