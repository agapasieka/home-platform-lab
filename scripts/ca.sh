#!/usr/bin/env bash
# Create the shared lab CA locally (once) and load it into every running cluster as Secret cert-manager/lab-ca.
# Usage: ca.sh [load|trust]   (default: load)
#   load   generate the CA if missing (existing files are reused), then apply the Secret on each running cluster
#   trust  only PRINT the commands that trust the CA on this machine; never runs them
# The CA is name-constrained (only localhost/*.localhost, no IPs) and pathlen:0 (no sub-CAs).
# The CA lives outside every repo: $LAB_CA_DIR (default ~/.home-lab/ca), dir 0700, files 0600.
# The private key is never printed and never put in a command line.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

CA_DIR="${LAB_CA_DIR:-$HOME/.home-lab/ca}"
CA_KEY="$CA_DIR/ca.key"
CA_CRT="$CA_DIR/ca.crt"
mode="${1:-load}"

case "$mode" in
  load|trust) ;;
  *) echo "usage: ca.sh [load|trust]" >&2; exit 1 ;;
esac

if [ "$mode" = trust ]; then
  if [ ! -f "$CA_CRT" ]; then
    echo "no lab CA yet at $CA_CRT: run make ca first" >&2
    exit 1
  fi
  echo "Nothing was changed. To make this machine's browsers trust the lab CA, run ONE of these yourself:"
  echo
  echo "macOS (login keychain, no sudo):"
  echo "  security add-trusted-cert -r trustRoot -p ssl -k \"\$HOME/Library/Keychains/login.keychain-db\" \"$CA_CRT\""
  echo
  echo "Linux (Debian/Ubuntu system store):"
  echo "  sudo cp \"$CA_CRT\" /usr/local/share/ca-certificates/home-lab-ca.crt && sudo update-ca-certificates"
  echo
  echo
  echo "Firefox (and Chrome on Linux) use their own NSS store and ignore the system one:"
  echo "  certutil -d sql:\$HOME/.pki/nssdb -A -t C,, -n home-lab -i \"$CA_CRT\"   (Firefox: import via Settings > Certificates)"
  echo
  echo "To undo on macOS: security delete-certificate -c 'home-lab local CA' \"\$HOME/Library/Keychains/login.keychain-db\""
  exit 0
fi

command -v openssl >/dev/null 2>&1 || { echo "openssl not found" >&2; exit 1; }

if [ -f "$CA_KEY" ] && [ -f "$CA_CRT" ]; then
  echo "lab CA exists ($CA_DIR): reusing it"
elif [ -f "$CA_KEY" ] || [ -f "$CA_CRT" ]; then
  echo "$CA_DIR has only one of ca.key / ca.crt: refusing to guess. Fix or remove both, then run make ca again" >&2
  exit 1
else
  echo "generating the lab CA in $CA_DIR (ECDSA P-256, 10 years, CN=home-lab local CA, name-constrained to localhost)"
  umask 077
  mkdir -p "$CA_DIR"
  chmod 700 "$CA_DIR"
  tmp_key="$(mktemp "$CA_DIR/.key.XXXXXX")"
  tmp_crt="$(mktemp "$CA_DIR/.crt.XXXXXX")"
  trap 'rm -f "$tmp_key" "$tmp_crt"' EXIT
  openssl ecparam -name prime256v1 -genkey -noout -out "$tmp_key"
  openssl req -x509 -new -key "$tmp_key" -sha256 -days 3650 -out "$tmp_crt" \
    -subj "/CN=home-lab local CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "nameConstraints=critical,permitted;DNS:localhost,excluded;IP:0.0.0.0/0.0.0.0,excluded;IP:0:0:0:0:0:0:0:0/0:0:0:0:0:0:0:0" \
    -addext "subjectKeyIdentifier=hash"
  chmod 600 "$tmp_key" "$tmp_crt"
  mv "$tmp_key" "$CA_KEY"
  mv "$tmp_crt" "$CA_CRT"
  trap - EXIT
  echo "lab CA created"
fi
chmod 700 "$CA_DIR"
chmod 600 "$CA_KEY" "$CA_CRT"
if ! openssl x509 -in "$CA_CRT" -noout -ext nameConstraints 2>/dev/null | grep -q 'localhost'; then
  echo "WARNING: $CA_CRT has no name constraints (made by an older make ca). Delete $CA_DIR and run make ca again, then re-trust it." >&2
fi

# Secret manifest goes to kubectl on stdin only (never argv, never echoed). Server-side apply: no last-applied annotation.
b64() { base64 < "$1" | tr -d '\n'; }
crt_b64="$(b64 "$CA_CRT")"
key_b64="$(b64 "$CA_KEY")"

for name in $(targets all); do
  ctx="k3d-$name"
  if ! kubectl --context "$ctx" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
    echo "cluster $name is not running: skipped (run make ca again after make start)"
    continue
  fi
  kubectl --context "$ctx" apply --server-side --field-manager=home-lab -f - >/dev/null <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: cert-manager
YAML
  kubectl --context "$ctx" apply --server-side --field-manager=home-lab --force-conflicts -f - >/dev/null <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: lab-ca
  namespace: cert-manager
type: kubernetes.io/tls
data:
  tls.crt: $crt_b64
  tls.key: $key_b64
YAML
  echo "cluster $name: Secret cert-manager/lab-ca applied"
done
echo "to trust the CA in your browser: make trust-ca (prints the command, runs nothing)"
