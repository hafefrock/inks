# Port Android (eksperimen)

Fork ini mencoba menjalankan Inkscape di Android lewat backend Android GTK4
dan [Pixiewood](https://github.com/sp1ritCS/gtk-android-builder).
Ini proyek pribadi, bukan bagian dari Inkscape resmi. Sesuai `AI_POLICY.md`,
perubahan di sini tidak dikirim ke proyek Inkscape.

## Tahapan

1. **Uji jalur** - build APK contoh GTK4 (`gtk4-demo`) untuk memastikan alur
   build jalan dan HP bisa menjalankan aplikasi GTK4. *(selesai: arm64 dan
   armv7 32-bit berhasil di-build; versi armv7 terpasang dan jalan di Redmi A3)*
2. Compile dependensi Inkscape untuk Android.
3. Build Inkscape dan bungkus jadi APK.
4. Rapikan tampilan untuk layar sentuh.

## Cara kerja

- `.github/workflows/android.yml` berjalan setiap ada perubahan di `android/ci/`
  pada branch `android`. Salinannya ada di `android/workflow-android.yml`.
- Langkah build ada di `android/ci/build-gtk-demo.sh`.
- APK hasil build terbit di Releases dengan tag `android-terbaru`.
- Ringkasan log tersimpan di branch `android-logs`.

Syarat HP: Android 12 atau lebih baru.

Pixiewood resmi hanya membuat APK 64-bit (arm64, x86_64). Redmi A3 hanya bisa
menjalankan aplikasi 32-bit, jadi skrip build menambahkan arsitektur `armv7`
(armeabi-v7a, 32-bit) sendiri, plus satu tambalan untuk pixman (deteksi CPU).
Ini di luar yang didukung GTK resmi, jadi mungkin ada masalah khusus 32-bit.
Abaikan tulisan "HP 64-bit" di catatan rilis; nama file APK-nya yang benar.
