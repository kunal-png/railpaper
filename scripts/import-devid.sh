#!/bin/bash
# Puts the Developer ID certificate into the login keychain, with its private key.
# (The 2026 key was imported and then deleted from ~/.railpaper; it lives only in the
# login keychain now. For a new certificate, make a request with Keychain Access >
# Certificate Assistant, which keeps the key in the keychain from the start.)
#   1. Upload ~/Desktop/Railpaper-DeveloperID.certSigningRequest at
#      developer.apple.com > Certificates > + > "Developer ID Application" (G2 Sub-CA)
#   2. Download the certificate it gives you, then run:
#      scripts/import-devid.sh ~/Downloads/developerID_application.cer
set -euo pipefail
CER="${1:?path to the downloaded .cer}"
KEY="$HOME/.railpaper/devid.key"
KC="$HOME/Library/Keychains/login.keychain-db"
[ -f "$KEY" ] || { echo "missing $KEY (it was made with the request)"; exit 1; }
security import "$KEY" -k "$KC" -t priv -f openssl -T /usr/bin/codesign
security import "$CER" -k "$KC"
security find-identity -v -p codesigning | grep "Developer ID Application" && echo "ready to sign"
