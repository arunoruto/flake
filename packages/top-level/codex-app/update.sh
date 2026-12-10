#!/usr/bin/env nix
#!nix shell --ignore-environment nixpkgs#cacert nixpkgs#coreutils nixpkgs#curl nixpkgs#gawk nixpkgs#nix nixpkgs#bash --command bash
#
# Regenerate sources.json from OpenAI's apt repository. Pass a version to pin
# an older release, e.g. `./update.sh 26.1120.50957`; with no argument the
# version in the index wins. The index only lists the newest release, but the
# pool keeps the older debs; their versions are in
# https://persistent.oaistatic.com/codex-app-prod/appcast.xml (the macOS feed,
# same version numbers).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

BASE_URL="https://persistent.oaistatic.com/codex-app-prod/linux/deb"

# "<version> <hex sha256>" of the package in the apt index.
index_row() {
    curl -fsSL "$BASE_URL/dists/stable/main/binary-$1/Packages" |
        awk '/^Version: / { v = $2 } /^SHA256: / { print v, $2 }'
}

VERSION="${1:-$(index_row amd64 | cut -d' ' -f1)}"

# "<url>" and "<sri hash>" for one architecture at $VERSION; the hash comes
# from the index when it lists $VERSION, else from downloading the deb.
platform_entry() {
    local arch="$1" system="$2" url row hash
    url="$BASE_URL/pool/main/c/chatgpt/chatgpt_${VERSION}_${arch}.deb"
    row="$(index_row "$arch")"
    if [ "${row% *}" = "$VERSION" ]; then
        hash="$(nix hash convert --hash-algo sha256 --to sri "${row#* }")"
    else
        hash="$(nix hash convert --hash-algo sha256 --to sri "$(nix-prefetch-url "$url")")"
    fi
    printf '    "%s": {\n      "url": "%s",\n      "hash": "%s"\n    }' "$system" "$url" "$hash"
}

{
    printf '{\n  "version": "%s",\n  "platforms": {\n' "$VERSION"
    platform_entry amd64 x86_64-linux
    printf ',\n'
    platform_entry arm64 aarch64-linux
    printf '\n  }\n}\n'
} >sources.json

echo "codex-app: pinned $VERSION"
