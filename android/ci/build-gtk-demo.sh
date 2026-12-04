#!/usr/bin/env bash
# Tahap 1: membangun APK contoh GTK4 (gtk4-demo) untuk arm64 dengan Pixiewood.
# Meniru job "android:demo" di CI resmi GTK. Dijalankan di container debian:sid
# oleh .github/workflows/android.yml. Hasil: $W/apk/*.apk
set -euo pipefail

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
ARCH=aarch64
OUT_NAME=uji-gtk4-demo-arm64.apk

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

step "Selesai"
