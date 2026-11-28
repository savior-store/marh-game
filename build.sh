#!/bin/bash
# بناء APK لألعاب مرح — أدوات أصلية arm64 + d8.jar (جافا)
set -e

export JAVA_HOME=/root/workspace/android/jdk
export PATH="$JAVA_HOME/bin:$PATH"
BT=/root/workspace/android/sdk/build-tools/34.0.0
PLATFORM=/root/workspace/android/sdk/platforms/android-34
PROJ=/root/workspace/marh-game/apk
OUT=/root/workspace/marh-game/build
KS=/root/workspace/marh-game/keystore.jks
PW=marhgame2026

rm -rf "$OUT"; mkdir -p "$OUT/classes" "$OUT/dex" "$OUT/gen"

echo "[1/7] aapt (generate R + package resources)"
# aapt لا يدعم compiling منفصل، يدمج الكل بخطوة واحدة but needs assets dir
mkdir -p "$OUT/stage"
cp -r /root/workspace/marh-game/www/. "$OUT/stage/"
aapt package -f -m \
  -J "$OUT/gen" \
  -M "$PROJ/AndroidManifest.xml" \
  -S "$PROJ/res" \
  -I "$PLATFORM/android.jar"

echo "[2/7] javac"
mkdir -p "$OUT/classes" "$OUT/gen"
javac -nowarn -source 8 -target 8 \
  -bootclasspath "$PLATFORM/android.jar" \
  -classpath "$PLATFORM/android.jar" \
  -d "$OUT/classes" \
  $(find "$PROJ/src" "$OUT/gen" -name '*.java') 2>&1 | grep -vE 'bootstrap class path|^Note:' || true

echo "[3/7] d8 dex"
"$JAVA_HOME/bin/java" -cp "$BT/lib/d8.jar" com.android.tools.r8.D8 \
  --release --min-api 21 --lib "$PLATFORM/android.jar" \
  --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')

echo "[4/7] aapt package final"
aapt package -f \
  -M "$PROJ/AndroidManifest.xml" \
  -S "$PROJ/res" \
  -A /root/workspace/marh-game/www \
  -I "$PLATFORM/android.jar" \
  -F "$OUT/unsigned.apk"

echo "[5/7] inject classes.dex"
python3 - "$OUT" <<'PYEOF'
import sys, zipfile, shutil, os
out = sys.argv[1]
src = os.path.join(out, "unsigned.apk")
dst = os.path.join(out, "withdex.apk")
with zipfile.ZipFile(src) as zi, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zo:
    for it in zi.infolist():
        if it.filename == "classes.dex":
            continue
        zo.writestr(it, zi.read(it.filename))
    zo.write(os.path.join(out, "dex", "classes.dex"), "classes.dex")
shutil.move(dst, src)
print("dex injected")
PYEOF

echo "[6/7] zipalign"
cd "$OUT"
zipalign -f -p 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

echo "[7/7] sign"
if [ ! -f "$KS" ]; then
  keytool -genkeypair -v -keystore "$KS" -alias marh \
    -keyalg RSA -keysize 2048 -validity 10950 \
    -storepass "$PW" -keypass "$PW" \
    -dname "CN=Abu Hasan, O=Marh Games, C=SY" 2>&1 | tail -2
fi
apksigner sign --ks "$KS" --ks-pass pass:$PW --key-pass pass:$PW \
  --v1-signing-enabled true --v2-signing-enabled true \
  --out "$OUT/marh.apk" "$OUT/aligned.apk"

apksigner verify --print-certs "$OUT/marh.apk" | head -5
ls -lh "$OUT/marh.apk"
echo "DONE"
