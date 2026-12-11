#!/usr/bin/env bash
# Menyiapkan OpenXPKI (Docker) untuk demo lokal.
# Jalankan dari root repo, sebaiknya di WSL/Linux:  bash scripts/setup.sh
# Semua kunci dibuat di komputer sendiri dan TIDAK di-commit (lihat .gitignore).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG_TAG="v3.34.0"   # harus cocok dengan image whiterabbitsecurity/openxpki3:3.34

# 1. Konfigurasi OpenXPKI dengan versi yang cocok dengan image
if [ ! -d openxpki-config ]; then
  git clone https://github.com/openxpki/openxpki-config.git --branch "$CONFIG_TAG" --depth 1 openxpki-config
fi

# 2. Kunci untuk CLI (oxi)
mkdir -p config
if [ ! -f config/client.key ]; then
  openssl ecparam -name prime256v1 -genkey -noout -out config/client.key
  chmod 644 config/client.key
fi
CLI=openxpki-config/config.d/system/cli.yaml
if grep -q '^auth: ~$' "$CLI"; then
  PUB=$(openssl pkey -in config/client.key -pubout | sed 's/^/            /')
  sed -i 's/^auth: ~$//' "$CLI"
  printf 'auth:\n    admin:\n        key: |\n%s\n        role: RA Operator\n' "$PUB" >> "$CLI"
fi

# 3. Secret untuk data vault
CRYPTO=openxpki-config/config.d/system/crypto.yaml
if grep -q '##SVAULTKEY##' "$CRYPTO"; then
  KEY=$(openssl rand -hex 32)
  sed -i "s/value: you must put your own 64 characters key here ##SVAULTKEY##/value: $KEY/" "$CRYPTO"
  echo "$KEY" > config/svault-key.txt
  echo "Kunci vault disimpan di config/svault-key.txt. Simpan baik-baik."
fi

# 4. Jalankan container
docker compose up -d web

# 5. User database untuk sesi Web UI (password harus sama dengan
#    openxpki-config/client.d/service/webui/default.yaml)
docker exec -i OpenXPKI_Database mariadb -uroot -ptopsecret openxpki <<'SQL'
CREATE USER IF NOT EXISTS 'openxpki_session'@'localhost' IDENTIFIED BY 'mysecret';
GRANT SELECT, INSERT, UPDATE, DELETE ON openxpki.frontend_session TO 'openxpki_session'@'localhost';
FLUSH PRIVILEGES;
SQL

# 6. Hierarki CA contoh (Root CA, Issuing CA, Data Vault, CRL pertama)
docker compose exec -u pkiadm server /bin/bash /etc/openxpki/contrib/sampleconfig.sh

echo "Selesai. Buka https://localhost:8443/webui/index/  (realm Demo CA, login Test Accounts: alice / rose, password: openxpki)"
