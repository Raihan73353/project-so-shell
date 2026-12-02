#!/bin/bash

DIR_SCRIPT=$(dirname "$0")
FILE_LAMARAN="$DIR_SCRIPT/../database/lamaran.json"
FILE_LOWONGAN="$DIR_SCRIPT/../database/lowongan.json"
FILE_PENGGUNA="$DIR_SCRIPT/../database/pengguna.json"
FILE_LOCK="/tmp/portal_karir_lamaran.lock"

echo "Content-Type: application/json; charset=UTF-8"
echo ""

if [ ! -f "$FILE_LAMARAN" ] || [ ! -f "$FILE_LOWONGAN" ]; then
    echo '{"status": "error", "pesan": "File database lamaran atau lowongan tidak ditemukan"}'
    exit 0
fi

decode_url() {
    local teks="$1"
    teks="${teks//+/ }"
    teks="${teks//\\/}"
    printf '%b' "${teks//%/\\x}" 2>/dev/null
}

verifikasi_pengguna() {
    local email_mentah="$1"
    local email_cari
    email_cari=$(printf '%s' "$email_mentah" | tr '[:upper:]' '[:lower:]')

    if [ -z "$email_cari" ] || [ ! -f "$FILE_PENGGUNA" ]; then
        return 1
    fi

    DATA_USER=$(jq -c --arg em "$email_cari" '
        map(select(.email == $em)) | .[0] // empty
    ' "$FILE_PENGGUNA" 2>/dev/null)

    if [ -z "$DATA_USER" ]; then
        return 1
    fi

    USER_ID=$(printf '%s' "$DATA_USER" | jq -r '.id // ""')
    USER_EMAIL=$(printf '%s' "$DATA_USER" | jq -r '.email // ""')
    USER_NAMA=$(printf '%s' "$DATA_USER" | jq -r '.nama // ""')
    USER_PERAN=$(printf '%s' "$DATA_USER" | jq -r '.peran // ""')

    if [ "$USER_PERAN" != "perusahaan" ] && [ "$USER_PERAN" != "admin" ]; then
        return 1
    fi

    return 0
}

# ==========================================================
# METODE 1: GET (Cek Status Lamaran oleh Pelamar via Kode/Email)
# ==========================================================
if [ "$REQUEST_METHOD" = "GET" ]; then
    PARAM_KODE=""
    PARAM_EMAIL=""

    if [ -n "$QUERY_STRING" ]; then
        IFS='&' read -ra PASANGAN <<< "$QUERY_STRING"
        for item in "${PASANGAN[@]}"; do
            KUNCI="${item%%=*}"
            NILAI="${item#*=}"
            if [ "$KUNCI" = "$item" ]; then
                NILAI=""
            fi
            NILAI_BERSIH=$(decode_url "$NILAI")

            if [ "$KUNCI" = "kode" ]; then
                PARAM_KODE="$NILAI_BERSIH"
            elif [ "$KUNCI" = "email" ]; then
                PARAM_EMAIL=$(printf '%s' "$NILAI_BERSIH" | tr '[:upper:]' '[:lower:]')
            fi
        done
    fi

    if [ -z "$PARAM_KODE" ] && [ -z "$PARAM_EMAIL" ]; then
        echo '{"status": "error", "pesan": "Masukkan kode lamaran atau email untuk mengecek status"}'
        exit 0
    fi

    HASIL_CEK=$(flock -s "$FILE_LAMARAN" jq --arg kode "$PARAM_KODE" --arg email "$PARAM_EMAIL" '
        [
            .[] |
            select(
                ($kode != "" and .id == $kode) or
                ($email != "" and .email == $email)
            ) |
            {
                id: .id,
                id_lowongan: .id_lowongan,
                judul_lowongan: .judul_lowongan,
                perusahaan: .perusahaan,
                nama_pelamar: .nama_pelamar,
                status: .status,
                tanggal: .tanggal
            }
        ] | reverse |
        {"status": "sukses", "data": .}
    ' "$FILE_LAMARAN" 2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "$HASIL_CEK"
    else
        echo '{"status": "error", "pesan": "Gagal membaca database lamaran"}'
    fi
    exit 0
fi

# ==========================================================
# METODE 2: POST (Kirim Lamaran Publik & Kelola Dasbor)
# ==========================================================
if [ "$REQUEST_METHOD" = "POST" ]; then
    BODY=""
    if [ -n "$CONTENT_LENGTH" ] && [ "$CONTENT_LENGTH" -gt 0 ] 2>/dev/null; then
        BODY=$(head -c "$CONTENT_LENGTH")
    fi

    if ! printf '%s' "$BODY" | jq empty 2>/dev/null; then
        echo '{"status": "error", "pesan": "Format data permintaan bukan JSON yang valid"}'
        exit 0
    fi

    AKSI=$(printf '%s' "$BODY" | jq -r '.aksi // "kirim"')

    # 1. Kirim Lamaran Baru (Tanpa Login)
    if [ "$AKSI" = "kirim" ]; then
        ID_LOWONGAN=$(printf '%s' "$BODY" | jq -r '.id_lowongan // ""')
        NAMA=$(printf '%s' "$BODY" | jq -r '.nama_pelamar // ""')
        EMAIL_MENTAH=$(printf '%s' "$BODY" | jq -r '.email // ""')
        TELEPON=$(printf '%s' "$BODY" | jq -r '.telepon // ""')
        LINK_CV=$(printf '%s' "$BODY" | jq -r '(.link_cv // "") | gsub("^\\s+|\\s+$"; "")')
        PESAN=$(printf '%s' "$BODY" | jq -r '.pesan // ""')

        EMAIL=$(printf '%s' "$EMAIL_MENTAH" | tr '[:upper:]' '[:lower:]')

        # Hapus pengecekan LINK_CV agar opsional
        if [ -z "$ID_LOWONGAN" ] || [ -z "$NAMA" ] || [ -z "$EMAIL" ] || [ -z "$TELEPON" ]; then
            echo '{"status": "error", "pesan": "Nama, email, dan nomor HP wajib diisi"}'
            exit 0
        fi

        if [[ "$EMAIL" != *"@"*"."* ]]; then
            echo '{"status": "error", "pesan": "Format alamat email tidak valid"}'
            exit 0
        fi

        # Validasi URL hanya dijalankan jika LINK_CV tidak kosong
        if [ -n "$LINK_CV" ] && [[ "$LINK_CV" != http://* ]] && [[ "$LINK_CV" != https://* ]]; then
            echo '{"status": "error", "pesan": "Link CV/Portofolio harus diawali http:// atau https://"}'
            exit 0
        fi

        DATA_LOWONGAN=$(flock -s "$FILE_LOWONGAN" jq --arg id "$ID_LOWONGAN" '
            map(select(.id == $id and .status == "aktif")) | .[0] // empty
        ' "$FILE_LOWONGAN" 2>/dev/null)

        if [ -z "$DATA_LOWONGAN" ]; then
            echo '{"status": "error", "pesan": "Lowongan tidak ditemukan atau sudah ditutup"}'
            exit 0
        fi

        JUDUL_LOWONGAN=$(printf '%s' "$DATA_LOWONGAN" | jq -r '.judul // ""')
        NAMA_PERUSAHAAN=$(printf '%s' "$DATA_LOWONGAN" | jq -r '.perusahaan // ""')
        ID_PERUSAHAAN=$(printf '%s' "$DATA_LOWONGAN" | jq -r '.id_perusahaan // ""')

        exec 200>"$FILE_LOCK"
        flock -x 200

        SUDAH_MELAMAR=$(jq --arg id "$ID_LOWONGAN" --arg email "$EMAIL" '
            any(.[]; .id_lowongan == $id and .email == $email)
        ' "$FILE_LAMARAN" 2>/dev/null)

        if [ "$SUDAH_MELAMAR" = "true" ]; then
            echo '{"status": "error", "pesan": "Email ini sudah pernah melamar pada lowongan tersebut"}'
            exit 0
        fi

        KODE_LAMARAN="LMR-$(date +%s)-$RANDOM"
        TANGGAL=$(date +"%Y-%m-%d %H:%M")

        FILE_TEMP="${FILE_LAMARAN}.tmp.$$"
        jq --arg id "$KODE_LAMARAN" \
           --arg id_lwg "$ID_LOWONGAN" \
           --arg id_prs "$ID_PERUSAHAAN" \
           --arg judul "$JUDUL_LOWONGAN" \
           --arg prs "$NAMA_PERUSAHAAN" \
           --arg nama "$NAMA" \
           --arg email "$EMAIL" \
           --arg telp "$TELEPON" \
           --arg cv "$LINK_CV" \
           --arg pesan "$PESAN" \
           --arg tgl "$TANGGAL" '
            . + [{
                id: $id,
                id_lowongan: $id_lwg,
                id_perusahaan: $id_prs,
                judul_lowongan: $judul,
                perusahaan: $prs,
                nama_pelamar: $nama,
                email: $email,
                telepon: $telp,
                link_cv: $cv,
                pesan: $pesan,
                status: "Menunggu",
                tanggal: $tgl
            }]
        ' "$FILE_LAMARAN" > "$FILE_TEMP" 2>/dev/null

        if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
            mv "$FILE_TEMP" "$FILE_LAMARAN"
            jq -n --arg kode "$KODE_LAMARAN" '{
                status: "sukses",
                pesan: "Lamaran berhasil dikirim! Simpan kode lamaran Anda untuk mengecek status.",
                data: { kode_lamaran: $kode }
            }'
        else
            rm -f "$FILE_TEMP"
            echo '{"status": "error", "pesan": "Gagal menyimpan data lamaran ke database"}'
        fi
        exit 0
    fi

    # Aksi berikut wajib akun Perusahaan atau Admin yang terdaftar
    EMAIL_PENGGUNA=$(printf '%s' "$BODY" | jq -r '.email_pengguna // ""')
    if ! verifikasi_pengguna "$EMAIL_PENGGUNA"; then
        echo '{"status": "error", "kode_error": "SESI_TIDAK_VALID", "pesan": "Akun tidak ditemukan atau tidak memiliki akses. Silakan masuk kembali."}'
        exit 0
    fi

    # 2. Lihat Daftar Pelamar Masuk di Dasbor
    if [ "$AKSI" = "daftar_dasbor" ]; then
        HASIL=$(flock -s "$FILE_LAMARAN" jq --arg peran "$USER_PERAN" --arg uid "$USER_ID" --arg nama "$USER_NAMA" '
            [
                .[] |
                select(
                    $peran == "admin" or
                    (.id_perusahaan == $uid and $uid != "") or
                    ((.id_perusahaan // "") == "" and .perusahaan == $nama)
                )
            ] | reverse |
            {"status": "sukses", "data": .}
        ' "$FILE_LAMARAN" 2>/dev/null)

        if [ -n "$HASIL" ]; then
            echo "$HASIL"
        else
            echo '{"status":"error","pesan":"Gagal membaca daftar pelamar"}'
        fi
        exit 0
    fi

    # 3. Ubah Status Lamaran (Menunggu / Diterima / Ditolak)
    if [ "$AKSI" = "ubah_status" ]; then
        ID_LMR=$(printf '%s' "$BODY" | jq -r '.id_lamaran // ""')
        STATUS_BARU=$(printf '%s' "$BODY" | jq -r '.status // ""')

        if [ -z "$ID_LMR" ] || { [ "$STATUS_BARU" != "Menunggu" ] && [ "$STATUS_BARU" != "Diterima" ] && [ "$STATUS_BARU" != "Ditolak" ]; }; then
            echo '{"status": "error", "pesan": "ID lamaran atau status tujuan tidak valid"}'
            exit 0
        fi

        exec 200>"$FILE_LOCK"
        flock -x 200

        BERHAK=$(jq --arg id "$ID_LMR" --arg peran "$USER_PERAN" --arg uid "$USER_ID" --arg nama "$USER_NAMA" '
            any(.[]; .id == $id and (
                $peran == "admin" or
                (.id_perusahaan == $uid and $uid != "") or
                ((.id_perusahaan // "") == "" and .perusahaan == $nama)
            ))
        ' "$FILE_LAMARAN" 2>/dev/null)

        if [ "$BERHAK" != "true" ]; then
            echo '{"status": "error", "pesan": "Data lamaran tidak ditemukan atau Anda tidak memiliki akses"}'
            exit 0
        fi

        FILE_TEMP="${FILE_LAMARAN}.tmp.$$"
        jq --arg id "$ID_LMR" --arg st "$STATUS_BARU" '
            map(if .id == $id then .status = $st else . end)
        ' "$FILE_LAMARAN" > "$FILE_TEMP" 2>/dev/null

        if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
            mv "$FILE_TEMP" "$FILE_LAMARAN"
            echo '{"status": "sukses", "pesan": "Status lamaran berhasil diperbarui"}'
        else
            rm -f "$FILE_TEMP"
            echo '{"status": "error", "pesan": "Gagal memperbarui status lamaran"}'
        fi
        exit 0
    fi

    echo '{"status": "error", "pesan": "Aksi tidak dikenali"}'
    exit 0
fi

echo '{"status": "error", "pesan": "Metode HTTP tidak didukung"}'