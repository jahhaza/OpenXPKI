# Sumber

- `docker-compose.yml` diambil dari https://github.com/openxpki/openxpki-docker lalu diubah:
  mount skema SQL (`mariadb-backend-schema.sql` dan `mariadb-frontend-schema.sql`),
  `restart: unless-stopped`, serta `timeout` dan `interval` healthcheck yang lebih longgar.
- Konfigurasi OpenXPKI diambil dari https://github.com/openxpki/openxpki-config (tag `v3.34.0`) oleh `scripts/setup.sh`.
- OpenXPKI dikembangkan oleh komunitas OpenXPKI / White Rabbit Security. Repo ini hanya untuk tugas kuliah dan demo lokal, bukan untuk produksi.
