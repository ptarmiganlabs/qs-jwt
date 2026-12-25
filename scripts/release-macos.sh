#!/usr/bin/env bash
# Platform: macOS only
# Requires: Node.js, the npm dependencies (npm ci), codesign (for the ad-hoc signature)
#
#   bash scripts/release-macos.sh     # what CI runs
#
# Builds the macOS release binary, qs-jwt, in the repository root, and stages the files the release
# zip carries beside it in macos-arm64-zip-extras/. The binary gets an ad-hoc signature only.
# Signing for distribution happens elsewhere.
#
# In a release, ci.yaml's build-macos-arm64 job runs this script, sign-macos-arm64 signs and
# notarizes the binary, package-macos-arm64 zips it with macos-arm64-zip-extras/, and
# publish-macos-arm64 attaches the zip to the release. sign-macos-arm64 holds the Apple credentials
# and runs none of this code, which is why this script stops where it does.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Fixed rather than configurable: ci.yaml's macOS jobs and the release asset name use them too.
name=qs-jwt
extras=macos-arm64-zip-extras

# -------------------
# Bundle the app into one file, and turn that into the blob the executable carries.
./node_modules/.bin/esbuild src/qs-jwt.js --bundle --outfile=build.cjs --format=cjs --platform=node --target=node24 --inject:./src/lib/import-meta-url.js --define:import.meta.url=import_meta_url
node --experimental-sea-config src/sea-config.json

# -------------------
# Start from a copy of the Node.js executable running this script. Its own signature goes first:
# postject changes the file, and the signature would no longer match it. An earlier build is
# removed rather than written over, because macOS kills a signed binary that changed in place.
rm -f "$name"
cp "$(node -p 'process.execPath')" "$name"
chmod 755 "$name"
codesign --remove-signature "$name"
npx postject "$name" NODE_SEA_BLOB sea-prep.blob --sentinel-fuse NODE_SEA_FUSE_fce680ab2cc467b6e072b8b5df1996b2 --macho-segment-name NODE_SEA

# Apple silicon runs nothing that is not signed, so an ad-hoc signature for now. The Developer ID
# signature replaces it.
codesign --sign - "$name"

# -------------------
# Smoke-test it, here because the job that signs it never runs it. Some line of its output must be
# the version being built and nothing else: a bare substring match would also accept 1.14.10 for
# 1.14.1, or an error message that happens to mention the version.
version=$(node -p "require('./package.json').version")
if ! reported=$("./$name" --version); then
    echo "::error::The built binary failed to run: --version did not succeed."
    exit 1
fi
if ! grep -qE "^v?${version//./\\.}\$" <<< "$reported"; then
    echo "::error::The built binary reports version '$reported', expected '$version'."
    exit 1
fi
echo "smoke test: --version reports $reported"

# -------------------
# Stage the files the release zip carries beside the binary, for package-macos-arm64, which zips
# them without checking anything out: the licence, the third-party notices, the README, and a
# readme.txt naming the version.
rm -rf "$extras"
mkdir "$extras"
cp LICENSE README.md THIRD-PARTY-NOTICES.md "$extras/"
sed "s/__VERSION__/$version/g" release-config/readme-template.txt > "$extras/readme.txt"

# -------------------
# Clean up the intermediate build files.
rm -f build.cjs sea-prep.blob

ls -la "$name" "$extras"
