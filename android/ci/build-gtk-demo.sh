#!/usr/bin/env bash
# Tahap 1: membangun APK contoh GTK4 (gtk4-demo) dengan Pixiewood.
# Meniru job "android:demo" di CI resmi GTK. Dijalankan di container debian:sid
# oleh .github/workflows/android.yml. Hasil: $W/apk/*.apk
#
# Redmi A3 hanya menjalankan aplikasi 32-bit, sedangkan Pixiewood resmi hanya
# mendukung aarch64 dan x86_64. Karena itu skrip ini menambahkan arsitektur
# "armv7" (armeabi-v7a, 32-bit) ke Pixiewood. Build arm64 sudah terbukti jalan.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"   # akar checkout repo ini
: "${W:=/build}"
: "${LOG:=$W/build.log}"
export ANDROID_HOME="${ANDROID_HOME:-/opt/android}"
export ANDROID_SDKVER="${ANDROID_SDKVER:-36.0.0}"
export LANG=C.UTF-8

# Versi dikunci supaya hasil build bisa diulang.
GTK_REF=462faf1f709f8b4381409f763ea9ffd432080ef2         # GNOME/gtk main
PIXIEWOOD_REF=de3719725a8f6e3efe0f28203e803e7ce1904902   # sp1ritCS/gtk-android-builder, branch android36
MINISTUDIO_REF=8c2901968b07245ad07c1b38270928a49a510765  # sp1ritCS/mini-studio
APPID=org.gtk.Demo4
ARCH="${ARCH:-armv7}"   # armv7 (32-bit) atau aarch64 (64-bit)
case "$ARCH" in
  armv7)   OUT_NAME=uji-gtk4-demo-armv7-32bit.apk ;;
  aarch64) OUT_NAME=uji-gtk4-demo-arm64.apk ;;
  *)       echo "ARCH tidak dikenal: $ARCH"; exit 1 ;;
esac

mkdir -p "$W"
exec > >(tee -a "$LOG") 2>&1

step() { echo; echo "=== $(date -u +%H:%M:%S) $* ==="; }

step "Pasang paket sistem"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  build-essential ca-certificates curl gir1.2-appstream git git-lfs glslc \
  gobject-introspection libglib2.0-bin libglib2.0-dev-bin libglib-perl \
  libglib-object-introspection-perl libipc-run-perl libjson-perl \
  libset-scalar-perl libxml2-utils libxml-libxml-perl libxml-libxslt-perl \
  meson ninja-build perl pkg-config python3 sassc sdkmanager sudo unzip xz-utils \
  > "$W/apt.log" 2>&1 || { tail -n 80 "$W/apt.log"; exit 1; }
echo "meson $(meson --version), java: $(java -version 2>&1 | head -n1)"

step "Ambil GTK, Pixiewood, mini-studio"
git config --global --add safe.directory '*'
fetch() { # fetch <url> <dir> <commit>
  rm -rf "$2"
  git init -q "$2"
  git -C "$2" remote add origin "$1"
  git -C "$2" fetch -q --depth 1 origin "$3"
  git -C "$2" checkout -q FETCH_HEAD
}
cd "$W"
fetch https://github.com/GNOME/gtk.git gtk "$GTK_REF"
fetch https://github.com/sp1ritCS/gtk-android-builder.git pixiewood "$PIXIEWOOD_REF"
fetch https://github.com/sp1ritCS/mini-studio.git mini-studio "$MINISTUDIO_REF"

step "Tambahkan arsitektur armv7 (32-bit) ke Pixiewood"
cat > "$W/pixiewood/prepare/arch/armv7.cross" <<'EOF'
[constants]
arch = 'armv7a'
abi = 'armeabi-v7a'
platform = 'androideabi'

[host_machine]
cpu_family = 'arm'
cpu = 'armv7a'
endian = 'little'
EOF
sed -i 's/Set::Scalar->new("aarch64", "x86_64")/Set::Scalar->new("aarch64", "x86_64", "armv7")/' "$W/pixiewood/pixiewood"
grep -n 'Set::Scalar->new("aarch64"' "$W/pixiewood/pixiewood"
grep -q '"armv7")' "$W/pixiewood/pixiewood" || { echo "Gagal menambahkan armv7 ke Pixiewood"; exit 1; }

step "Pasang perekam crash"
# Saat aplikasi dibuka setelah crash, CrashReporter menulis log ke folder Download.
GLUE="$W/gtk/gdk/android/glue/java/org/gtk/android"
cp "$REPO/android/java/CrashReporter.java" "$GLUE/"
sed -i 's/^\([[:space:]]*\)super\.onCreate();/&\n\1CrashReporter.collect(this);/' "$GLUE/RuntimeApplication.java"
grep -n -B1 'CrashReporter.collect' "$GLUE/RuntimeApplication.java" || { echo "Gagal memasang perekam crash"; exit 1; }

step "Pasang Android SDK dan NDK"
bash -x "$W/gtk/.gitlab-ci/android-sdk.sh" > "$W/sdk.log" 2>&1 || { tail -n 80 "$W/sdk.log"; exit 1; }
tail -n 20 "$W/sdk.log"
ls "$ANDROID_HOME" "$ANDROID_HOME/ndk" "$ANDROID_HOME/build-tools" "$ANDROID_HOME/platforms"

step "Atur manifest (hanya $ARCH)"
cd "$W/gtk"
M="build-aux/android/$APPID.xml"
sed -i "s#build://x86_64/#build://$ARCH/#" "$M"
sed -i "s#</configure-options>#</configure-options>\n    <architectures><arch>$ARCH</arch></architectures>#" "$M"
cat "$M"

PW="$W/pixiewood/pixiewood"

step "pixiewood prepare"
"$PW" -v prepare --release -s "$ANDROID_HOME" -a "$W/mini-studio" "$M"

if [ "$ARCH" = armv7 ]; then
  step "Tambalan khusus 32-bit"
  # pixman: di ARM 32-bit Android, deteksi NEON memakai <cpu-features.h> dari
  # pustaka cpufeatures NDK, yang tidak ikut di build ini. Arahkan ke jalur Linux biasa
  # (membaca /proc/self/auxv), yang juga berlaku di Android.
  found=0
  for f in subprojects/pixman-*/pixman/pixman-arm.c; do
    [ -f "$f" ] || continue
    found=1
    sed -i -E 's@^#elif[[:space:]]+defined[[:space:]]*\(?[[:space:]]*__ANDROID__.*$@#elif 0 /* tambalan: Android 32-bit pakai jalur linux (auxv) */@' "$f"
    if ! grep -q '^#elif 0 /\* tambalan' "$f"; then
      echo "Tambalan pixman gagal diterapkan di $f"
      grep -n -E '^#[[:space:]]*(if|elif|else|endif)|cpu-features' "$f"
      exit 1
    fi
    grep -n -E '^#elif 0|cpu-features' "$f"
  done
  [ "$found" = 1 ] || { echo "pixman-arm.c tidak ditemukan"; ls subprojects; exit 1; }
fi

step "pixiewood generate"
"$PW" -v generate

step "pixiewood build"
"$PW" -v build

step "Tanda tangani APK"
ls -la .pixiewood/android/app/build/outputs/apk/release/
IN=$(ls .pixiewood/android/app/build/outputs/apk/release/*.apk | head -n1)
mkdir -p "$W/apk"
# Kunci debug milik GTK, supaya tanda tangan sama di setiap build (bisa update tanpa uninstall).
"$ANDROID_HOME/build-tools/$ANDROID_SDKVER/apksigner" sign \
  --ks .gitlab-ci/debug.keystore --ks-pass pass:android \
  --in "$IN" --out "$W/apk/$OUT_NAME"
ls -la "$W/apk"

step "Simpan simbol (untuk membaca log crash)"
# Pustaka di APK sudah di-strip. Salinan dari folder build masih punya tabel
# simbol, jadi alamat di log crash bisa diterjemahkan ke nama fungsi.
if find ".pixiewood/bin-$ARCH" -name '*.so*' -type f -print0 \
     | tar --null -T - -cJf "$W/symbols-$ARCH.tar.xz" --transform 's#.*/##'; then
  ls -la "$W/symbols-$ARCH.tar.xz"
else
  echo "Peringatan: gagal menyimpan simbol (APK tetap jadi)"
  rm -f "$W/symbols-$ARCH.tar.xz"
fi

step "Selesai"
