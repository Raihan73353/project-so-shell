#!/bin/bash

# 1. Tentukan lokasi file database
DIR_SCRIPT=$(dirname "$0")
FILE_DB="$DIR_SCRIPT/../database/lowongan.json"
FILE_PENGGUNA="$DIR_SCRIPT/../database/pengguna.json"
FILE_LOCK="/tmp/portal_karir_lowongan.lock"

# 2. Cetak Header HTTP wajib CGI
echo "Content-Type: application/json; charset=UTF-8"
echo ""

# 3. Pastikan file database ada
if [ ! -f "$FILE_DB" ]; then
    echo '{"status": "error", "pesan": "File database lowongan tidak ditemukan"}'
    exit 0
fi

# Fungsi sederhana untuk mengubah kode URL menjadi teks biasa
decode_url() {
    local teks="$1"
    teks="${teks//+/ }"
    teks="${teks//\\/}"
    printf '%b' "${teks//%/\\x}" 2>/dev/null
}

# Fungsi verifikasi akun langsung ke pengguna.json (tanpa token/sesi.json)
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
# METODE 1: GET (Publik - Daftar, Cari, Filter, & Detail)
# ==========================================================
if [ "$REQUEST_METHOD" = "GET" ]; then
    PARAM_ID=""
    PARAM_CARI=""
    PARAM_TIPE=""

    if [ -n "$QUERY_STRING" ]; then
        IFS='&' read -ra PASANGAN <<< "$QUERY_STRING"

        for item in "${PASANGAN[@]}"; do
            KUNCI="${item%%=*}"
            NILAI="${item#*=}"

            if [ "$KUNCI" = "$item" ]; then
                NILAI=""
            fi

            NILAI_BERSIH=$(decode_url "$NILAI")

            if [ "$KUNCI" = "id" ]; then
                PARAM_ID="$NILAI_BERSIH"
            elif [ "$KUNCI" = "cari" ]; then
                PARAM_CARI="$NILAI_BERSIH"
            elif [ "$KUNCI" = "tipe" ]; then
                PARAM_TIPE="$NILAI_BERSIH"
            fi
        done
    fi

    # KASUS A: Jika parameter 'id' diisi, kembalikan 1 data lowongan untuk detail.html
    if [ -n "$PARAM_ID" ]; then
        HASIL_DETAIL=$(flock -s "$FILE_DB" jq --arg id_cari "$PARAM_ID" '
            map(select(.id == $id_cari)) |
            if length > 0 then
                {"status": "sukses", "data": .[0]}
            else
                {"status": "error", "pesan": "Lowongan tidak ditemukan"}
            end
        ' "$FILE_DB" 2>/dev/null)

        if [ $? -eq 0 ]; then
            echo "$HASIL_DETAIL"
        else
            echo '{"status": "error", "pesan": "Gagal membaca data detail lowongan"}'
        fi
        exit 0
    fi

    # KASUS B: Jika 'id' kosong, kembalikan daftar lowongan sesuai pencarian & filter
    HASIL_DAFTAR=$(flock -s "$FILE_DB" jq --arg kata "$PARAM_CARI" --arg tipe "$PARAM_TIPE" '
        ($kata | ascii_downcase) as $kata_kecil |
        [
            .[] |
            select(.status == "aktif") |
            select($tipe == "" or .tipe == $tipe) |
            select(
                $kata_kecil == "" or
                ((.judul // "") | ascii_downcase | contains($kata_kecil)) or
                ((.perusahaan // "") | ascii_downcase | contains($kata_kecil)) or
                ((.lokasi // "") | ascii_downcase | contains($kata_kecil))
            )
        ] | reverse |
        {"status": "sukses", "data": .}
    ' "$FILE_DB" 2>/dev/null)

    if [ $? -eq 0 ]; then
        echo "$HASIL_DAFTAR"
    else
        echo '{"status": "error", "pesan": "Format data di lowongan.json tidak valid"}'
    fi
    exit 0
fi

# ==========================================================
# METODE 2: POST (Kelola Lowongan di Dasbor Perusahaan & Admin)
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

    EMAIL_PENGGUNA=$(printf '%s' "$BODY" | jq -r '.email_pengguna // ""')
    if ! verifikasi_pengguna "$EMAIL_PENGGUNA"; then
        echo '{"status": "error", "kode_error": "SESI_TIDAK_VALID", "pesan": "Akun tidak ditemukan atau tidak memiliki akses. Silakan masuk kembali."}'
        exit 0
    fi

    AKSI=$(printf '%s' "$BODY" | jq -r '.aksi // ""')

    # 1. Lihat Daftar Lowongan di Dasbor
    if [ "$AKSI" = "daftar_dasbor" ]; then
        HASIL=$(flock -s "$FILE_DB" jq --arg peran "$USER_PERAN" --arg uid "$USER_ID" --arg nama "$USER_NAMA" '
            [
                .[] |
                select(
                    $peran == "admin" or
                    (.id_perusahaan == $uid and $uid != "") or
                    ((.id_perusahaan // "") == "" and .perusahaan == $nama)
                )
            ] | reverse |
            {"status": "sukses", "data": .}
        ' "$FILE_DB" 2>/dev/null)

        if [ -n "$HASIL" ]; then
            echo "$HASIL"
        else
            echo '{"status":"error","pesan":"Gagal membaca daftar lowongan"}'
        fi
        exit 0
    fi

    # 2. Tambah Lowongan Baru
    if [ "$AKSI" = "tambah" ]; then
        JUDUL=$(printf '%s' "$BODY" | jq -r '.judul // ""')
        TIPE=$(printf '%s' "$BODY" | jq -r '.tipe // ""')
        LOKASI=$(printf '%s' "$BODY" | jq -r '.lokasi // ""')
        GAJI=$(printf '%s' "$BODY" | jq -r '.gaji // ""')
        DESKRIPSI=$(printf '%s' "$BODY" | jq -r '.deskripsi // ""')
        PERUSAHAAN_INPUT=$(printf '%s' "$BODY" | jq -r '.perusahaan // ""')

        if [ -z "$JUDUL" ] || [ -z "$TIPE" ] || [ -z "$LOKASI" ] || [ -z "$DESKRIPSI" ]; then
            echo '{"status": "error", "pesan": "Judul, tipe, lokasi, dan deskripsi wajib diisi"}'
            exit 0
        fi

        if [ "$USER_PERAN" = "admin" ]; then
            NAMA_PERUSAHAAN="${PERUSAHAAN_INPUT:-$USER_NAMA}"
            ID_PERUSAHAAN=""
        else
            NAMA_PERUSAHAAN="$USER_NAMA"
            ID_PERUSAHAAN="$USER_ID"
        fi

        ID_BARU="LWG-$(date +%s)-$RANDOM"

        exec 200>"$FILE_LOCK"
        flock -x 200

        FILE_TEMP="${FILE_DB}.tmp.$$"
        jq --arg id "$ID_BARU" \
           --arg id_prs "$ID_PERUSAHAAN" \
           --arg judul "$JUDUL" \
           --arg prs "$NAMA_PERUSAHAAN" \
           --arg tipe "$TIPE" \
           --arg lokasi "$LOKASI" \
           --arg gaji "$GAJI" \
           --arg desk "$DESKRIPSI" '
            . + [{
                id: $id,
                id_perusahaan: $id_prs,
                judul: $judul,
                perusahaan: $prs,
                tipe: $tipe,
                lokasi: $lokasi,
                gaji: $gaji,
                deskripsi: $desk,
                status: "aktif"
            }]
        ' "$FILE_DB" > "$FILE_TEMP" 2>/dev/null

        if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
            mv "$FILE_TEMP" "$FILE_DB"
            jq -n --arg id "$ID_BARU" '{
                status: "sukses",
                pesan: "Lowongan berhasil dipublikasikan",
                data: { id: $id }
            }'
        else
            rm -f "$FILE_TEMP"
            echo '{"status": "error", "pesan": "Gagal menyimpan lowongan ke database"}'
        fi
        exit 0
    fi

    # 3. Ubah Status Lowongan (aktif / tutup)
    if [ "$AKSI" = "ubah_status" ]; then
        ID_LWG=$(printf '%s' "$BODY" | jq -r '.id_lowongan // ""')
        STATUS_BARU=$(printf '%s' "$BODY" | jq -r '.status // ""')

        if [ -z "$ID_LWG" ] || { [ "$STATUS_BARU" != "aktif" ] && [ "$STATUS_BARU" != "tutup" ]; }; then
            echo '{"status": "error", "pesan": "ID lowongan atau status tujuan tidak valid"}'
            exit 0
        fi

        exec 200>"$FILE_LOCK"
        flock -x 200

        BERHAK=$(jq --arg id "$ID_LWG" --arg peran "$USER_PERAN" --arg uid "$USER_ID" --arg nama "$USER_NAMA" '
            any(.[]; .id == $id and (
                $peran == "admin" or
                (.id_perusahaan == $uid and $uid != "") or
                ((.id_perusahaan // "") == "" and .perusahaan == $nama)
            ))
        ' "$FILE_DB" 2>/dev/null)

        if [ "$BERHAK" != "true" ]; then
            echo '{"status": "error", "pesan": "Lowongan tidak ditemukan atau Anda tidak memiliki akses"}'
            exit 0
        fi

        FILE_TEMP="${FILE_DB}.tmp.$$"
        jq --arg id "$ID_LWG" --arg st "$STATUS_BARU" '
            map(if .id == $id then .status = $st else . end)
        ' "$FILE_DB" > "$FILE_TEMP" 2>/dev/null

        if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
            mv "$FILE_TEMP" "$FILE_DB"
            echo '{"status": "sukses", "pesan": "Status lowongan berhasil diperbarui"}'
        else
            rm -f "$FILE_TEMP"
            echo '{"status": "error", "pesan": "Gagal memperbarui status lowongan"}'
        fi
        exit 0
    fi

    # 4. Hapus Lowongan Permanen
    if [ "$AKSI" = "hapus" ]; then
        ID_LWG=$(printf '%s' "$BODY" | jq -r '.id_lowongan // ""')

        if [ -z "$ID_LWG" ]; then
            echo '{"status": "error", "pesan": "ID lowongan wajib diisi"}'
            exit 0
        fi

        exec 200>"$FILE_LOCK"
        flock -x 200

        BERHAK=$(jq --arg id "$ID_LWG" --arg peran "$USER_PERAN" --arg uid "$USER_ID" --arg nama "$USER_NAMA" '
            any(.[]; .id == $id and (
                $peran == "admin" or
                (.id_perusahaan == $uid and $uid != "") or
                ((.id_perusahaan // "") == "" and .perusahaan == $nama)
            ))
        ' "$FILE_DB" 2>/dev/null)

        if [ "$BERHAK" != "true" ]; then
            echo '{"status": "error", "pesan": "Lowongan tidak ditemukan atau Anda tidak memiliki akses"}'
            exit 0
        fi

        FILE_TEMP="${FILE_DB}.tmp.$$"
        jq --arg id "$ID_LWG" '
            map(select(.id != $id))
        ' "$FILE_DB" > "$FILE_TEMP" 2>/dev/null

        if [ $? -eq 0 ] && [ -s "$FILE_TEMP" ]; then
            mv "$FILE_TEMP" "$FILE_DB"
            echo '{"status": "sukses", "pesan": "Lowongan berhasil dihapus"}'
        else
            rm -f "$FILE_TEMP"
            echo '{"status": "error", "pesan": "Gagal menghapus lowongan"}'
        fi
        exit 0
    fi

    echo '{"status": "error", "pesan": "Aksi tidak dikenali"}'
    exit 0
fi

echo '{"status": "error", "pesan": "Metode HTTP tidak didukung"}'