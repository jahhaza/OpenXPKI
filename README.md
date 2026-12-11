# Tutorial Singkat OpenXPKI: Instalasi dan Penggunaan sebagai CA, RA, dan User

**Mata kuliah:** Information Security (Digital Certificates)
**Nama / NRP:** ______________________

> Semua screenshot di folder [`screenshots/`](screenshots/) diambil dari instalasi lokal OpenXPKI v3.34.4 (Docker) pada 11 Desember 2026.

## Cara cepat (repo ini)
```bash
git clone https://github.com/jahhaza/OpenXPKI.git
cd OpenXPKI
bash scripts/setup.sh      # jalankan di WSL/Linux, Docker harus sudah menyala
```
Script ini menjalankan langkah 2.2 sampai 3.1 sekaligus, termasuk perbaikan dari bagian *Masalah umum*. Kunci dan secret dibuat di komputer masing-masing dan tidak ikut di-commit. Setelah selesai, buka https://localhost:8443/webui/index/.

---

## 1. Pengantar

OpenXPKI adalah perangkat lunak *open source* untuk membangun **Public Key Infrastructure (PKI)**: membuat, mengelola, mendistribusikan, dan mencabut (*revoke*) sertifikat digital X.509. Di OpenXPKI ada tiga peran utama:

| Peran | Akun demo | Tugas |
|---|---|---|
| **CA (Certificate Authority) Operator** | `pkiadm` (CLI `oxi`) | Memegang kunci CA, membuat Root CA dan Issuing CA, menerbitkan CRL. Di Web UI demo, operasi CRL dijalankan operator lewat menu *PKI Operation* |
| **RA (Registration Authority) Operator** | `rose` (Alice Group), `rob` (Bob Group) | Memeriksa identitas pemohon, menyetujui atau menolak permintaan sertifikat, memproses pencabutan |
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
Ada empat container: `OpenXPKI_Database` (MariaDB), `OpenXPKI_Server`, `OpenXPKI_Client`, dan `OpenXPKI_WebUI`. Semuanya harus berstatus *healthy*.

![docker compose ps](screenshots/cli-01-docker-ps.png)

Web UI tersedia di **https://localhost:8443/webui/index/**. Peringatan sertifikat di browser muncul karena TLS memakai sertifikat *dummy*; pilih *Advanced → Proceed*. Pilih realm **Demo CA**, metode login **Test Accounts**, lalu masukkan username dan password `openxpki`.

![Login](screenshots/01-pilih-realm-login.jpg)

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

Hasilnya bisa dicek dengan `oxi token list --realm democa`: token penanda tangan `ca-signer-1` (Issuing CA) dan `ratoken-1` berstatus **ISSUED**, dan data vault memakai `svault`.

![oxi token list](screenshots/cli-02-token-list.png)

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
Di konfigurasi demo v3.34, operasi CA di Web UI dijalankan oleh akun operator (`rose` atau `rob`) lewat menu **PKI Operation → CA/CRL operation**. Kunci CA sendiri tetap tersimpan di server (*token* `ca-signer-1`) dan tidak pernah keluar ke browser.

1. Buka **PKI Operation**. Bagian *CA/CRL operation* berisi **Issue a Certificate Revocation List (CRL)** dan **Publish CA/CRL**.

   ![Menu PKI Operation](screenshots/15-ra-menu-pki-operation.jpg)

2. Pilih **Issue a Certificate Revocation List (CRL)**, centang **Enforce creation**, lalu **Continue**.

   ![Trigger CRL](screenshots/16-ca-trigger-crl.jpg)

3. CRL baru diterbitkan oleh *OpenXPKI Issuing DUMMY CA*.

   ![CRL issued](screenshots/17-ca-crl-issued.jpg)

4. Buka **Information → CA Certificates** untuk melihat sertifikat Issuing CA beserta masa berlakunya (10 tahun).

   ![CA Certificates](screenshots/18-ca-certificates.jpg)

---

## 4. Menggunakan OpenXPKI sebagai **RA**

RA tidak memegang kunci CA. RA bertugas **memverifikasi** permintaan sebelum CA menandatanganinya.

1. Login sebagai `rose` / `openxpki` (RA Operator, realm `democa`). Halaman awal RA menampilkan status sistem: CRL, token enkripsi `svault`, dan versi 3.34.4. Menunya juga lebih lengkap daripada user: **PKI Operation**, **Workflow Search**, dan **Bulk Approve/Reject**.

   ![RA login](screenshots/11-ra-login-status-sistem.jpg)

2. Buka request yang menunggu persetujuan, misalnya milik `alice` (workflow #511, status *Policy Violation Pending*). Periksa *subject*, SAN, profil, data pemohon, dan alasan pengecualian kebijakan.

   ![RA review](screenshots/12-ra-review-request.jpg)

3. Pilih **Approve Request** jika data benar. Sertifikat langsung ditandatangani oleh Issuing CA dan statusnya menjadi **Certificate Issued**. Pilihan lainnya: **Reject Request**, **Put Request on Hold**, atau mengubah *subject* dan masa berlaku.

   ![Certificate issued](screenshots/13-ra-certificate-issued.jpg)

4. **Pencabutan:** permintaan dari **Request → Revoke certificate** juga diperiksa dan disetujui RA. Sertifikat menjadi *REVOKED* dan akan tercantum di CRL berikutnya (bagian 3.3).
5. **Pencarian:** gunakan **Certificate Search** untuk melihat semua sertifikat beserta statusnya (valid, revoked, expired).

Catatan *tenant*: `rose` hanya melihat permintaan dari *Alice Group*, dan `rob` hanya dari *Bob Group*.

---

## 5. Menggunakan OpenXPKI sebagai **User biasa**

### 5.1 Membuat CSR sendiri (disarankan, kunci privat tidak keluar dari komputer user)
```bash
openssl req -new -newkey rsa:3072 -nodes -keyout alice.key -out alice.csr \
  -subj "/CN=alice.example.org/O=Alice Group"
```

### 5.2 Mengajukan sertifikat
1. Login sebagai `alice` / `openxpki`. Menu user hanya berisi **Request**, **Information**, **Certificate Search**, dan **Enrollment Workflow Search**.

   ![Alice home](screenshots/02-alice-home.jpg)

2. Buka **Request → Request certificate**.

   ![Menu Request](screenshots/03-alice-menu-request.jpg)

3. Pilih profil, di sini **TLS/Web Server**.

   ![Pilih profil](screenshots/04-alice-pilih-profil.jpg)

4. Pilih **Upload CSR (PKCS10)**. Pilihan lainnya, **Generate Key on PKI**, membuat kunci di server.

   ![Tipe request](screenshots/05-alice-pilih-tipe-request.jpg)

5. Tempelkan isi `alice.csr`, lalu **Continue**.

   ![Upload CSR](screenshots/06-alice-upload-csr.jpg)

6. Periksa *hostname* (diambil otomatis dari CSR) dan isi informasi tambahan untuk RA.

   ![Edit subject](screenshots/07-alice-edit-subject.jpg)
   ![Info request](screenshots/08-alice-info-request.jpg)

7. Periksa ringkasan request. Pengecekan DNS gagal karena `alice.example.org` hanya nama demo, jadi pilih **Submit with Policy Exception** dan isi alasannya.

   ![Review request](screenshots/09-alice-review-request.jpg)

8. Status request menjadi **Policy Violation Pending** sampai RA memeriksanya (bagian 4).

   ![Pending](screenshots/10-alice-request-pending.jpg)

### 5.3 Melihat dan mengunduh sertifikat
Setelah RA menyetujui, klik sertifikat di halaman request untuk melihat detailnya: subject, SAN, serial, masa berlaku (1 tahun), status **Issued**, issuer, dan tautan unduh (PEM/DER).

![Detail sertifikat](screenshots/14-detail-sertifikat-x509.jpg)

Periksa hasilnya dengan OpenSSL, lalu verifikasi rantainya sampai Root CA:
```bash
openssl x509 -in alice.crt -noout -subject -issuer -serial -dates -ext subjectAltName,keyUsage,extendedKeyUsage
openssl verify -CAfile root.crt -untrusted issuing.crt alice.crt
```

![openssl verify](screenshots/cli-03-openssl-verify.png)

Isi sertifikat X.509 ini sesuai materi kuliah: nama pemilik (*subject*), kunci publik, tanggal kedaluwarsa (*notAfter*), nama CA (*issuer*), nomor seri, dan tanda tangan CA. Hasil `alice.crt: OK` membuktikan rantai kepercayaan **Root CA → Issuing CA → alice** valid.

### 5.4 Meminta pencabutan
Buka menu **Request → Revoke certificate**, pilih sertifikat, lalu isi alasannya (misalnya *keyCompromise*). Permintaan ini kemudian diproses oleh RA (lihat bagian 4).

---

## 6. Ringkasan alur end-to-end

```
User (alice)        RA (rose)              CA (Issuing CA)       Publik
  |-- CSR ------------>|                        |                   |
  |                    |-- verifikasi, approve ->|                   |
  |<------------- sertifikat X.509 ditandatangani CA                |
  |-- minta revoke --->|-- approve ------------>|-- CRL ----------->|
```

## 7. Kesimpulan
OpenXPKI memisahkan tanggung jawab sesuai konsep PKI: **CA** memegang dan memakai kunci penandatangan, **RA** memverifikasi identitas dan menyetujui permintaan, dan **User** mengajukan serta memakai sertifikat. Pencabutan diumumkan lewat **CRL**, sehingga pihak lain bisa memastikan sebuah sertifikat masih sah.

## Referensi
- https://github.com/openxpki/openxpki-docker
- https://github.com/openxpki/openxpki-config (tag `v3.34.0`, QUICKSTART.md)
- Materi kuliah *09 - Digital Certificates*, Baskoro Adi Pratomo, ITS
