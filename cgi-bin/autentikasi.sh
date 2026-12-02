#!/bin/bash

# 1. Lokasi database pengguna dan file kunci (lock) di /tmp agar folder database tetap rapi
DIR_SCRIPT=$(dirname "$0")
FILE_DB="$DIR_SCRIPT/../database/pengguna.json"
FILE_LOCK="/tmp/portal_karir_pengguna.lock"

# 2. Header HTTP wajib CGI
echo "Content-Type: application/json; charset=UTF-8"
echo ""

# 3. Pastikan database tersedia
if [ ! -f "$FILE_DB" ]; then
    echo '{"status": "error", "pesan": "File database pengguna tidak ditemukan"}'
    exit 0
fi

# 4. Autentikasi hanya boleh diakses menggunakan metode POST
if [ "$REQUEST_METHOD" != "POST" ]; then
    echo '{"status": "error", "pesan": "Gunakan metode POST untuk autentikasi"}'
    exit 0
fi

# 5. Membaca isi kiriman JSON (body) dari browser sesuai panjang CONTENT_LENGTH
BODY=""
if [ -n "$CONTENT_LENGTH" ] && [ "$CONTENT_LENGTH" -gt 0 ] 2>/dev/null; then
    BODY=$(head -c "$CONTENT_LENGTH")
fi

# Validasi: pastikan data yang dikirim browser adalah JSON yang sah
if ! printf '%s' "$BODY" | jq empty 2>/dev/null; then
    echo '{"status": "error", "pesan": "Format data permintaan bukan JSON yang valid"}'
    exit 0
fi

# Ambil nilai field "aksi" (daftar / masuk)
AKSI=$(printf '%s' "$BODY" | jq -r '.aksi // ""')

# 6. Pasang kunci eksklusif (flock -x) sebelum membaca & menulis database pengguna
exec 200>"$FILE_LOCK"
flock -x 200

# ==========================================================
# AKSI 1: REGISTRASI AKUN BARU (Pelamar / Perusahaan)
# ==========================================================
if [ "$AKSI" = "daftar" ]; then
    NAMA=$(printf '%s' "$BODY" | jq -r '.nama // ""')
    EMAIL_MENTAH=$(printf '%s' "$BODY" | jq -r '.email // ""')
    PASSWORD=$(printf '%s' "$BODY" | jq -r '.password // ""')
    PERAN=$(printf '%s' "$BODY" | jq -r '.peran // ""')

    # Ubah email ke huruf kecil semua agar tidak ada duplikat beda huruf besar/kecil
    EMAIL=$(printf '%s' "$EMAIL_MENTAH" | tr '[:upper:]' '[:lower:]')

    # Validasi input dasar
    if [ -z "$NAMA" ] || [ -z "$EMAIL" ] || [ -z "$PASSWORD" ]; then
        echo '{"status": "error", "pesan": "Nama, email, dan kata sandi wajib diisi"}'
        exit 0
    fi

    if [ ${#PASSWORD} -lt 6 ]; then
        echo '{"status": "error", "pesan": "Kata sandi minimal harus 6 karakter"}'
        exit 0
    fi

    # Batasi registrasi publik hanya untuk pelamar atau perusahaan (bukan admin)
    if [ "$PERAN" != "pelamar" ] && [ "$PERAN" != "perusahaan" ]; then
        echo '{"status": "error", "pesan": "Peran tidak valid. Pilih Pelamar atau Perusahaan"}'
        exit 0
    fi

    # Cek apakah email sudah pernah didaftarkan
    SUDAH_ADA=$(jq --arg email "$EMAIL" 'any(.[]; .email == $email)' "$FILE_DB" 2>/dev/null)
    if [ "$SUDAH_ADA" = "true" ]; then
        echo '{"status": "error", "pesan": "Email tersebut sudah terdaftar, silakan masuk"}'
        exit 0
    fi

    # Buat ID unik
    ID_BARU="USR-$(date +%s)-$RANDOM"

    # Simpan ke file sementara dulu agar pengguna.json tidak rusak bila proses gagal
    FILE_TEMP="${FILE_DB}.tmp.$$"
    jq --arg id "$ID_BARU" --arg nama "$NAMA" --arg email "$EMAIL" --arg peran "$PERAN" --arg password "$PASSWORD" '
        . + [{
            id: $id,
            nama: $nama,
            email: $email,
            peran: $peran,
            password: $password
        }]
    ' "$FILE_DB" > "$FILE_TEMP" 2>/dev/null

    if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
        mv "$FILE_TEMP" "$FILE_DB"
        echo '{"status": "sukses", "pesan": "Registrasi berhasil! Silakan masuk dengan akun baru Anda."}'
    else
        rm -f "$FILE_TEMP"
        echo '{"status": "error", "pesan": "Gagal menyimpan data akun ke database"}'
    fi
    exit 0
fi

# ==========================================================
# AKSI 2: MASUK (LOGIN)
# ==========================================================
if [ "$AKSI" = "masuk" ]; then
    EMAIL_MENTAH=$(printf '%s' "$BODY" | jq -r '.email // ""')
    PASSWORD=$(printf '%s' "$BODY" | jq -r '.password // ""')
    EMAIL=$(printf '%s' "$EMAIL_MENTAH" | tr '[:upper:]' '[:lower:]')

    if [ -z "$EMAIL" ] || [ -z "$PASSWORD" ]; then
        echo '{"status": "error", "pesan": "Email dan kata sandi wajib diisi"}'
        exit 0
    fi

    # Cari akun berdasarkan email
    DATA_USER=$(jq --arg email "$EMAIL" 'map(select(.email == $email)) | .[0] // empty' "$FILE_DB" 2>/dev/null)

    if [ -z "$DATA_USER" ]; then
        echo '{"status": "error", "pesan": "Email atau kata sandi salah"}'
        exit 0
    fi

    # Ambil data profil dan password dari database
    ID_USER=$(printf '%s' "$DATA_USER" | jq -r '.id // ""')
    NAMA_USER=$(printf '%s' "$DATA_USER" | jq -r '.nama // ""')
    PERAN_USER=$(printf '%s' "$DATA_USER" | jq -r '.peran // ""')
    PASSWORD_DB=$(printf '%s' "$DATA_USER" | jq -r '.password // ""')

    # Bandingkan kata sandi langsung
    if [ "$PASSWORD" != "$PASSWORD_DB" ]; then
        echo '{"status": "error", "pesan": "Email atau kata sandi salah"}'
        exit 0
    fi

    # Kirim data profil ke browser tanpa menyertakan password
    jq -n --arg id "$ID_USER" --arg nama "$NAMA_USER" --arg email "$EMAIL" --arg peran "$PERAN_USER" '{
        status: "sukses",
        pesan: "Berhasil masuk",
        data: {id: $id, nama: $nama, email: $email, peran: $peran}
    }'
    exit 0
fi

# Jika aksi tidak dikenali
echo '{"status": "error", "pesan": "Aksi tidak dikenali"}'