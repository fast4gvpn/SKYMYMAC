#!/bin/bash
# Creates a persistent self-signed code-signing identity for SkyMac
# so macOS keeps Accessibility permissions across rebuilds.
set -euo pipefail

IDENTITY_NAME="${SKYMAC_SIGN_IDENTITY:-SkyMac Self-Signed}"
WORK_DIR="${HOME}/.skymac-signing"
P12_PASS="skymac-local"
LOGIN_KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"

mkdir -p "${WORK_DIR}"
chmod 700 "${WORK_DIR}"

if security find-identity -v -p codesigning 2>/dev/null | grep -qF "${IDENTITY_NAME}"; then
    echo "✅ Identity already exists: ${IDENTITY_NAME}"
    exit 0
fi

cat > "${WORK_DIR}/codesign.cnf" <<'CNF'
[req]
prompt             = no
distinguished_name = dn
x509_extensions    = v3_codesign
[dn]
CN = SkyMac Self-Signed
O  = SkyMac Local Signing
[v3_codesign]
basicConstraints       = critical, CA:false
keyUsage               = critical, digitalSignature
extendedKeyUsage       = critical, codeSigning
subjectKeyIdentifier   = hash
CNF

openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "${WORK_DIR}/key.pem" \
    -out "${WORK_DIR}/cert.pem" \
    -days 3650 \
    -config "${WORK_DIR}/codesign.cnf" >/dev/null 2>&1

openssl pkcs12 -export -legacy \
    -inkey "${WORK_DIR}/key.pem" \
    -in "${WORK_DIR}/cert.pem" \
    -name "${IDENTITY_NAME}" \
    -out "${WORK_DIR}/identity.p12" \
    -passout "pass:${P12_PASS}" >/dev/null 2>&1

chmod 600 "${WORK_DIR}/key.pem" "${WORK_DIR}/identity.p12"

security import "${WORK_DIR}/identity.p12" \
    -k "${LOGIN_KEYCHAIN}" \
    -P "${P12_PASS}" \
    -T /usr/bin/codesign \
    -T /usr/bin/security \
    -A >/dev/null

security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s -k "" "${LOGIN_KEYCHAIN}" >/dev/null 2>&1 || true

if ! security find-identity -v -p codesigning 2>/dev/null | grep -qF "${IDENTITY_NAME}"; then
    security add-trusted-cert -r trustRoot -p codeSign \
        -k "${LOGIN_KEYCHAIN}" "${WORK_DIR}/cert.pem" >/dev/null 2>&1 || true
fi

echo "✅ Created signing identity: ${IDENTITY_NAME}"
