// ==========================================================
// 1. UTILITAS KEAMANAN & MANAJEMEN SESI (Perusahaan & Admin)
// ==========================================================
function amankanTeks(teks) {
    const elemen = document.createElement("div");
    elemen.textContent = teks || "";
    return elemen.innerHTML;
}

function ambilSesi() {
    try {
        const data = localStorage.getItem("sesi_portal_karier");
        return data ? JSON.parse(data) : null;
    } catch (e) {
        return null;
    }
}

function simpanSesi(dataPengguna) {
    localStorage.setItem("sesi_portal_karier", JSON.stringify(dataPengguna));
}

function hapusSesi() {
    localStorage.removeItem("sesi_portal_karier");
}

function tanganiSesiKadaluarsa(hasil) {
    if (hasil && hasil.kode_error === "SESI_TIDAK_VALID") {
        hapusSesi();
        alert("Akun tidak valid atau sesi berakhir. Silakan masuk kembali.");
        window.location.href = "masuk.html";
        return true;
    }
    return false;
}

function perbaruiNavigasi() {
    const navMenu = document.querySelector(".nav-menu");
    if (!navMenu) return;

    const sesi = ambilSesi();
    if (!sesi) return;

    navMenu.innerHTML = `
        <a href="index.html">Lowongan</a>
        <a href="dasbor.html">Dasbor</a>
        <span class="info-user-nav">${amankanTeks(sesi.nama)} (${amankanTeks(sesi.peran)})</span>
        <button type="button" id="tombol-keluar" class="tombol-keluar">Keluar</button>
    `;

    const tombolKeluar = document.getElementById("tombol-keluar");
    tombolKeluar.addEventListener("click", function () {
        hapusSesi();
        window.location.href = "index.html";
    });
}

// ==========================================================
// 2. HALAMAN UTAMA (index.html) - DAFTAR, CARI, & CEK STATUS
// ==========================================================
async function muatDaftarLowongan(kataKunci = "", tipe = "") {
    const wadahLowongan = document.getElementById("daftar-lowongan");
    const statusMuat = document.getElementById("status-muat");
    if (!wadahLowongan) return;

    statusMuat.textContent = "Mencari lowongan...";

    const params = new URLSearchParams();
    if (kataKunci.trim() !== "") params.append("cari", kataKunci.trim());
    if (tipe !== "") params.append("tipe", tipe);

    const queryString = params.toString();
    const urlTujuan = queryString
        ? "/cgi-bin/lowongan.sh?" + queryString
        : "/cgi-bin/lowongan.sh";

    try {
        const respon = await fetch(urlTujuan);
        if (!respon.ok) throw new Error("Server mengembalikan status " + respon.status);

        const hasil = await respon.json();
        if (hasil.status !== "sukses") {
            statusMuat.textContent = "Gagal memuat data: " + (hasil.pesan || "Terjadi kesalahan");
            return;
        }

        const daftar = hasil.data;
        wadahLowongan.innerHTML = "";

        if (daftar.length === 0) {
            statusMuat.textContent = "Tidak ada lowongan yang cocok dengan pencarian Anda.";
            return;
        }

        statusMuat.textContent = "Menampilkan " + daftar.length + " lowongan aktif.";

        daftar.forEach(function (item) {
            const kelasBadge = item.tipe === "Magang" ? "badge-magang" : "badge-karier";
            const kartuHTML = `
                <article class="kartu">
                    <span class="badge ${kelasBadge}">${amankanTeks(item.tipe)}</span>
                    <h2>${amankanTeks(item.judul)}</h2>
                    <p class="perusahaan">${amankanTeks(item.perusahaan)}</p>
                    <p class="meta">Lokasi: ${amankanTeks(item.lokasi)}</p>
                    <p class="meta">Kompensasi: ${amankanTeks(item.gaji)}</p>
                    <a href="detail.html?id=${encodeURIComponent(item.id)}" class="tombol-detail">
                        Lihat Detail & Lamar
                    </a>
                </article>
            `;
            wadahLowongan.insertAdjacentHTML("beforeend", kartuHTML);
        });
    } catch (error) {
        statusMuat.textContent = "Tidak dapat terhubung ke backend Bash: " + error.message;
    }
}

function inisialisasiCekStatus() {
    const formCek = document.getElementById("form-cek-status");
    const inputCek = document.getElementById("input-cek-status");
    const wadahHasil = document.getElementById("hasil-cek-status");
    if (!formCek) return;

    formCek.addEventListener("submit", async function (event) {
        event.preventDefault();
        const nilai = inputCek.value.trim();
        if (!nilai) return;

        wadahHasil.innerHTML = '<p class="pesan-info">Mencari riwayat lamaran...</p>';

        const parameter = nilai.includes("@")
            ? "email=" + encodeURIComponent(nilai)
            : "kode=" + encodeURIComponent(nilai);

        try {
            const respon = await fetch("/cgi-bin/lamaran.sh?" + parameter);
            const hasil = await respon.json();

            if (hasil.status !== "sukses") {
                wadahHasil.innerHTML = `<div class="kotak-pesan pesan-error">${amankanTeks(hasil.pesan)}</div>`;
                return;
            }

            if (hasil.data.length === 0) {
                wadahHasil.innerHTML = '<p class="pesan-info">Belum ada data lamaran yang cocok dengan email atau kode tersebut.</p>';
                return;
            }

            let htmlDaftar = '<div class="daftar-status">';
            hasil.data.forEach(function (item) {
                let kelasStatus = "badge-menunggu";
                if (item.status === "Diterima") kelasStatus = "badge-diterima";
                if (item.status === "Ditolak") kelasStatus = "badge-ditolak";

                htmlDaftar += `
                    <div class="item-status">
                        <div>
                            <strong>${amankanTeks(item.judul_lowongan)}</strong> — ${amankanTeks(item.perusahaan)}
                            <p class="meta">Kode: ${amankanTeks(item.id)} | Pelamar: ${amankanTeks(item.nama_pelamar)} | Dikirim: ${amankanTeks(item.tanggal)}</p>
                        </div>
                        <span class="badge ${kelasStatus}">${amankanTeks(item.status)}</span>
                    </div>
                `;
            });
            htmlDaftar += "</div>";

            wadahHasil.innerHTML = htmlDaftar;
        } catch (error) {
            wadahHasil.innerHTML = `<div class="kotak-pesan pesan-error">Gagal mengecek status: ${amankanTeks(error.message)}</div>`;
        }
    });
}

// ==========================================================
// 3. HALAMAN DETAIL (detail.html) - DETAIL & FORM LAMAR TANPA LOGIN
// ==========================================================
async function muatDetailLowongan() {
    const wadahDetail = document.getElementById("wadah-detail");
    if (!wadahDetail) return;

    const params = new URLSearchParams(window.location.search);
    const idLowongan = params.get("id");

    if (!idLowongan) {
        wadahDetail.innerHTML = '<p class="pesan-info">ID lowongan tidak ditemukan pada URL.</p>';
        return;
    }

    try {
        const respon = await fetch("/cgi-bin/lowongan.sh?id=" + encodeURIComponent(idLowongan));
        const hasil = await respon.json();

        if (hasil.status !== "sukses") {
            wadahDetail.innerHTML = `<p class="pesan-info">${amankanTeks(hasil.pesan)}</p>`;
            return;
        }

        const item = hasil.data;
        const kelasBadge = item.tipe === "Magang" ? "badge-magang" : "badge-karier";
        const sesi = ambilSesi();

        let blokLamar = `
            <div class="bagian-form-lamar">
                <h3>Formulir Lamaran (Tanpa Login)</h3>
                <div id="pesan-lamar" class="kotak-pesan tersembunyi"></div>
                <form id="form-lamar" class="form-lamar">
                    <div class="baris-form">
                        <div class="grup-input">
                            <label for="lamar-nama">Nama Lengkap</label>
                            <input type="text" id="lamar-nama" required placeholder="Contoh: Rina Wijaya">
                        </div>
                        <div class="grup-input">
                            <label for="lamar-email">Alamat Email Aktif</label>
                            <input type="email" id="lamar-email" required placeholder="rina@email.com">
                        </div>
                    </div>
                    <div class="baris-form">
                        <div class="grup-input">
                            <label for="lamar-telepon">Nomor HP / WhatsApp</label>
                            <input type="text" id="lamar-telepon" required placeholder="081234567890">
                        </div>
                        <div class="grup-input">
                            <label for="lamar-cv">Link CV / Portofolio (Opsional)</label>
                            <input type="url" id="lamar-cv" placeholder="https://drive.google.com/...">
                        </div>
                    </div>
                    <div class="grup-input">
                        <label for="lamar-pesan">Catatan Singkat / Pengalaman (Opsional)</label>
                        <textarea id="lamar-pesan" placeholder="Ceritakan secara singkat keahlian atau motivasi Anda..."></textarea>
                    </div>
                    <div>
                        <button type="submit" id="tombol-kirim-lamaran" class="tombol-utama">Kirim Lamaran</button>
                    </div>
                </form>
            </div>
            
        `;

        if (sesi && (sesi.peran === "perusahaan" || sesi.peran === "admin")) {
            blokLamar = `
                <div class="catatan-lamar">
                    <p>Anda sedang masuk sebagai <strong>${amankanTeks(sesi.peran)}</strong>. Formulir kirim lamaran hanya ditampilkan untuk pengunjung/pelamar (keluar akun terlebih dahulu jika ingin mencoba melamar).</p>
                </div>
            `;
        }

        wadahDetail.innerHTML = `
            <span class="badge ${kelasBadge}">${amankanTeks(item.tipe)}</span>
            <h1>${amankanTeks(item.judul)}</h1>
            <p class="perusahaan">${amankanTeks(item.perusahaan)}</p>

            <div class="info-ringkas">
                <span><strong>Kode:</strong> ${amankanTeks(item.id)}</span>
                <span><strong>Lokasi:</strong> ${amankanTeks(item.lokasi)}</span>
                <span><strong>Kompensasi:</strong> ${amankanTeks(item.gaji)}</span>
            </div>

            <h3>Deskripsi Pekerjaan</h3>
            <p class="deskripsi-lowongan">${amankanTeks(item.deskripsi)}</p>

            ${blokLamar}
        `;

        const formLamar = document.getElementById("form-lamar");
        if (formLamar) {
            aktifkanFormLamar(formLamar, item.id);
        }
    } catch (error) {
        wadahDetail.innerHTML = `<p class="pesan-info">Gagal memuat detail: ${amankanTeks(error.message)}</p>`;
    }
}

function aktifkanFormLamar(formLamar, idLowongan) {
    const pesanLamar = document.getElementById("pesan-lamar");
    const tombolKirim = document.getElementById("tombol-kirim-lamaran");

    formLamar.addEventListener("submit", async function (event) {
        event.preventDefault();
        pesanLamar.className = "kotak-pesan tersembunyi";
        tombolKirim.disabled = true;
        tombolKirim.textContent = "Mengirim...";

        const payload = {
            aksi: "kirim",
            id_lowongan: idLowongan,
            nama_pelamar: document.getElementById("lamar-nama").value.trim(),
            email: document.getElementById("lamar-email").value.trim(),
            telepon: document.getElementById("lamar-telepon").value.trim(),
            link_cv: document.getElementById("lamar-cv").value.trim(),
            pesan: document.getElementById("lamar-pesan").value.trim()
        };

        try {
            const respon = await fetch("/cgi-bin/lamaran.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload)
            });

            const hasil = await respon.json();
            if (hasil.status !== "sukses") {
                pesanLamar.textContent = hasil.pesan || "Gagal mengirim lamaran";
                pesanLamar.className = "kotak-pesan pesan-error";
            } else {
                window.location.href = "index.html";
            }
        } catch (error) {
            pesanLamar.textContent = "Gagal terhubung ke server: " + error.message;
            pesanLamar.className = "kotak-pesan pesan-error";
        } finally {
            tombolKirim.disabled = false;
            tombolKirim.textContent = "Kirim Lamaran";
        }
    });
}

// ==========================================================
// 4. HALAMAN MASUK & DAFTAR (masuk.html - Perusahaan & Admin)
// ==========================================================
function inisialisasiHalamanMasuk() {
    const formMasuk = document.getElementById("form-masuk");
    const formDaftar = document.getElementById("form-daftar");
    if (!formMasuk || !formDaftar) return;

    const tabMasuk = document.getElementById("tab-masuk");
    const tabDaftar = document.getElementById("tab-daftar");
    const pesanAuth = document.getElementById("pesan-auth");

    function tampilkanPesan(teks, jenis) {
        pesanAuth.textContent = teks;
        pesanAuth.className = "kotak-pesan " + (jenis === "sukses" ? "pesan-sukses" : "pesan-error");
    }

    function sembunyikanPesan() {
        pesanAuth.className = "kotak-pesan tersembunyi";
    }

    tabMasuk.addEventListener("click", function () {
        tabMasuk.classList.add("aktif");
        tabDaftar.classList.remove("aktif");
        formMasuk.classList.remove("tersembunyi");
        formDaftar.classList.add("tersembunyi");
        sembunyikanPesan();
    });

    tabDaftar.addEventListener("click", function () {
        tabDaftar.classList.add("aktif");
        tabMasuk.classList.remove("aktif");
        formDaftar.classList.remove("tersembunyi");
        formMasuk.classList.add("tersembunyi");
        sembunyikanPesan();
    });

    formMasuk.addEventListener("submit", async function (event) {
        event.preventDefault();
        sembunyikanPesan();

        const payload = {
            aksi: "masuk",
            email: document.getElementById("masuk-email").value.trim(),
            password: document.getElementById("masuk-password").value
        };

        try {
            const respon = await fetch("/cgi-bin/autentikasi.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload)
            });

            const hasil = await respon.json();
            if (hasil.status !== "sukses") {
                tampilkanPesan(hasil.pesan || "Gagal masuk", "error");
                return;
            }

            simpanSesi(hasil.data);
            tampilkanPesan("Berhasil masuk! Mengalihkan ke dasbor...", "sukses");

            setTimeout(function () {
                window.location.href = "dasbor.html";
            }, 700);
        } catch (error) {
            tampilkanPesan("Gagal terhubung ke server: " + error.message, "error");
        }
    });

    formDaftar.addEventListener("submit", async function (event) {
        event.preventDefault();
        sembunyikanPesan();

        const elemenPeran = document.getElementById("daftar-peran");
        const peran = elemenPeran ? elemenPeran.value : "perusahaan";

        const payload = {
            aksi: "daftar",
            peran: peran,
            nama: document.getElementById("daftar-nama").value.trim(),
            email: document.getElementById("daftar-email").value.trim(),
            password: document.getElementById("daftar-password").value
        };

        try {
            const respon = await fetch("/cgi-bin/autentikasi.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload)
            });

            const hasil = await respon.json();
            if (hasil.status !== "sukses") {
                tampilkanPesan(hasil.pesan || "Gagal mendaftar", "error");
                return;
            }

            formDaftar.reset();
            tabMasuk.click();
            tampilkanPesan(hasil.pesan, "sukses");
        } catch (error) {
            tampilkanPesan("Gagal terhubung ke server: " + error.message, "error");
        }
    });
}

// ==========================================================
// 5. HALAMAN DASBOR (dasbor.html - Perusahaan & Admin)
// ==========================================================
function inisialisasiDasbor() {
    const tabelLowongan = document.getElementById("tabel-lowongan-dasbor");
    const tabelPelamar = document.getElementById("tabel-pelamar-dasbor");
    if (!tabelLowongan || !tabelPelamar) return;

    const sesi = ambilSesi();
    if (!sesi || !sesi.email || (sesi.peran !== "perusahaan" && sesi.peran !== "admin")) {
        window.location.href = "masuk.html";
        return;
    }

    // Tampilkan informasi profil di header dasbor
    const judulDasbor = document.getElementById("judul-dasbor");
    const subjudulDasbor = document.getElementById("subjudul-dasbor");
    const badgePeran = document.getElementById("badge-peran-dasbor");
    const grupPerusahaan = document.getElementById("grup-input-perusahaan");

    judulDasbor.textContent = "Halo, " + sesi.nama;
    subjudulDasbor.textContent = sesi.peran === "admin"
        ? "Mode Admin — Anda dapat mengelola seluruh lowongan dan pelamar."
        : "Kelola lowongan perusahaan Anda dan tinjau pelamar yang masuk.";
    badgePeran.textContent = sesi.peran === "admin" ? "Admin" : "Perusahaan";

    if (sesi.peran === "admin" && grupPerusahaan) {
        grupPerusahaan.classList.remove("tersembunyi");
    }

    // Navigasi Tab Dasbor
    const tabLowongan = document.getElementById("tab-dasbor-lowongan");
    const tabPelamar = document.getElementById("tab-dasbor-pelamar");
    const panelLowongan = document.getElementById("panel-dasbor-lowongan");
    const panelPelamar = document.getElementById("panel-dasbor-pelamar");

    tabLowongan.addEventListener("click", function () {
        tabLowongan.classList.add("aktif");
        tabPelamar.classList.remove("aktif");
        panelLowongan.classList.remove("tersembunyi");
        panelPelamar.classList.add("tersembunyi");
    });

    tabPelamar.addEventListener("click", function () {
        tabPelamar.classList.add("aktif");
        tabLowongan.classList.remove("aktif");
        panelPelamar.classList.remove("tersembunyi");
        panelLowongan.classList.add("tersembunyi");
    });

    const pesanLowongan = document.getElementById("pesan-dasbor-lowongan");
    const pesanPelamar = document.getElementById("pesan-dasbor-pelamar");

    function tampilkanPesanDasbor(elemen, teks, jenis) {
        elemen.textContent = teks;
        elemen.className = "kotak-pesan " + (jenis === "sukses" ? "pesan-sukses" : "pesan-error");
    }

    async function muatLowonganDasbor() {
        try {
            const respon = await fetch("/cgi-bin/lowongan.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ aksi: "daftar_dasbor", email_pengguna: sesi.email })
            });
            const hasil = await respon.json();
            if (tanganiSesiKadaluarsa(hasil)) return;

            if (hasil.status !== "sukses") {
                tabelLowongan.innerHTML = `<tr><td colspan="5" class="teks-tengah meta">${amankanTeks(hasil.pesan)}</td></tr>`;
                return;
            }

            const daftar = hasil.data || [];
            document.getElementById("stat-total-lowongan").textContent = daftar.length;
            document.getElementById("stat-lowongan-aktif").textContent = daftar.filter(function (x) {
                return x.status === "aktif";
            }).length;

            if (daftar.length === 0) {
                tabelLowongan.innerHTML = '<tr><td colspan="5" class="teks-tengah meta">Belum ada lowongan. Tambahkan lowongan pertama Anda di atas.</td></tr>';
                return;
            }

            tabelLowongan.innerHTML = daftar.map(function (item) {
                const aktif = item.status === "aktif";
                const kelasTipe = item.tipe === "Magang" ? "badge-magang" : "badge-karier";
                const kelasStatus = aktif ? "badge-aktif" : "badge-tutup";
                const teksTombolStatus = aktif ? "Tutup" : "Aktifkan";
                const statusTujuan = aktif ? "tutup" : "aktif";

                return `
                    <tr>
                        <td>
                            <strong>${amankanTeks(item.judul)}</strong>
                            <div class="meta">${amankanTeks(item.perusahaan)} • ${amankanTeks(item.gaji)}</div>
                        </td>
                        <td><span class="badge ${kelasTipe}">${amankanTeks(item.tipe)}</span></td>
                        <td>${amankanTeks(item.lokasi)}</td>
                        <td><span class="badge ${kelasStatus}">${amankanTeks(item.status)}</span></td>
                        <td>
                            <div class="grup-aksi">
                                <button type="button" class="tombol-kecil tombol-sekunder aksi-status-lowongan"
                                    data-id="${amankanTeks(item.id)}" data-status="${statusTujuan}">
                                    ${teksTombolStatus}
                                </button>
                                <button type="button" class="tombol-kecil tombol-bahaya aksi-hapus-lowongan"
                                    data-id="${amankanTeks(item.id)}">
                                    Hapus
                                </button>
                            </div>
                        </td>
                    </tr>
                `;
            }).join("");
        } catch (error) {
            tabelLowongan.innerHTML = `<tr><td colspan="5" class="teks-tengah meta">Gagal memuat lowongan: ${amankanTeks(error.message)}</td></tr>`;
        }
    }

    async function muatPelamarDasbor() {
        try {
            const respon = await fetch("/cgi-bin/lamaran.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ aksi: "daftar_dasbor", email_pengguna: sesi.email })
            });
            const hasil = await respon.json();
            if (tanganiSesiKadaluarsa(hasil)) return;

            if (hasil.status !== "sukses") {
                tabelPelamar.innerHTML = `<tr><td colspan="5" class="teks-tengah meta">${amankanTeks(hasil.pesan)}</td></tr>`;
                return;
            }

            const daftar = hasil.data || [];
            document.getElementById("stat-total-pelamar").textContent = daftar.length;
            document.getElementById("stat-menunggu").textContent = daftar.filter(function (x) {
                return x.status === "Menunggu";
            }).length;

            if (daftar.length === 0) {
                tabelPelamar.innerHTML = '<tr><td colspan="5" class="teks-tengah meta">Belum ada pelamar yang masuk.</td></tr>';
                return;
            }

            tabelPelamar.innerHTML = daftar.map(function (item) {
                let kelasStatus = "badge-menunggu";
                if (item.status === "Diterima") kelasStatus = "badge-diterima";
                if (item.status === "Ditolak") kelasStatus = "badge-ditolak";

                const linkAman = /^https?:\/\//i.test(item.link_cv || "") ? item.link_cv : "#";

                return `
                    <tr>
                        <td>
                            <strong>${amankanTeks(item.nama_pelamar)}</strong>
                            <div class="meta">${amankanTeks(item.email)}</div>
                            <div class="meta">HP: ${amankanTeks(item.telepon)}</div>
                        </td>
                        <td>
                            <strong>${amankanTeks(item.judul_lowongan)}</strong>
                            <div class="meta">${amankanTeks(item.perusahaan)}</div>
                            <div class="meta">${amankanTeks(item.tanggal)} • ${amankanTeks(item.id)}</div>
                        </td>
                        <td>
                            <a href="${amankanTeks(linkAman)}" target="_blank" rel="noopener noreferrer">Buka CV / Portofolio</a>
                            ${item.pesan ? `<p class="catatan-pelamar">${amankanTeks(item.pesan)}</p>` : ""}
                        </td>
                        <td><span class="badge ${kelasStatus}">${amankanTeks(item.status)}</span></td>
                        <td>
                            <div class="grup-aksi">
                                <button type="button" class="tombol-kecil tombol-sukses aksi-status-pelamar"
                                    data-id="${amankanTeks(item.id)}" data-status="Diterima">Terima</button>
                                <button type="button" class="tombol-kecil tombol-bahaya aksi-status-pelamar"
                                    data-id="${amankanTeks(item.id)}" data-status="Ditolak">Tolak</button>
                                <button type="button" class="tombol-kecil tombol-sekunder aksi-status-pelamar"
                                    data-id="${amankanTeks(item.id)}" data-status="Menunggu">Reset</button>
                            </div>
                        </td>
                    </tr>
                `;
            }).join("");
        } catch (error) {
            tabelPelamar.innerHTML = `<tr><td colspan="5" class="teks-tengah meta">Gagal memuat pelamar: ${amankanTeks(error.message)}</td></tr>`;
        }
    }

    // Submit form tambah lowongan
    const formTambah = document.getElementById("form-tambah-lowongan");
    const tombolSimpan = document.getElementById("tombol-simpan-lowongan");

    formTambah.addEventListener("submit", async function (event) {
        event.preventDefault();
        pesanLowongan.className = "kotak-pesan tersembunyi";
        tombolSimpan.disabled = true;
        tombolSimpan.textContent = "Menyimpan...";

        const payload = {
            aksi: "tambah",
            email_pengguna: sesi.email,
            judul: document.getElementById("lwg-judul").value.trim(),
            tipe: document.getElementById("lwg-tipe").value,
            lokasi: document.getElementById("lwg-lokasi").value.trim(),
            gaji: document.getElementById("lwg-gaji").value.trim(),
            perusahaan: document.getElementById("lwg-perusahaan").value.trim(),
            deskripsi: document.getElementById("lwg-deskripsi").value.trim()
        };

        try {
            const respon = await fetch("/cgi-bin/lowongan.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify(payload)
            });
            const hasil = await respon.json();
            if (tanganiSesiKadaluarsa(hasil)) return;

            if (hasil.status !== "sukses") {
                tampilkanPesanDasbor(pesanLowongan, hasil.pesan || "Gagal menambah lowongan", "error");
            } else {
                tampilkanPesanDasbor(pesanLowongan, hasil.pesan, "sukses");
                formTambah.reset();
                muatLowonganDasbor();
            }
        } catch (error) {
            tampilkanPesanDasbor(pesanLowongan, "Gagal terhubung ke server: " + error.message, "error");
        } finally {
            tombolSimpan.disabled = false;
            tombolSimpan.textContent = "Publikasikan Lowongan";
        }
    });

    // Event tombol Tutup/Aktifkan dan Hapus lowongan
    tabelLowongan.addEventListener("click", async function (event) {
        const tombolStatus = event.target.closest(".aksi-status-lowongan");
        const tombolHapus = event.target.closest(".aksi-hapus-lowongan");

        if (tombolStatus) {
            const idLowongan = tombolStatus.dataset.id;
            const statusBaru = tombolStatus.dataset.status;

            try {
                const respon = await fetch("/cgi-bin/lowongan.sh", {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    body: JSON.stringify({
                        aksi: "ubah_status",
                        email_pengguna: sesi.email,
                        id_lowongan: idLowongan,
                        status: statusBaru
                    })
                });
                const hasil = await respon.json();
                if (tanganiSesiKadaluarsa(hasil)) return;

                tampilkanPesanDasbor(pesanLowongan, hasil.pesan, hasil.status === "sukses" ? "sukses" : "error");
                if (hasil.status === "sukses") muatLowonganDasbor();
            } catch (error) {
                tampilkanPesanDasbor(pesanLowongan, "Error: " + error.message, "error");
            }
        }

        if (tombolHapus) {
            const idLowongan = tombolHapus.dataset.id;
            if (!confirm("Yakin ingin menghapus lowongan ini secara permanen?")) return;

            try {
                const respon = await fetch("/cgi-bin/lowongan.sh", {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    body: JSON.stringify({
                        aksi: "hapus",
                        email_pengguna: sesi.email,
                        id_lowongan: idLowongan
                    })
                });
                const hasil = await respon.json();
                if (tanganiSesiKadaluarsa(hasil)) return;

                tampilkanPesanDasbor(pesanLowongan, hasil.pesan, hasil.status === "sukses" ? "sukses" : "error");
                if (hasil.status === "sukses") muatLowonganDasbor();
            } catch (error) {
                tampilkanPesanDasbor(pesanLowongan, "Error: " + error.message, "error");
            }
        }
    });

    // Event tombol Terima / Tolak / Reset pelamar
    tabelPelamar.addEventListener("click", async function (event) {
        const tombol = event.target.closest(".aksi-status-pelamar");
        if (!tombol) return;

        const idLamaran = tombol.dataset.id;
        const statusBaru = tombol.dataset.status;

        try {
            const respon = await fetch("/cgi-bin/lamaran.sh", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({
                    aksi: "ubah_status",
                    email_pengguna: sesi.email,
                    id_lamaran: idLamaran,
                    status: statusBaru
                })
            });
            const hasil = await respon.json();
            if (tanganiSesiKadaluarsa(hasil)) return;

            tampilkanPesanDasbor(pesanPelamar, hasil.pesan, hasil.status === "sukses" ? "sukses" : "error");
            if (hasil.status === "sukses") muatPelamarDasbor();
        } catch (error) {
            tampilkanPesanDasbor(pesanPelamar, "Error: " + error.message, "error");
        }
    });

    muatLowonganDasbor();
    muatPelamarDasbor();
}

// ==========================================================
// 6. INISIALISASI OTOMATIS SAAT HALAMAN DIMUAT
// ==========================================================
document.addEventListener("DOMContentLoaded", function () {
    perbaruiNavigasi();

    const formCari = document.getElementById("form-cari");
    const inputCari = document.getElementById("input-cari");
    const filterTipe = document.getElementById("filter-tipe");

    if (formCari) {
        muatDaftarLowongan();
        inisialisasiCekStatus();

        formCari.addEventListener("submit", function (event) {
            event.preventDefault();
            muatDaftarLowongan(inputCari.value, filterTipe.value);
        });

        filterTipe.addEventListener("change", function () {
            muatDaftarLowongan(inputCari.value, filterTipe.value);
        });
    }

    muatDetailLowongan();
    inisialisasiHalamanMasuk();
    inisialisasiDasbor();
});