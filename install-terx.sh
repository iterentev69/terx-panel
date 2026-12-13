#!/usr/bin/env bash
set -euo pipefail

readonly repo=iterentev69/terx-panel
readonly public_panel=true
readonly version=0.7.7
readonly tag="v$version"
readonly fingerprint=046f7dc34baed7e30bd5b0570580c794712db59f05869f13a4f71038dc4fde07

fail() { printf 'TerX: %s\n' "$*" >&2; exit 1; }
usage() {
  printf '%s\n' 'Usage: install-terx.sh [--private] panel [--guided | --config FILE | --domain NAME | --local]
       install-terx.sh [--private] update-panel [--domain NAME | --local]
       install-terx.sh [--private] node /path/to/node-input'
}

private=false
if $public_panel && [[ $# -eq 0 ]]; then
  [[ -t 0 ]] || fail 'Запустите установщик в интерактивном SSH-сеансе.'
  printf '1 — установить Panel\n2 — обновить Panel\n'
  read -r -p 'Выберите действие [1/2]: ' choice
  case "$choice" in 1) set -- panel --guided ;; 2) set -- update-panel ;; *) usage; exit 2 ;; esac
fi
case "${1:-}" in
  --private) private=true; shift ;;
  -h|--help) usage; exit 0 ;;
esac
role=${1:-panel}
panel_input=
guided=false
case "$role" in
  panel|update-panel)
    if (( $# )); then shift; fi
    case "${1:-}" in
      '') (( $# == 0 )) || fail 'Invalid panel options' ;;
      --local) (( $# == 1 )) || fail 'Invalid panel options' ;;
      --guided)
        [[ $role == panel && $# -eq 1 ]] && $public_panel || fail '--guided is for a new public Panel installation'
        [[ -t 0 ]] || fail 'Run the downloaded installer in an interactive SSH session'
        guided=true
        ;;
      --domain)
        [[ $# -eq 2 && -n $2 ]] || fail 'Specify a domain after --domain'
        if $public_panel; then fail 'Use panel --config to configure the separate public origins'; fi
        ;;
      --config)
        [[ $role == panel && $# -eq 2 && -f $2 ]] || fail '--config is for a new Panel installation'
        panel_input=$(cd -- "$(dirname -- "$2")" && pwd -P)/$(basename -- "$2")
        set -- --local
        ;;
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
    expected_archive=70b107746471561a6b5a0ec57e6abca5e05c8641681f5d25a86ef9aa4873547e
    ;;
  aarch64)
    arch=arm64
    expected_archive=4332edd0a5cebe0d0ba30e9c33ac9fa45454fa45deac6e3371a140a85f48ed0e
    ;;
  *) fail 'Unsupported CPU architecture' ;;
esac
readonly amd64_archive=70b107746471561a6b5a0ec57e6abca5e05c8641681f5d25a86ef9aa4873547e
readonly arm64_archive=4332edd0a5cebe0d0ba30e9c33ac9fa45454fa45deac6e3371a140a85f48ed0e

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
if $public_panel; then other_assets+=("$archive.sig"); fi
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
  if $public_panel; then
    { printf '\x30\x2a\x30\x05\x06\x03\x2b\x65\x70\x03\x21\x00'; cat release.pub; } > release-key.der
    openssl pkeyutl -verify -pubin -inkey release-key.der -keyform DER \
      -rawin -in "$archive" -sigfile "$archive.sig"
  fi
  tar -xzf "$archive"
)

if ! $public_panel && (( ${#other_assets[@]} )); then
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
  if $public_panel && [[ -x /opt/terx/panel/terx-panel ]]; then fail 'Panel is installed. Use update-panel'; fi
  if $guided; then
    "${elevate[@]}" "$work/$package/install-guided-panel.sh" "$work/$manifest" "$work/release.pub" "$fingerprint"
  else
    "${elevate[@]}" "$work/$package/install.sh" panel "$work/$manifest" "$work/release.pub" \
      "$fingerprint" 127.0.0.1 "${panel_input:-$work/$package/panel.env.example}" "${panel_options[@]}"
    systemctl is-active --quiet terx-panel
  fi
elif [[ $role == update-panel ]]; then
  if $public_panel; then
    status=$("${elevate[@]}" /opt/terx/panel/terx-panel release-check \
      -manifest "$work/$manifest" -binary "$work/$package/terx-panel")
    [[ $status == current || $status == candidate ]] || fail 'Panel release preflight did not approve this package'
  fi
  "${elevate[@]}" bash "$work/$package/update-panel.sh" "$work/$manifest" "${panel_options[@]}"
  if $public_panel && [[ $status == current ]]; then
    printf '%s\n' 'TerX Panel already uses this release.'
  fi
else
  "${elevate[@]}" "$work/$package/install.sh" node "$work/$manifest" "$work/release.pub" \
    "$fingerprint" "$inputs"
fi
