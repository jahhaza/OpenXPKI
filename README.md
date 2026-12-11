# Tutorial Singkat OpenXPKI: Instalasi dan Penggunaan sebagai CA, RA, dan User

**Mata kuliah:** Information Security (Digital Certificates)
**Nama / NRP:** ______________________

> Catatan: tanda **[SCREENSHOT]** menandai tempat tangkapan layar dari instalasi sendiri.

## Cara cepat (repo ini)
```bash
git clone https://github.com/jahhaza/OpenXPKI.git
cd OpenXPKI
bash scripts/setup.sh      # jalankan di WSL/Linux, Docker harus sudah menyala
```
Script ini menjalankan langkah 2.2 sampai 3.1 sekaligus, termasuk perbaikan dari bagian *Masalah umum*. Kunci dan secret dibuat di komputer masing-masing dan tidak ikut di-commit. Setelah selesai, buka https://localhost:8443/openxpki/.

---

## 1. Pengantar

OpenXPKI adalah perangkat lunak *open source* untuk membangun **Public Key Infrastructure (PKI)**: membuat, mengelola, mendistribusikan, dan mencabut (*revoke*) sertifikat digital X.509. Di OpenXPKI ada tiga peran utama:

| Peran | Akun demo | Tugas |
|---|---|---|
| **CA (Certificate Authority) Operator** | `caop` | Memegang kunci CA, membuat Root CA dan Issuing CA, menerbitkan CRL |
| **RA (Registration Authority) Operator** | `raop`, `rose`, `rob` | Memeriksa identitas pemohon, menyetujui atau menolak permintaan sertifikat, memproses pencabutan |
| **User** | `alice`, `bob` | Mengajukan sertifikat (CSR), mengunduh sertifikat, meminta pencabutan |

Kata sandi semua akun demo pada konfigurasi contoh adalah `openxpki`.

Alur PKI yang dibangun adalah **dua tingkat (two-tier)**: *Root CA* menandatangani *Issuing CA*, dan *Issuing CA* menandatangani sertifikat milik user.

---

## 2. Instalasi (Docker)

### 2.1 Kebutuhan
- Docker Desktop dengan **Docker Compose v2** (perintah `docker compose`, bukan `docker-compose` v1)
- Git dan OpenSSL
- Di Windows, kerjakan langkah-langkah ini **di dalam WSL (Ubuntu)**. Konfigurasi contoh memakai *symlink* untuk realm `democa`, dan Git di Windows secara bawaan tidak membuat symlink.

### 2.2 Unduh repositori
```bash
git clone https://github.com/openxpki/openxpki-docker.git
cd openxpki-docker
git clone https://github.com/openxpki/openxpki-config.git --branch v3.34.0 --depth 1 openxpki-config
```
Folder konfigurasi harus bernama `openxpki-config` dan berada di dalam folder `openxpki-docker`.

> **Penting:** versi config harus sama dengan versi image Docker. `docker-compose.yml` memakai image `whiterabbitsecurity/openxpki3:3.34` (v3.34.4), sedangkan branch `community` sudah lebih baru dan membuat server gagal start (error `Log::Log4perl::Layout::JSON`). Karena itu dipakai tag `v3.34.0`.

Sesuaikan juga mount skema SQL di service `db` pada `docker-compose.yml`, karena nama filenya sudah berubah:
```yaml
      - ./openxpki-config/contrib/sql/mariadb-backend-schema.sql:/docker-entrypoint-initdb.d/01-backend-schema.sql
      - ./openxpki-config/contrib/sql/mariadb-frontend-schema.sql:/docker-entrypoint-initdb.d/02-frontend-schema.sql
```

### 2.3 Kunci untuk CLI (wajib)
```bash
mkdir -p config
openssl ecparam -name prime256v1 -genkey -noout -out config/client.key
chmod 644 config/client.key
openssl pkey -in config/client.key -pubout
```
Salin *public key* yang tampil ke file `openxpki-config/config.d/system/cli.yaml`, pada isian kunci yang sudah disediakan.

### 2.4 Secret untuk *vault* (wajib)
```bash
openssl rand -hex 32
```
Masukkan nilai tersebut ke entri `svault` di `openxpki-config/config.d/system/crypto.yaml`. **Simpan salinannya**, karena tanpa nilai ini data terenkripsi tidak bisa dibuka lagi.

### 2.5 Menjalankan
```bash
docker compose up -d web
docker compose ps
```
Ada empat container: `OpenXPKI_Database` (MariaDB), `OpenXPKI_Server`, `OpenXPKI_Client`, dan `OpenXPKI_WebUI`.
**[SCREENSHOT: hasil `docker compose ps`]**

Web UI tersedia di **https://localhost:8443/webui/index/**. Peringatan sertifikat di browser muncul karena TLS memakai sertifikat *dummy*; pilih *Advanced → Proceed*.

### 2.6 Masalah umum
| Gejala | Penyebab dan solusi |
|---|---|
| `No workflow configuration found for current realm` | Symlink realm `democa` rusak (biasanya karena di-*clone* dari Windows). Clone ulang di WSL, atau ganti symlink di `openxpki-config/config.d/realm` dengan salinan folder penuh. |
| Container server berhenti | Cek `docker compose logs server`, biasanya karena `cli.yaml` atau `crypto.yaml` belum diisi, atau versi config tidak cocok dengan image. |
| Database exit dengan `Can't read from a directory 'stdin'` | File `schema-mariadb.sql` tidak ada, sehingga Docker membuat folder kosong. Hapus folder itu dan ganti mount ke `mariadb-backend-schema.sql` dan `mariadb-frontend-schema.sql`, lalu `docker compose down -v`. |
| `container OpenXPKI_Server is unhealthy` (*Health check exceeded timeout (3s)*) | Komputer lambat. Naikkan `timeout` healthcheck di `docker-compose.yml` menjadi `20s` dan `retries` menjadi `20`. |
| Web UI menampilkan *Application Error, HTTP code: 502*, dan log client (`/var/log/openxpki-client/webui.log`) berisi `Access denied for user 'openxpki_session'` | User database untuk sesi Web UI belum dibuat. Jalankan di container database: `CREATE USER 'openxpki_session'@'localhost' IDENTIFIED BY 'mysecret'; GRANT SELECT, INSERT, UPDATE, DELETE ON openxpki.frontend_session TO 'openxpki_session'@'localhost';` (password harus sama dengan `client.d/service/webui/default.yaml`). |
| Container mati setelah Docker Desktop update/restart | Tambahkan `restart: unless-stopped` di setiap service pada `docker-compose.yml`. |
| Docker Desktop error `sailor-ingest.sock ... cannot be accessed` | File socket lama tertinggal. Tutup Docker Desktop, hapus file `sailor-ingest.sock*` di `%LOCALAPPDATA%\Docker\run`, lalu buka lagi. |

---

## 3. Menggunakan OpenXPKI sebagai **CA**

Tugas CA adalah menyiapkan hierarki kunci dan sertifikat CA.

### 3.1 Membuat hierarki CA (Root CA, Issuing CA, Data Vault)
Konfigurasi contoh menyediakan skrip yang membuat semuanya sekaligus:
```bash
docker compose exec -u pkiadm server /bin/bash /etc/openxpki/contrib/sampleconfig.sh
```
Skrip ini membuat:
- **Root CA** (realm `rootca`), yaitu kunci tertinggi yang ditandatangani sendiri (*self-signed*)
- **Issuing CA** (realm `democa`, alias `ca-signer-1`), yang ditandatangani oleh Root CA
- **Data Vault** (token `datasafe`) untuk mengenkripsi data rahasia di database
- Sertifikat untuk SCEP/EST (pendaftaran otomatis perangkat)

**[SCREENSHOT: output sampleconfig.sh]**

### 3.2 Cara manual (pemahaman konsep)
Pada instalasi sungguhan, kunci CA dibuat sendiri (misalnya dengan alat `clca` atau OpenSSL) lalu didaftarkan dengan perintah `oxi`:
```bash
oxi cli ping                                                     # cek koneksi, harus "result: ok"
oxi token add --realm rootca --type certsign --cert rootca.crt   # daftarkan Root CA
oxi token add --realm democa --type certsign --cert issuingca.crt --key issuingca.key
oxi certificate add --cert vault.crt
oxi token add --realm democa --type datasafe --cert vault.crt
oxi token list --realm democa                                    # lihat token yang aktif
oxi workflow create --realm democa --type crl_issuance           # terbitkan CRL, harus "state: SUCCESS"
```
Di Docker, jalankan perintah di atas dengan awalan `docker compose exec -u pkiadm server` (atau container `client`).

### 3.3 Tugas CA lewat Web UI
1. Login sebagai `caop` / `openxpki` di realm **democa**.
2. Lihat sertifikat CA di menu informasi CA (*CA certificates*): Root CA dan Issuing CA, beserta masa berlakunya.
3. Terbitkan **CRL (Certificate Revocation List)** agar sertifikat yang dicabut diketahui publik, lalu lihat daftarnya di menu *Revocation lists*.

**[SCREENSHOT: daftar sertifikat CA]** **[SCREENSHOT: CRL yang diterbitkan]**

---

## 4. Menggunakan OpenXPKI sebagai **RA**

RA tidak memegang kunci CA. RA bertugas **memverifikasi** permintaan sebelum CA menandatanganinya.

1. Login sebagai `raop` / `openxpki` (realm `democa`).
2. Di beranda RA atau di *workflow search*, buka permintaan sertifikat yang statusnya menunggu persetujuan (misalnya milik `alice`).
3. Periksa detail permintaan: *subject* (CN, O, email), SAN, profil (misalnya TLS Server atau User), panjang kunci, dan pemohonnya.
4. Pilih **Approve** jika data benar. Sertifikat langsung diterbitkan oleh Issuing CA. Pilih **Reject** jika data salah atau mencurigakan.
5. **Pencabutan:** buka permintaan pencabutan dari user, periksa alasannya (misalnya *keyCompromise*), lalu setujui. Sertifikat berstatus *REVOKED* dan akan tercantum di CRL berikutnya.
6. **Pencarian:** gunakan *Certificate search* untuk melihat semua sertifikat beserta statusnya (valid, revoked, expired).

Catatan *tenant*: `rose` hanya melihat permintaan dari *Alice Group*, dan `rob` hanya dari *Bob Group*. `raop` melihat keduanya.

**[SCREENSHOT: daftar request pending]** **[SCREENSHOT: halaman approve]**

---

## 5. Menggunakan OpenXPKI sebagai **User biasa**

### 5.1 Membuat CSR sendiri (disarankan, kunci privat tidak keluar dari komputer user)
```bash
openssl req -new -newkey rsa:3072 -nodes -keyout alice.key -out alice.csr \
  -subj "/CN=alice.example.local/O=Alice Group"
```

### 5.2 Mengajukan sertifikat
1. Login sebagai `alice` / `openxpki`.
2. Buka menu **Request → Request new certificate**.
3. Pilih profil (misalnya *TLS Server* atau *User Authentication*).
4. Pilih **Upload PKCS#10 (CSR)** lalu tempelkan isi `alice.csr`. Sebagai alternatif, biarkan server membuat kunci; kunci itu nanti diunduh sebagai PKCS#12 dengan kata sandi.
5. Lengkapi data *subject* dan SAN, lalu kirim. Status menjadi **PENDING** sampai disetujui RA.

### 5.3 Mengunduh sertifikat
Setelah RA menyetujui, buka permintaan tersebut, lalu unduh sertifikat dalam format **PEM / DER / PKCS#7 (chain) / PKCS#12**. Periksa hasilnya:
```bash
openssl x509 -in alice.crt -noout -text
```
Perhatikan bagian *Issuer* (Issuing CA), *Validity*, *Subject*, *Public Key*, dan *Signature*. Ini adalah isi sertifikat X.509 sesuai materi kuliah: nama pemilik, kunci publik, tanggal kedaluwarsa, nama CA, nomor seri, dan tanda tangan CA.

### 5.4 Meminta pencabutan
Buka menu **Request → Request revocation**, pilih sertifikat, lalu isi alasannya (misalnya *keyCompromise*). Permintaan ini kemudian diproses oleh RA (lihat bagian 4).

**[SCREENSHOT: form request]** **[SCREENSHOT: sertifikat terbit]** **[SCREENSHOT: openssl x509 -text]**

---

## 6. Ringkasan alur end-to-end

```
User (alice)        RA (raop)              CA (Issuing CA)       Publik
  |-- CSR ------------>|                        |                   |
  |                    |-- verifikasi, approve ->|                   |
  |<------------- sertifikat X.509 ditandatangani CA                |
  |-- minta revoke --->|-- approve ------------>|-- CRL ----------->|
```

## 7. Kesimpulan
OpenXPKI memisahkan tanggung jawab sesuai konsep PKI: **CA** memegang dan memakai kunci penandatangan, **RA** memverifikasi identitas dan menyetujui permintaan, dan **User** mengajukan serta memakai sertifikat. Pencabutan diumumkan lewat **CRL**, sehingga pihak lain bisa memastikan sebuah sertifikat masih sah.

## Referensi
- https://github.com/openxpki/openxpki-docker
- https://github.com/openxpki/openxpki-config (branch `community`, QUICKSTART.md)
- Materi kuliah *09 - Digital Certificates*, Baskoro Adi Pratomo, ITS
