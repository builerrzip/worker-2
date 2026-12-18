#!/usr/bin/env bash
# Apk Builder - skrip build yang dipanggil oleh workflow GitHub Actions.
# Perintah: prepare | sdk | build | publish | clean
set -euo pipefail

CMD="${1:-build}"
ROOT="$(pwd)"
OUT="$ROOT/out"
WORK="$ROOT/.work"
APKB="$ROOT/.apkb"
TPL="$APKB/tpl"

log() { echo "[apkb] $*"; }
die() { echo "::error::$*"; exit 1; }

JOB_ID="${JOB_ID:-}"
[[ "$JOB_ID" =~ ^[a-z0-9-]{4,64}$ ]] || die "job id tidak valid"
JOBDIR="$ROOT/.jobs/jobs/$JOB_ID"
CFG="$JOBDIR/config.json"

cfg() { jq -r --arg k "$1" '.[$k] // empty' "$CFG"; }

BUILT_APKS=()

load_cfg() {
  [ -f "$CFG" ] || die "config job tidak ditemukan (jobs/$JOB_ID)"
  TYPE="$(cfg type)"
  ENGINE="$(cfg engine)"; [ -n "$ENGINE" ] || ENGINE=native
  MODE="$(cfg mode)"; [ -n "$MODE" ] || MODE=release
  APP_NAME="$(cfg appName)"; [ -n "$APP_NAME" ] || APP_NAME="Apk Builder App"
  PKG="$(cfg pkg)"; [ -n "$PKG" ] || PKG="com.apkbuilder.app"
  VNAME="$(cfg versionName)"; [ -n "$VNAME" ] || VNAME="1.0.0"
  VCODE="$(cfg versionCode)"; [ -n "$VCODE" ] || VCODE=1
  WM="$(cfg watermark)"; [ "$WM" = "true" ] || WM=false
  FULL="$(cfg fullscreen)"; [ "$FULL" = "true" ] || FULL=false
  ORIENT="$(cfg orientation)"; [ -n "$ORIENT" ] || ORIENT=auto
  URL="$(cfg url)"
  RENAME="$(cfg renameApp)"; [ "$RENAME" = "true" ] || RENAME=false

  case "$TYPE" in html|web|flutter|native) ;; *) die "type tidak dikenal: $TYPE" ;; esac
  case "$MODE" in release|debug) ;; *) die "mode tidak dikenal: $MODE" ;; esac
  case "$ENGINE" in native|flutter) ;; *) die "engine tidak dikenal: $ENGINE" ;; esac
  case "$ORIENT" in auto|portrait|landscape) ;; *) die "orientasi tidak dikenal: $ORIENT" ;; esac
  [[ "$PKG" =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$ ]] || die "package id tidak valid: $PKG"
  [[ "$VNAME" =~ ^[0-9A-Za-z._-]{1,20}$ ]] || die "version name tidak valid"
  [[ "$VCODE" =~ ^[0-9]{1,9}$ ]] || die "version code tidak valid"
  if [ "$TYPE" = web ]; then
    [[ "$URL" =~ ^https?://[^[:space:]]+$ ]] || die "URL tidak valid"
  fi

  SAFE="$(printf '%s' "$APP_NAME" | tr -cs 'A-Za-z0-9' '-' | sed 's/^-//;s/-$//')"
  [ -n "$SAFE" ] || SAFE=app
}

# ---------------------------------------------------------------- prepare
prepare() {
  local fl=false gr=false ver vf java fver gver agp
  case "$TYPE:$ENGINE" in html:flutter | web:flutter | flutter:*) fl=true ;; esac
  case "$TYPE:$ENGINE" in html:native | web:native | native:*) gr=true ;; esac

  # versi alat dibaca dari .apkb/versions.json berdasarkan input "ver"
  vf=".apkb/versions.json"
  ver="${APKB_VER:-v1}"
  [[ "$ver" =~ ^[A-Za-z0-9._-]{1,16}$ ]] || die "nama versi tidak valid"
  [ -f "$vf" ] || die "versions.json tidak ada. Pasang ulang workflow dari aplikasi."
  if ! jq -e --arg v "$ver" '.[$v] | type == "object"' "$vf" > /dev/null 2>&1; then
    log "versi $ver tidak ada di versions.json, memakai yang pertama"
    ver="$(jq -r 'keys_unsorted[0]' "$vf")"
  fi
  java="$(jq -r --arg v "$ver" '.[$v].java // "17"' "$vf")"
  fver="$(jq -r --arg v "$ver" '.[$v].flutter // "stable"' "$vf")"
  gver="$(jq -r --arg v "$ver" '.[$v].gradle // "8.9"' "$vf")"
  agp="$(jq -r --arg v "$ver" '.[$v].agp // "8.5.2"' "$vf")"
  [[ "$java" =~ ^[0-9]{2}$ ]] || die "versi Java tidak valid: $java"
  [[ "$fver" =~ ^(stable|[0-9]+\.[0-9]+\.[0-9]+)$ ]] || die "versi Flutter tidak valid: $fver"
  [[ "$gver" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || die "versi Gradle tidak valid: $gver"
  [[ "$agp" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "versi AGP tidak valid: $agp"
  [ "$fver" = stable ] && fver=""

  {
    echo "flutter=$fl"
    echo "gradle=$gr"
    echo "java=$java"
    echo "flutter_version=$fver"
    echo "gradle_version=$gver"
  } >> "${GITHUB_OUTPUT:-/dev/stdout}"
  echo "APKB_AGP=$agp" >> "${GITHUB_ENV:-/dev/null}"
  log "job=$JOB_ID ver=$ver type=$TYPE engine=$ENGINE mode=$MODE java=$java flutter=${fver:-stable} gradle=$gver agp=$agp"
}

# -------------------------------------------------------------------- sdk
sdk() {
  local root="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-/usr/local/lib/android/sdk}}"
  local sm="$root/cmdline-tools/latest/bin/sdkmanager"
  [ -x "$sm" ] || sm="$(command -v sdkmanager || true)"
  if [ -z "$sm" ]; then
    log "sdkmanager tidak ditemukan, memakai SDK bawaan runner"
    return 0
  fi
  set +o pipefail
  yes | "$sm" --licenses > /dev/null 2>&1 || true
  set -o pipefail
  "$sm" "platforms;android-34" "build-tools;34.0.0" > /dev/null 2>&1 || log "sdkmanager gagal, lanjut dengan SDK bawaan"
}

# ------------------------------------------------------------- izin aplikasi
# Hanya izin yang ada di daftar ini yang boleh masuk manifest (validasi ketat).
PERM_ALLOW=" ACCESS_NETWORK_STATE ACCESS_WIFI_STATE CHANGE_WIFI_STATE VIBRATE WAKE_LOCK RECEIVE_BOOT_COMPLETED FOREGROUND_SERVICE NFC BLUETOOTH BLUETOOTH_ADMIN MODIFY_AUDIO_SETTINGS REQUEST_INSTALL_PACKAGES USE_BIOMETRIC CAMERA RECORD_AUDIO ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION ACCESS_BACKGROUND_LOCATION READ_EXTERNAL_STORAGE WRITE_EXTERNAL_STORAGE READ_MEDIA_IMAGES READ_MEDIA_VIDEO READ_MEDIA_AUDIO POST_NOTIFICATIONS BLUETOOTH_CONNECT BLUETOOTH_SCAN NEARBY_WIFI_DEVICES READ_CONTACTS WRITE_CONTACTS READ_CALENDAR WRITE_CALENDAR READ_PHONE_STATE CALL_PHONE BODY_SENSORS ACTIVITY_RECOGNITION MANAGE_EXTERNAL_STORAGE "
PERMS=()

load_perms() {
  local p
  PERMS=()
  [ "$TYPE" = html ] || [ "$TYPE" = web ] || return 0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [[ "$p" =~ ^[A-Z_]+$ ]] || { log "izin diabaikan (format salah): $p"; continue; }
    [ "$p" = INTERNET ] && continue
    case "$PERM_ALLOW" in
      *" $p "*) ;;
      *) log "izin diabaikan (tidak ada di daftar): $p"; continue ;;
    esac
    case " ${PERMS[*]:-} " in *" $p "*) continue ;; esac
    PERMS+=("$p")
  done < <(jq -r '.permissions[]? | strings' "$CFG")
  log "izin tambahan: ${#PERMS[@]}"
}

perms_manifest() { # xml uses-permission untuk manifest
  local p
  for p in "${PERMS[@]:-}"; do
    [ -n "$p" ] || continue
    printf '    <uses-permission android:name="android.permission.%s" />\n' "$p"
  done
}

perms_dart() { # daftar string Dart
  local p out=""
  for p in "${PERMS[@]:-}"; do
    [ -n "$p" ] || continue
    out="$out'$p', "
  done
  printf '%s' "$out"
}

# ------------------------------------------------------------------ vars
make_vars() {
  load_perms
  local start_url orient_attr="unspecified"
  if [ "$TYPE" = web ]; then
    start_url="$URL"
  else
    start_url="https://appassets.androidplatform.net/assets/www/index.html"
  fi
  case "$ORIENT" in portrait) orient_attr=portrait ;; landscape) orient_attr=landscape ;; esac
  jq -n \
    --arg APP_NAME "$APP_NAME" \
    --arg PKG "$PKG" \
    --arg VNAME "$VNAME" \
    --arg VCODE "$VCODE" \
    --arg WM "$WM" \
    --arg FULL "$FULL" \
    --arg START_URL "$start_url" \
    --arg IS_ASSET "$([ "$TYPE" = html ] && echo true || echo false)" \
    --arg ORIENT "$ORIENT" \
    --arg ORIENT_ATTR "$orient_attr" \
    --arg AGP "${APKB_AGP:-8.5.2}" \
    --arg PERMISSIONS_RAW "$(perms_manifest)" \
    --arg PERMS_DART_RAW "$(perms_dart)" \
    '$ARGS.named' > "$WORK/vars.json"
}

copy_html_source() { # $1 = tujuan folder www
  local dest="$1" site_root idx
  mkdir -p "$dest"
  if [ -f "$JOBDIR/index.html" ]; then
    cp "$JOBDIR/index.html" "$dest/index.html"
  elif [ -f "$JOBDIR/source.zip" ]; then
    mkdir -p "$WORK/site"
    unzip -q -o "$JOBDIR/source.zip" -d "$WORK/site"
    site_root="$WORK/site"
    if [ ! -f "$site_root/index.html" ]; then
      idx="$(find "$site_root" -maxdepth 3 -name index.html -not -path '*/__MACOSX/*' | awk '{print length, $0}' | sort -n | head -n1 | cut -d' ' -f2-)"
      [ -n "$idx" ] || die "index.html tidak ditemukan di dalam zip"
      site_root="$(dirname "$idx")"
    fi
    cp -r "$site_root"/. "$dest/"
  else
    die "sumber HTML tidak ada di job"
  fi
  [ -f "$dest/index.html" ] || die "index.html tidak ada"
}

# --------------------------------------------------- native webview apk
build_webview() {
  local src="$WORK/webview"
  python3 "$APKB/render.py" "$TPL/webview" "$src" "$WORK/vars.json"
  if [ "$TYPE" = html ]; then
    copy_html_source "$src/app/src/main/assets/www"
  fi
  if [ -f "$JOBDIR/icon.png" ]; then
    rm -f "$src/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml"
    local d
    for d in mipmap-xxxhdpi mipmap-xxhdpi mipmap-xhdpi mipmap-hdpi mipmap-mdpi; do
      mkdir -p "$src/app/src/main/res/$d"
      cp "$JOBDIR/icon.png" "$src/app/src/main/res/$d/ic_launcher.png"
    done
  fi
  log "gradle assemble$MODE"
  (cd "$src" && gradle --no-daemon --console=plain "assemble${MODE^}")
  mapfile -t BUILT_APKS < <(find "$src/app/build/outputs/apk" -name '*.apk' | sort)
}

# -------------------------------------------- flutter webview (html/web)
build_flutter_webview() {
  local app="$WORK/flutter_app"
  mkdir -p "$WORK"
  (cd "$WORK" && flutter create --platforms=android --org app.apkb --project-name apkb_app --no-pub flutter_app > /dev/null)
  (cd "$app" && flutter pub add webview_flutter > /dev/null)
  (cd "$app" && flutter pub add permission_handler > /dev/null)
  python3 "$APKB/render.py" "$TPL/flutter" "$app" "$WORK/vars.json"
  if [ "$TYPE" = html ]; then
    copy_html_source "$app/assets/www"
  fi
  python3 "$APKB/patch_flutter.py" "$app" "$WORK/vars.json" 24
  log "flutter build apk --$MODE"
  (cd "$app" && flutter build apk "--$MODE" --build-name "$VNAME" --build-number "$VCODE")
  mapfile -t BUILT_APKS < <(find "$app/build/app/outputs/flutter-apk" -name '*.apk' | sort)
}

# nama dan ikon untuk project milik pengguna (Flutter dan Native)
apply_project_branding() {
  local root="$1" name=""
  [ "$RENAME" = true ] && name="$APP_NAME"
  if [ -n "$name" ] || [ -f "$JOBDIR/icon.png" ]; then
    python3 "$APKB/patch_project.py" "$root" "$JOBDIR" "$name" || log "patch nama/ikon gagal, lanjut tanpa perubahan"
  fi
}

# --------------------------------------------------- project flutter user
build_flutter_project() {
  [ -f "$JOBDIR/source.zip" ] || die "source.zip tidak ada"
  mkdir -p "$WORK/src"
  unzip -q -o "$JOBDIR/source.zip" -d "$WORK/src"
  local root
  root="$(find "$WORK/src" -maxdepth 3 -name pubspec.yaml -not -path '*/.*' -not -path '*/__MACOSX/*' -printf '%h\n' | awk '{print length, $0}' | sort -n | head -n1 | cut -d' ' -f2-)"
  [ -n "$root" ] || die "pubspec.yaml tidak ditemukan di dalam zip"
  log "project flutter di ${root#"$WORK"/}"
  (
    cd "$root"
    [ -d android ] || flutter create --platforms=android . > /dev/null
    apply_project_branding "$root"
    flutter pub get
    flutter build apk "--$MODE"
  )
  mapfile -t BUILT_APKS < <(find "$root/build/app/outputs" -name '*.apk' | sort)
}

# --------------------------------------------------- project native user
build_native_project() {
  [ -f "$JOBDIR/source.zip" ] || die "source.zip tidak ada"
  mkdir -p "$WORK/src"
  unzip -q -o "$JOBDIR/source.zip" -d "$WORK/src"
  local root
  root="$(find "$WORK/src" -maxdepth 3 \( -name settings.gradle -o -name settings.gradle.kts \) -not -path '*/__MACOSX/*' -printf '%h\n' | awk '{print length, $0}' | sort -n | head -n1 | cut -d' ' -f2-)"
  [ -n "$root" ] || die "settings.gradle tidak ditemukan di dalam zip"
  log "project native di ${root#"$WORK"/}"
  (
    cd "$root"
    apply_project_branding "$root"
    local g=gradle
    if [ -f ./gradlew ]; then
      chmod +x ./gradlew
      g=./gradlew
    fi
    "$g" --no-daemon --console=plain "assemble${MODE^}"
  )
  mapfile -t BUILT_APKS < <(find "$root" -path '*/build/outputs/apk/*' -name '*.apk' -not -name '*androidTest*' | sort)
}

# ------------------------------------------------------------- signing
prepare_keystore() {
  KS="$APKB/apkb.jks"
  KPASS="apkbuilder"
  KALIAS="apkb"
  if [ ! -s "$KS" ]; then
    KS="${RUNNER_TEMP:-/tmp}/apkb-$JOB_ID.jks"
    log "keystore tetap tidak ada, membuat keystore sementara"
    keytool -genkeypair -noprompt -keystore "$KS" -storepass "$KPASS" -keypass "$KPASS" \
      -alias "$KALIAS" -keyalg RSA -keysize 2048 -validity 36500 \
      -dname "CN=Apk Builder, O=Apk Builder, C=ID" > /dev/null 2>&1 || die "gagal membuat keystore"
  fi
}

sign_apk() { # $1 = apk masuk, $2 = apk keluar
  local in="$1" outp="$2" bt aligned
  bt="$(ls -d "${ANDROID_SDK_ROOT:-${ANDROID_HOME:-/usr/local/lib/android/sdk}}"/build-tools/* 2> /dev/null | sort -V | tail -n1 || true)"
  [ -n "$bt" ] || die "build-tools Android tidak ditemukan"
  aligned="$WORK/aligned-$(basename "$in")"
  "$bt/zipalign" -f -p 4 "$in" "$aligned"
  "$bt/apksigner" sign --ks "$KS" --ks-pass "pass:$KPASS" --key-pass "pass:$KPASS" \
    --ks-key-alias "$KALIAS" --out "$outp" "$aligned"
  "$bt/apksigner" verify "$outp" > /dev/null || die "verifikasi tanda tangan gagal"
}

finish() {
  [ "${#BUILT_APKS[@]}" -gt 0 ] || die "APK tidak ditemukan setelah build"
  prepare_keystore
  mkdir -p "$OUT"
  local i=0 apk name
  for apk in "${BUILT_APKS[@]}"; do
    i=$((i + 1))
    name="$SAFE-$MODE.apk"
    [ "$i" -gt 1 ] && name="$SAFE-$MODE-$i.apk"
    sign_apk "$apk" "$OUT/$name"
  done
  jq -n --arg name "$APP_NAME" --arg mode "$MODE" --arg type "$TYPE" --arg job "$JOB_ID" '$ARGS.named' > "$OUT/meta.json"
  ls -lh "$OUT"
}

build() {
  rm -rf "$WORK" "$OUT"
  mkdir -p "$WORK" "$OUT"
  make_vars
  case "$TYPE:$ENGINE" in
    html:native | web:native) build_webview ;;
    html:flutter | web:flutter) build_flutter_webview ;;
    flutter:*) build_flutter_project ;;
    native:*) build_native_project ;;
    *) die "kombinasi tidak didukung: $TYPE/$ENGINE" ;;
  esac
  finish
}

# ---------------------------------------------- sumber besar (release)
fetch() {
  local tag parts n
  tag="$(cfg sourceRelease)"
  if [ -z "$tag" ]; then
    log "sumber ada di branch job"
    return 0
  fi
  [[ "$tag" =~ ^src-[a-z0-9-]{4,64}$ ]] || die "tag sumber tidak valid"
  parts="$(cfg parts)"
  [[ "$parts" =~ ^[0-9]{1,4}$ ]] || die "jumlah bagian tidak valid"
  mkdir -p "$ROOT/.dl"
  gh release download "$tag" --repo "$GITHUB_REPOSITORY" --pattern 'source.zip.part*' --dir "$ROOT/.dl"
  n="$(find "$ROOT/.dl" -name 'source.zip.part*' | wc -l)"
  [ "$n" -eq "$parts" ] || die "bagian sumber tidak lengkap ($n dari $parts)"
  find "$ROOT/.dl" -name 'source.zip.part*' | sort | while read -r f; do
    cat "$f" >> "$JOBDIR/source.zip"
    rm -f "$f"
  done
  rm -rf "$ROOT/.dl"
  log "sumber tersusun: $(du -h "$JOBDIR/source.zip" | cut -f1)"
}

# ----------------------------------------------------- release + cleanup
publish() {
  local tag="build-$JOB_ID" title="APKB $JOB_ID"
  if [ -f "$OUT/meta.json" ]; then
    title="$(jq -r '.name + " (" + .mode + ")"' "$OUT/meta.json")"
  fi
  shopt -s nullglob
  local files=("$OUT"/*.apk "$OUT"/*.exe "$OUT"/*.AppImage "$OUT"/*.deb "$OUT"/*.dmg)
  [ "${#files[@]}" -gt 0 ] || die "tidak ada berkas hasil build untuk dirilis"
  gh release create "$tag" "${files[@]}" --repo "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" \
    --title "$title" --notes "Dibuat oleh Apk Builder. Job $JOB_ID" --prerelease
  # hapus sumber sementara kalau ada
  gh release delete "src-$JOB_ID" --repo "$GITHUB_REPOSITORY" --yes --cleanup-tag > /dev/null 2>&1 || true
  # salinan kedua di branch apkb-jobs supaya web bisa mengunduh tanpa terhalang CORS (maks 95 MB)
  local f
  for f in "${files[@]}"; do mirror_apk "$f" || echo "::warning::salinan $(basename "$f") untuk unduhan web dilewati"; done
}

# Menaruh APK di branch apkb-jobs pada apk/<job>.apk. API contents GitHub boleh dibaca dari browser,
# sedangkan alamat unduhan release dialihkan ke host lain dan sering ditolak browser.
mirror_apk() {
  local f="$1" size dir i
  size="$(stat -c %s "$f")"
  if [ "$size" -gt $((95 * 1024 * 1024)) ]; then echo "APK $((size / 1048576)) MB melewati batas 95 MB, hanya tersedia di release"; return 0; fi
  local auth; auth="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 -w0)"
  local url="https://github.com/$GITHUB_REPOSITORY.git"
  for i in 1 2 3 4 5; do
    dir="$(mktemp -d)"
    if git -c http.extraheader="$auth" clone --quiet --depth 1 --branch apkb-jobs "$url" "$dir" 2> /dev/null; then :; else
      git init --quiet "$dir" && git -C "$dir" checkout --quiet -b apkb-jobs && git -C "$dir" remote add origin "$url"
    fi
    mkdir -p "$dir/apk/$JOB_ID" && cp "$f" "$dir/apk/$JOB_ID/$(basename "$f")"
    git -C "$dir" add apk
    git -C "$dir" -c user.name="apk-builder" -c user.email="apk-builder@users.noreply.github.com" commit --quiet -m "apk $JOB_ID $(basename "$f")" || return 0
    if git -C "$dir" -c http.extraheader="$auth" push --quiet origin apkb-jobs 2> /dev/null; then rm -rf "$dir"; return 0; fi
    rm -rf "$dir"; sleep $((i * 3))
  done
  return 1
}

clean() {
  command -v gh > /dev/null || return 0
  prune_mirror
  local cutoff tag ts t
  cutoff="$(date -u -d '14 days ago' +%s)"
  gh release list --repo "$GITHUB_REPOSITORY" --limit 300 --json tagName,createdAt \
    -q '.[] | select(.tagName | startswith("build-") or startswith("src-")) | "\(.tagName) \(.createdAt)"' |
    while read -r tag ts; do
      t="$(date -u -d "$ts" +%s)"
      if [ "$t" -lt "$cutoff" ]; then
        gh release delete "$tag" --repo "$GITHUB_REPOSITORY" --yes --cleanup-tag || true
      fi
    done
}

# salinan APK di branch dibuang setelah 14 hari, sama seperti release
prune_mirror() {
  local auth dir f n=0 cutoff; cutoff="$(date -u -d '14 days ago' +%s)"
  auth="AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 -w0)"
  dir="$(mktemp -d)"
  git -c http.extraheader="$auth" clone --quiet --branch apkb-jobs "https://github.com/$GITHUB_REPOSITORY.git" "$dir" 2> /dev/null || return 0
  for f in "$dir"/apk/*.apk "$dir"/apk/*/*; do
    [ -f "$f" ] || continue
    local rel="${f#"$dir"/}"
    [ "$(git -C "$dir" log -1 --format=%ct -- "$rel")" -lt "$cutoff" ] && { git -C "$dir" rm --quiet "$rel"; n=$((n + 1)); }
  done
  if [ "$n" -gt 0 ]; then
    git -C "$dir" -c user.name="apk-builder" -c user.email="apk-builder@users.noreply.github.com" commit --quiet -m "prune apk" &&
      git -C "$dir" -c http.extraheader="$auth" push --quiet origin apkb-jobs 2> /dev/null || true
  fi
  rm -rf "$dir"
}

case "$CMD" in
  prepare) load_cfg; prepare ;;
  fetch) load_cfg; fetch ;;
  vars) load_cfg; mkdir -p "$WORK"; make_vars ;; # untuk pengujian
  sdk) sdk ;;
  build) load_cfg; build ;;
  publish) publish ;;
  clean) clean ;;
  *) die "perintah tidak dikenal: $CMD" ;;
esac
