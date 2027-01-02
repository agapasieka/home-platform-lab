#!/usr/bin/env bash
# Create the shared lab CA locally (once) and load it into every running cluster as Secret cert-manager/lab-ca.
# Also writes the PUBLIC cert (never the key) as ConfigMap lab-ca (key ca.crt) in namespace gateway on each cluster and
# in namespace argocd on mgmt: BackendTLSPolicy validates backends against it. A namespace that doesn't exist yet is skipped.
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

# Fail closed: refuse to use a CA that isn't name-constrained to localhost (cert-only check, no key; LibreSSL-safe).
require_name_constrained() {
  local text fp
  text="$(openssl x509 -in "$CA_CRT" -noout -text 2>/dev/null || true)"
  # No grep -q after a pipe: it can exit before the first grep is done, and pipefail then reports failure (SC2337).
  if grep -A3 'X509v3 Name Constraints' <<<"$text" | grep 'DNS:localhost' >/dev/null; then
    return 0
  fi
  fp="$(openssl x509 -in "$CA_CRT" -noout -fingerprint -sha256 2>/dev/null | sed 's/^.*=//; s/://g' || true)"
  {
    echo "REFUSING: $CA_CRT is not name-constrained to localhost (made by an older make ca), so nothing was applied or printed."
    echo "Replace it, in this order (this script only prints the commands, it runs none):"
    echo "1. Remove the OLD CA from every trust store you added it to (SHA-256 ${fp:-unknown}):"
    echo "   macOS:   security delete-certificate -t -Z ${fp:-<sha256>} \"\$HOME/Library/Keychains/login.keychain-db\""
    echo "   Debian/Ubuntu: sudo rm /usr/local/share/ca-certificates/home-lab-ca.crt && sudo update-ca-certificates --fresh"
    echo "   Fedora/RHEL:   sudo rm /etc/pki/ca-trust/source/anchors/home-lab-ca.crt && sudo update-ca-trust"
    echo "   Firefox/NSS:   certutil -D -n home-lab -d sql:\$HOME/.pki/nssdb   (the name used by make trust-ca; if you imported it yourself, also try -n \"home-lab local CA\")"
    echo "2. Delete the old CA directory: rm -r \"$CA_DIR\""
    echo "3. Run make ca again, then make trust-ca and trust the new CA."
  } >&2
  exit 1
}

case "$mode" in
  load|trust) ;;
  *) echo "usage: ca.sh [load|trust]" >&2; exit 1 ;;
esac

if [ "$mode" = trust ]; then
  if [ ! -f "$CA_CRT" ]; then
    echo "no lab CA yet at $CA_CRT: run make ca first" >&2
    exit 1
  fi
  require_name_constrained
  echo "Nothing was changed. To make this machine's browsers trust the lab CA, run ONE of these yourself:"
  echo
  echo "macOS (login keychain, no sudo):"
  echo "  security add-trusted-cert -r trustRoot -p ssl -k \"\$HOME/Library/Keychains/login.keychain-db\" \"$CA_CRT\""
  echo
  echo "Linux (Debian/Ubuntu system store):"
  echo "  sudo cp \"$CA_CRT\" /usr/local/share/ca-certificates/home-lab-ca.crt && sudo update-ca-certificates"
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
require_name_constrained

# Secret manifest goes to kubectl on stdin only (never argv, never echoed). Server-side apply: no last-applied annotation.
b64() { base64 < "$1" | tr -d '\n'; }
crt_b64="$(b64 "$CA_CRT")"
crt_pem="$(sed 's/^/    /' "$CA_CRT")"  # public certificate only, indented for a YAML block scalar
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
  # Namespace gateway is created here too (idempotent, same as cert-manager above; the gateway Application's
  # CreateNamespace is fine with it), so a fresh `make up profile=full` gets gateway/lab-ca before the ApplicationSets exist.
  kubectl --context "$ctx" apply --server-side --field-manager=home-lab -f - >/dev/null <<YAML
apiVersion: v1
kind: Namespace
metadata:
  name: gateway
YAML
  cm_namespaces="gateway"
  [ "$name" = mgmt ] && cm_namespaces="argocd gateway"
  for ns in $cm_namespaces; do
    if ! out="$(kubectl --context "$ctx" --request-timeout=10s get namespace "$ns" 2>&1)"; then
      case "$out" in
        *NotFound*) echo "cluster $name: namespace $ns not there yet: ConfigMap lab-ca skipped (run make argocd, then make ca again)" ;;
        *) echo "cluster $name: could not check namespace $ns (API slow or unreachable): ConfigMap lab-ca skipped, run make ca again" ;;
      esac
      continue
    fi
    kubectl --context "$ctx" apply --server-side --field-manager=home-lab --force-conflicts -f - >/dev/null <<YAML
apiVersion: v1
kind: ConfigMap
metadata:
  name: lab-ca
  namespace: $ns
data:
  ca.crt: |
$crt_pem
YAML
    echo "cluster $name: ConfigMap $ns/lab-ca applied (public cert only)"
  done
done
echo "to trust the CA in your browser: make trust-ca (prints the command, runs nothing)"
