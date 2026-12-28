#!/usr/bin/env bash
set -euo pipefail

sudo apt-get update
sudo apt-get install -y apktool zipalign unzip zip curl python3 python3-pip

APKSIGNER=$(find "$ANDROID_HOME/build-tools" -name apksigner | sort -V | tail -n1)
AAPT=$(find "$ANDROID_HOME/build-tools" -name aapt | sort -V | tail -n1)
AAPT2=$(find "$ANDROID_HOME/build-tools" -name aapt2 | sort -V | tail -n1)
sudo ln -sf "$AAPT" /usr/local/bin/aapt
sudo ln -sf "$AAPT2" /usr/local/bin/aapt2

curl -fL -o APKEditor.jar https://github.com/REAndroid/APKEditor/releases/download/V1.4.9/APKEditor-1.4.9.jar
pip install --force-reinstall https://github.com/TechnoIndian/RKPairip/archive/refs/heads/main.zip
RKPairip -C || true

printf '#!/bin/sh\nif [ "$1" = "list-installed" ]; then echo aapt2; fi\nexit 0\n' | sudo tee /usr/local/bin/pkg > /dev/null
sudo chmod +x /usr/local/bin/pkg
printf '#!/bin/sh\nexit 0\n' | sudo tee /usr/local/bin/termux-wake-lock > /dev/null
sudo chmod +x /usr/local/bin/termux-wake-lock

mkdir -p work
if [ ! -f work/source_file ]; then
  python3 scripts/download_xapk.py work/source_file
fi

if [ ! -f universal.apk ]; then
  cd work
  rm -rf extracted apks
  mkdir -p extracted apks
  unzip -o source_file -d extracted
  find extracted -name "*.apk" -exec cp -v {} apks/ \; 2>/dev/null || true
  if [ "$(ls apks/*.apk | wc -l)" -eq 1 ]; then
    cp apks/*.apk ../universal.apk
  else
    java -jar ../APKEditor.jar m -i apks/ -f -o ../universal.apk -extractNativeLibs true
  fi
  cd ..
fi

aapt dump badging universal.apk | grep -E 'package:|native-code:' || true
unzip -l universal.apk | grep -q 'lib/arm64-v8a/' || { echo "::error::No arm64-v8a"; exit 1; }

has_pairip_app() {
  local apk="$1"
  aapt dump xmltree "$apk" AndroidManifest.xml 2>/dev/null | grep -q "com.pairip.application.Application"
}

CHOSEN=""
if ! has_pairip_app universal.apk; then
  echo "PairIP Application class not found in manifest. Using universal.apk"
  CHOSEN="universal.apk"
else
  echo "PairIP detected. Trying RKPairip..."
  set +e
  RKPairip -i universal.apk -a
  cp work/source_file work/source_file.xapk
  RKPairip -i work/source_file.xapk -x
  set -e

  for f in $(find . work -maxdepth 3 -name "*.apk" 2>/dev/null); do
    case "$f" in
      ./universal.apk|./work/source_file.apk) continue ;;
    esac
    unzip -t "$f" >/dev/null 2>&1 || continue
    if ! has_pairip_app "$f"; then
      CHOSEN="$f"
      echo "Found patched APK: $CHOSEN"
      break
    fi
  done

  if [ -z "$CHOSEN" ]; then
    echo "Trying manual .super replacement..."
    rm -rf manual_patch && mkdir manual_patch
    cd manual_patch
    apktool d -f ../universal.apk -o decoded
    PAIRIP_SMALI=$(grep -rl "com/pairip/application/Application" decoded/smali* 2>/dev/null | head -n1 || true)
    if [ -n "$PAIRIP_SMALI" ]; then
      REAL_CLASS_PATH=$(grep -m1 '^\.super ' "$PAIRIP_SMALI" | awk '{print $2}')
      REAL_CLASS_NAME=$(echo "$REAL_CLASS_PATH" | sed 's/^L//; s/;$//; s/\//./g')
      echo "Real app class: $REAL_CLASS_NAME"
      sed -i "s/com\.pairip\.application\.Application/$REAL_CLASS_NAME/g" decoded/AndroidManifest.xml
      apktool b decoded -o ../universal_manual.apk
      curl -fL -o crc32_patcher.py https://raw.githubusercontent.com/SafaSafari/bypass_libpairipcore/main/crc32_patcher.py
      python3 crc32_patcher.py ../universal_manual.apk ../universal.apk || true
      cd ..
      if ! has_pairip_app universal_manual.apk; then
        CHOSEN="universal_manual.apk"
      fi
    else
      cd ..
    fi
  fi
fi

if [ -z "$CHOSEN" ]; then
  echo "::error::Failed to bypass PairIP"
  exit 1
fi

cp "$CHOSEN" patched_clean.apk
cp patched_clean.apk shrink.apk
zip -d shrink.apk "lib/armeabi-v7a/*" >/dev/null 2>&1 || true
zip -d shrink.apk "META-INF/*" >/dev/null 2>&1 || true
zipalign -p -f -v 4 shrink.apk aligned.apk

if [ ! -f "$KEYSTORE_FILE" ]; then
  keytool -genkey -v -keystore "$KEYSTORE_FILE" -storepass "$KEYSTORE_PASS" -alias "$KEY_ALIAS" -keypass "$KEY_PASS" -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi

"$APKSIGNER" sign --ks "$KEYSTORE_FILE" --ks-key-alias "$KEY_ALIAS" --ks-pass "pass:$KEYSTORE_PASS" --key-pass "pass:$KEY_PASS" --out "$OUTPUT_APK" aligned.apk
ls -lh "$OUTPUT_APK"
