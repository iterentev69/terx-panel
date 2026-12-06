#!/usr/bin/env bash
set -euo pipefail

readonly repo=iterentev69/terx-panel
readonly public_panel=true
readonly version=0.5.3
readonly tag="v$version"
readonly fingerprint=33aae934bf6fc7c6e5f88012fc14fad3b7f5309baab69fbb86d994a611c3e02b

fail() { printf 'TerX: %s\n' "$*" >&2; exit 1; }
usage() {
  printf '%s\n' 'Usage: install-terx.sh [--private] [panel | update-panel] [--domain NAME | --local]
       install-terx.sh [--private] node /path/to/node-input'
}

private=false
case "${1:-}" in
  --private) private=true; shift ;;
  -h|--help) usage; exit 0 ;;
esac
role=${1:-panel}
case "$role" in
  panel|update-panel)
    if (( $# )); then shift; fi
    case "${1:-}" in
      '') (( $# == 0 )) || fail 'Invalid panel options' ;;
      --local) (( $# == 1 )) || fail 'Invalid panel options' ;;
      --domain) [[ $# -eq 2 && -n $2 ]] || fail 'Specify a domain after --domain' ;;
      *) usage; exit 2 ;;
    esac
    panel_options=("$@")
    ;;
  node)
    if $public_panel; then fail 'Use the terx-node installer for a node'; fi
    [[ $# -eq 2 && -d $2 ]] || fail 'Specify the prepared node-input directory'
    inputs=$(cd -- "$2" && pwd -P)
    ;;
  *) usage; exit 2 ;;
esac

[[ $(uname -s) == Linux ]] || fail 'This installer targets Linux systemd hosts'
case "$(uname -m)" in
  x86_64)
    arch=amd64
    expected_archive=6c5ddebaf7d6020cbd76529008d79d9518082f2ae748aa04436f0b94fdd2118a
    ;;
  aarch64)
    arch=arm64
    expected_archive=c5c70b2102b6138d7cdcada6edb8a81b1d5b94617de6638f72fbb6ee9d054f42
    ;;
  *) fail 'Unsupported CPU architecture' ;;
esac
readonly amd64_archive=6c5ddebaf7d6020cbd76529008d79d9518082f2ae748aa04436f0b94fdd2118a
readonly arm64_archive=c5c70b2102b6138d7cdcada6edb8a81b1d5b94617de6638f72fbb6ee9d054f42

elevate=()
if (( EUID != 0 )); then
  command -v sudo >/dev/null || fail 'Install sudo or run as root'
  elevate=(sudo --)
fi

umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

package="terx-$version-linux-$arch"
archive="$package.tar.gz"
manifest="$package.manifest.json"
other_assets=()
if ! $public_panel && [[ $role == panel || $role == update-panel ]]; then
  other=amd64
  if [[ $arch == amd64 ]]; then other=arm64; fi
  other_name="terx-$version-linux-$other"
  other_assets=("$other_name.tar.gz" "$other_name.manifest.json")
fi
if $private; then
  command -v gh >/dev/null || fail 'Install GitHub CLI and authorize access to the private repository'
  patterns=(--pattern "$archive" --pattern "$manifest" --pattern release.pub)
  for asset in "${other_assets[@]}"; do patterns+=(--pattern "$asset"); done
  GH_PROMPT_DISABLED=1 gh release download "$tag" --repo "$repo" --dir "$work" "${patterns[@]}"
else
  command -v curl >/dev/null || fail 'Install curl'
  for name in "$archive" "$manifest" release.pub "${other_assets[@]}"; do
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --connect-timeout 10 --max-time 120 --retry 3 \
      "https://github.com/$repo/releases/download/$tag/$name" --output "$work/$name" ||
      fail 'Download failed. For a private repository use --private with an authorized GitHub CLI.'
  done
fi

(
  cd -- "$work"
  printf '%s  %s\n' "$expected_archive" "$archive" "$fingerprint" release.pub | sha256sum --strict -c -
  tar -xzf "$archive"
)

if (( ${#other_assets[@]} )); then
  distribution=/var/lib/terx/node-dist/$version
  (
    cd -- "$work"
    printf '%s  terx-%s-linux-amd64.tar.gz\n%s  terx-%s-linux-arm64.tar.gz\n' \
      "$amd64_archive" "$version" "$arm64_archive" "$version" > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
  )
  "${elevate[@]}" install -d -m 755 "$distribution"
  for asset in "$archive" "$manifest" release.pub "${other_assets[@]}" SHA256SUMS; do
    "${elevate[@]}" install -m 644 "$work/$asset" "$distribution/$asset"
  done
fi

if [[ $role == panel ]]; then
  "${elevate[@]}" "$work/$package/install.sh" panel "$work/$manifest" "$work/release.pub" \
    "$fingerprint" 127.0.0.1 "$work/$package/panel.env.example" "${panel_options[@]}"
  systemctl is-active --quiet terx-panel
elif [[ $role == update-panel ]]; then
  "${elevate[@]}" bash "$work/$package/update-panel.sh" "$work/$manifest" "${panel_options[@]}"
else
  "${elevate[@]}" "$work/$package/install.sh" node "$work/$manifest" "$work/release.pub" \
    "$fingerprint" "$inputs"
fi
