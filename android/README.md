# Port Android (eksperimen)

Fork ini mencoba menjalankan Inkscape di Android lewat backend Android GTK4
dan [Pixiewood](https://github.com/sp1ritCS/gtk-android-builder).
Ini proyek pribadi, bukan bagian dari Inkscape resmi. Sesuai `AI_POLICY.md`,
perubahan di sini tidak dikirim ke proyek Inkscape.

## Tahapan

1. **Uji jalur** - build APK contoh GTK4 (`gtk4-demo`) untuk memastikan alur
   build jalan dan HP bisa menjalankan aplikasi GTK4. *(sedang berjalan)*
2. Compile dependensi Inkscape untuk Android.
3. Build Inkscape dan bungkus jadi APK.
4. Rapikan tampilan untuk layar sentuh.

## Cara kerja

- `.github/workflows/android.yml` berjalan setiap ada perubahan di `android/ci/`
  pada branch `android`. Salinannya ada di `android/workflow-android.yml`.
- Langkah build ada di `android/ci/build-gtk-demo.sh`.
- APK hasil build terbit di Releases dengan tag `android-terbaru`.
- Ringkasan log tersimpan di branch `android-logs`.

Syarat HP: Android 12 atau lebih baru, 64-bit (arm64).
