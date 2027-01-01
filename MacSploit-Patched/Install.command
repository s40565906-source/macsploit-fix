#!/bin/bash
# Install.command - one-shot installer for the patched MacSploit (Intel client)
#
# Double-click this file. If macOS blocks it: right-click > Open, or run
#     bash Install.command
# in Terminal.
#
# What it does (all automatic, idempotent - safe to run again):
#   0. ONE-MAC LICENSE + TAMPER SELF-DESTRUCT: the first time Install.command
#      runs, a token derived from that Mac's hardware UUID AND a seal
#      (sha256 of the locked Install.command) are baked into this very
#      script (the LICENSE_TOKEN line below) and appended to the end of the
#      bundled macsploit.dylib ("MSCPSEAL1:<seal>" + "MSCPLOCK1:<token>").
#      There is no separate license file to delete.
#        * Same Mac, untouched files: keeps working (re-runs are fine).
#        * ANY OTHER Mac: the token does not match -> the copy deletes
#          itself (macsploit.dylib + Install.command + README, folder too
#          if empty) and stops, so a buyer cannot pass their copy on.
#        * REVERSE-ENGINEERING / TAMPERING: editing, resetting or deleting
#          the token, hex-editing/truncating/swapping macsploit.dylib or
#          Install.command, or mixing files from two copies makes the
#          consistency checks fail -> the copy deletes itself on that run.
#      (Pure read-only inspection like strings/otool cannot be noticed by a
#      local script, but changing anything to undo the lock kills the copy.)
#   1. Makes sure Apple Silicon Macs have Rosetta 2 (needed for Intel Roblox).
#   2. Installs MacSploit.app into /Applications if it is missing
#      (downloads the official ~17 MB zip from api.macsploit.dev).
#   3. Installs the Intel (x86_64) Roblox 0.751.0.7511608 into /Applications
#      if it is missing or a different version (downloads ~158 MB from
#      setup.rbxcdn.com, exactly what the official MacSploit installer does:
#      removes RobloxPlayerInstaller.app so Roblox cannot auto-update).
#   4. Adds the LC_LOAD_DYLIB @rpath/macsploit.dylib load command to Roblox
#      (with MacSploit.app's own insert_dylib) if it is not there yet.
#   5. Copies the patched macsploit.dylib from this folder into Roblox.app.
#   6. Saves MacSploit's version info (~/Downloads/ms-version.json) matching
#      the server, so opening MacSploit does not trigger its auto-update and
#      overwrite the patched dylib with the stock one.
#
# Then just open Macsploit from Applications: Roblox starts with the patched
# client (751.2, keyless, no "Version Error / out of date" dialog).

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/macsploit.dylib"

# Overridable for testing.
APPS_DIR="${APPS_DIR:-/Applications}"
ROBLOX_APP="${ROBLOX_APP:-$APPS_DIR/Roblox.app}"
MACSPLOIT_APP="${MACSPLOIT_APP:-$APPS_DIR/MacSploit.app}"
DOWNLOADS_DIR="${DOWNLOADS_DIR:-$HOME/Downloads}"

WANT_SHA="d4c94602241c2b3f6efcc8bc4bbf1b10ccd3b293f94d0a56f54e20bab9e36a42"
RBX_VERSION="version-fa2c38e97b164862"   # Roblox build this dylib was built for
RBX_BUILD="0.751.0.7511608"
VERSION_URL="https://api.macsploit.dev/main/version.json"
APP_URL="https://api.macsploit.dev/arm/ms-app.zip"
RBX_URL="https://setup.rbxcdn.com/mac/${RBX_VERSION}-RobloxPlayer.zip"
RBX_URL_FALLBACK="http://setup.rbxcdn.com/mac/${RBX_VERSION}-RobloxPlayer.zip"
# Last known good contents of https://api.macsploit.dev/main/version.json,
# used only if the server cannot be reached.
FALLBACK_VERSION_JSON='{"clientVersionUpload":"version-fa2c38e97b164862","appVersion":"ufryuivcx","clientVersion":"fdiso7843","relVersion":"751.2","channel":"intel","changelog":"- updated macsploit to new latest rblx vers"}'

# One-Mac license. Empty = pristine/unactivated copy. On first run this line
# is rewritten in place to LICENSE_TOKEN="<token>" (see check_license).
LICENSE_TOKEN=""   # do not edit - set automatically on first run
TRAILER_LEN=151    # bytes appended to macsploit.dylib: "\nMSCPSEAL1:<seal>\nMSCPLOCK1:<token>\n" (76+75)

ROBLOX_BIN="$ROBLOX_APP/Contents/MacOS/RobloxPlayer"
DST="$ROBLOX_APP/Contents/MacOS/macsploit.dylib"
SELF="$HERE/$(basename "$0")"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/macsploit-install.XXXXXX")" || { echo "ERROR: cannot create temp dir"; exit 1; }
cleanup() { [ -n "${WORK:-}" ] && rm -rf "$WORK"; }
trap cleanup EXIT

sha_of() { shasum -a 256 "$1" | awk '{print $1}'; }

fail() {
    echo
    echo "ERROR: $*"
    exit 1
}

json_get() {   # json_get "<json text>" "<key>"  -> string value
    printf '%s' "$1" | tr -d '\r\n' | sed -n 's/.*"'"$2"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

plist_build() {   # prints CFBundleShortVersionString of an app bundle
    plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist" 2>/dev/null \
        || true
}

rbx_links_macsploit() {
    [ -f "$ROBLOX_BIN" ] || return 1
    LC_ALL=C grep -aq '@rpath/macsploit\.dylib' "$ROBLOX_BIN"
}

# Stable per-Mac hardware UUID (IOPlatformUUID). Overridable for testing.
machine_id() {
    if [ -n "${MACSPLOIT_MACHINE_ID:-}" ]; then
        printf '%s' "$MACSPLOIT_MACHINE_ID"
        return 0
    fi
    local id
    id="$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/"IOPlatformUUID"/{print $4; exit}')"
    if [ -z "$id" ]; then
        id="$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Hardware UUID/{print $2; exit}')"
    fi
    printf '%s' "$(printf '%s' "$id" | tr -d ' \r\n')"
}

# ---- one-Mac license: baked into this script + macsploit.dylib -------------
token_for() {   # token_for "<hardware uuid>" -> 64 hex chars
    printf '%s' "MacSploitCopyLock|v1|$1|8f2c1e7ab4d9" | shasum -a 256 | awk '{print $1}'
}

dylib_token() {   # prints the MSCPLOCK1 token appended to a dylib file, or nothing
    [ -f "$1" ] || return 0
    { LC_ALL=C grep -ao 'MSCPLOCK1:[0-9a-f]\{64\}' "$1" 2>/dev/null || true; } | tail -n 1 | cut -d: -f2
}

dylib_seal() {   # prints the MSCPSEAL1 seal (sha256 of the locked Install.command), or nothing
    [ -f "$1" ] || return 0
    { LC_ALL=C grep -ao 'MSCPSEAL1:[0-9a-f]\{64\}' "$1" 2>/dev/null || true; } | tail -n 1 | cut -d: -f2
}

# Self-destruct: the copy deletes itself.
#   $1 = reason   $2 = lock token the copy claims   $3 = this Mac's token
self_destruct() {
    echo
    echo "  $1"
    echo "    copy lock ID:  ${2:0:16}..."
    echo "    this Mac:      ${3:0:16}..."
    echo "  Self-destructing this copy..."
    rm -f "$SRC" "$SELF" "$HERE/README.txt" "$HERE/.macsploit-license" \
          "$HERE/.Install.command.tmp.$$" 2>/dev/null || true
    rmdir "$HERE" 2>/dev/null || true
    echo "  This copy has deleted itself and cannot be used again."
    echo "  Ask the seller for your own copy."
    exit 1
}

check_license() {
    local mid expected script_tok dylib_tok seal ref size payload_sha script_sha tmp
    mid="$(machine_id)"
    [ -n "$mid" ] || fail "could not read this Mac's hardware ID (IOPlatformUUID)."
    expected="$(token_for "$mid")"
    script_tok="$LICENSE_TOKEN"
    dylib_tok="$(dylib_token "$SRC")"
    seal="$(dylib_seal "$SRC")"

    # ---- pristine copy: validate our patched dylib, then activate ------
    if [ -z "$script_tok" ] && [ -z "$dylib_tok" ] && [ -z "$seal" ]; then
        [ "$(sha_of "$SRC")" = "$WANT_SHA" ] \
            || fail "macsploit.dylib in this folder is damaged or has been modified (checksum mismatch).
       Re-download / re-extract the zip, or ask the seller for a fresh copy."
        [ -w "$HERE" ] \
            || fail "the folder containing Install.command is not writable ($HERE).
       Unzip the copy into Downloads or Home and run Install.command from there."

        # 1) prepare this script with the token baked in (not in place yet)
        tmp="$HERE/.Install.command.tmp.$$"
        sed "s|^LICENSE_TOKEN=.*|LICENSE_TOKEN=\"$expected\"|" "$SELF" > "$tmp" 2>/dev/null \
            || { rm -f "$tmp"; fail "could not write the license into Install.command (is the folder read-only?)."; }
        chmod +x "$tmp" 2>/dev/null || true
        seal="$(sha_of "$tmp")"     # seal = sha256 of the locked script

        # 2) append the seal + machine token to the dylib
        printf '\nMSCPSEAL1:%s\nMSCPLOCK1:%s\n' "$seal" "$expected" >> "$SRC" 2>/dev/null
        if [ "$(dylib_token "$SRC")" != "$expected" ] || [ "$(dylib_seal "$SRC")" != "$seal" ]; then
            rm -f "$tmp"
            fail "could not write the license into macsploit.dylib (is the folder read-only?)."
        fi
        # 3) swap the locked script into place
        mv -f "$tmp" "$SELF" 2>/dev/null \
            || { rm -f "$tmp"; fail "could not write the license into Install.command (is the folder read-only?)."; }
        echo "Activated this copy for this Mac (lock ID ${expected:0:16}...)."
        echo "The lock is now permanently baked into Install.command and macsploit.dylib;"
        echo "on any other Mac - or if either file is edited/swapped - this copy deletes itself."
        return 0
    fi

    # ---- locked copy: every piece must match this Mac AND be untouched ----
    ref="${dylib_tok:-$script_tok}"
    if [ -n "$script_tok" ] && [ -n "$dylib_tok" ] && [ "$script_tok" != "$dylib_tok" ]; then
        self_destruct "Tampering detected: Install.command and macsploit.dylib carry different lock tokens." \
            "$dylib_tok" "$expected"
    fi
    if [ "$ref" != "$expected" ]; then
        self_destruct "This copy is locked to a DIFFERENT Mac." "$ref" "$expected"
    fi

    # same Mac, but did somebody edit / truncate / remove / swap something to reverse-engineer it?
    if [ -z "$script_tok" ] || [ -z "$dylib_tok" ] || [ -z "$seal" ]; then
        self_destruct "Tampering detected: the lock in Install.command or macsploit.dylib was removed, reset or damaged." \
            "$ref" "$expected"
    fi
    size="$(stat -f %z "$SRC" 2>/dev/null || echo 0)"
    if [ "$size" -le "$TRAILER_LEN" ]; then
        self_destruct "Tampering detected: macsploit.dylib was truncated or replaced." "$ref" "$expected"
    fi
    payload_sha="$(head -c $((size - TRAILER_LEN)) "$SRC" | shasum -a 256 | awk '{print $1}')"
    if [ "$payload_sha" != "$WANT_SHA" ]; then
        self_destruct "Tampering detected: macsploit.dylib was modified." "$ref" "$expected"
    fi
    script_sha="$(sha_of "$SELF")"
    if [ "$script_sha" != "$seal" ]; then
        self_destruct "Tampering detected: Install.command was modified." "$ref" "$expected"
    fi
    echo "License OK: this copy is locked to this Mac (lock ID ${ref:0:16}...)."
}

main() {
    echo "=============================================================="
    echo " MacSploit patched installer (Intel client 751.2, keyless)"
    echo "=============================================================="
    echo

    [ "$(uname -s)" = "Darwin" ] || fail "This installer is for macOS only."
    for tool in curl unzip shasum grep; do
        command -v "$tool" >/dev/null 2>&1 || fail "required command '$tool' not found."
    done

    [ -f "$SRC" ] || fail "macsploit.dylib is missing from this folder ($HERE).
       Keep Install.command next to macsploit.dylib (unzip the whole zip)."

    # ---- 0a. one-Mac license (activate on first run / lock / self-destruct)
    check_license
    SRC_SHA="$(sha_of "$SRC")"

    # ---- 0b. architecture / Rosetta -------------------------------------
    HOST_ARCH="$(uname -m)"
    if [ "$HOST_ARCH" = "arm64" ]; then
        if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
            echo "Rosetta 2 is needed to run Intel Roblox on Apple Silicon. Installing it..."
            softwareupdate --install-rosetta --agree-to-license || true
            arch -x86_64 /usr/bin/true >/dev/null 2>&1 \
                || fail "Rosetta 2 is not installed. Run this in Terminal, then run Install.command again:
         softwareupdate --install-rosetta --agree-to-license"
        fi
    else
        echo "NOTE: this is an Intel Mac. Roblox + the patched dylib will work, but"
        echo "      MacSploit.app itself is Apple Silicon only and will not open here."
        echo
    fi

    if pgrep -x RobloxPlayer >/dev/null 2>&1; then
        echo "NOTE: Roblox is running right now - quit it (Cmd+Q) before you open"
        echo "      MacSploit after this finishes, otherwise the old dylib stays loaded."
        echo
    fi

    # ---- 1. MacSploit.app ----------------------------------------------
    if [ ! -d "$MACSPLOIT_APP" ]; then
        echo "Downloading MacSploit.app (~17 MB)..."
        curl -fL --progress-bar --retry 3 -o "$WORK/ms-app.zip" "$APP_URL" \
            || fail "could not download MacSploit.app from $APP_URL"
        echo "Unpacking MacSploit.app..."
        rm -rf "$WORK/msapp"; mkdir -p "$WORK/msapp"
        unzip -q "$WORK/ms-app.zip" -d "$WORK/msapp" || fail "could not unzip ms-app.zip"
        APP_SRC="$(find "$WORK/msapp" -maxdepth 2 -name '*.app' -type d | head -n 1)"
        [ -n "$APP_SRC" ] && [ -d "$APP_SRC" ] || fail "unexpected layout in ms-app.zip"
        xattr -dr com.apple.quarantine "$APP_SRC" 2>/dev/null || true
        if ! mv "$APP_SRC" "$MACSPLOIT_APP" 2>/dev/null; then
            ditto "$APP_SRC" "$MACSPLOIT_APP" || fail "could not install $MACSPLOIT_APP (permission denied? try: sudo bash Install.command)"
        fi
        echo "Installed $MACSPLOIT_APP"
    else
        echo "MacSploit.app already installed: $MACSPLOIT_APP"
    fi
    echo

    # ---- 2. Roblox.app (Intel build this dylib matches) ----------------
    NEED_RBX=1
    if [ -d "$ROBLOX_APP" ] && [ -f "$ROBLOX_BIN" ]; then
        CUR_BUILD="$(plist_build "$ROBLOX_APP")"
        FILE_INFO="$(file "$ROBLOX_BIN" 2>/dev/null || true)"
        if [ "$CUR_BUILD" = "$RBX_BUILD" ] && [[ "$FILE_INFO" == *x86_64* ]]; then
            NEED_RBX=0
        fi
    fi

    if [ "$NEED_RBX" = "1" ]; then
        echo "Downloading Roblox $RBX_BUILD, Intel build (~158 MB, this takes a bit)..."
        curl -fL --progress-bar --retry 3 -o "$WORK/RobloxPlayer.zip" "$RBX_URL" \
            || curl -fL --progress-bar --retry 3 -o "$WORK/RobloxPlayer.zip" "$RBX_URL_FALLBACK" \
            || fail "could not download Roblox from $RBX_URL"
        echo "Unpacking Roblox..."
        rm -rf "$WORK/rbx"; mkdir -p "$WORK/rbx"
        unzip -q "$WORK/RobloxPlayer.zip" -d "$WORK/rbx" || fail "could not unzip RobloxPlayer.zip"
        NEW_RBX="$(find "$WORK/rbx" -maxdepth 2 -name 'Roblox*.app' -type d | head -n 1)"
        [ -n "$NEW_RBX" ] && [ -d "$NEW_RBX" ] || fail "unexpected layout in RobloxPlayer.zip"
        # Keep Roblox pinned to this build: without the installer it cannot self-update.
        rm -rf "$NEW_RBX/Contents/MacOS/RobloxPlayerInstaller.app"
        xattr -dr com.apple.quarantine "$NEW_RBX" 2>/dev/null || true

        if [ -e "$ROBLOX_APP" ]; then
            TS="$(date +%Y%m%d-%H%M%S)"
            if [ -d "${HOME:-/}/.Trash" ] && mv "$ROBLOX_APP" "${HOME:-/}/.Trash/Roblox.app.backup-$TS" 2>/dev/null; then
                echo "Moved your previous Roblox.app to the Trash (Roblox.app.backup-$TS)"
            elif mv "$ROBLOX_APP" "$APPS_DIR/Roblox.app.backup-$TS" 2>/dev/null; then
                echo "Moved your previous Roblox.app to $APPS_DIR/Roblox.app.backup-$TS"
            else
                fail "could not replace $ROBLOX_APP (permission denied? try: sudo bash Install.command)"
            fi
        fi
        if ! mv "$NEW_RBX" "$ROBLOX_APP" 2>/dev/null; then
            ditto "$NEW_RBX" "$ROBLOX_APP" || fail "could not install $ROBLOX_APP (permission denied? try: sudo bash Install.command)"
        fi
        echo "Installed Roblox $RBX_BUILD (Intel) into $ROBLOX_APP"
    else
        echo "Roblox.app already installed and matches ($RBX_BUILD, Intel)."
    fi
    echo

    # ---- 3. make Roblox load macsploit.dylib ---------------------------
    if ! rbx_links_macsploit; then
        echo "Setting up Roblox to load macsploit.dylib..."
        IDB=""
        for cand in "$MACSPLOIT_APP/Contents/Resources/update/insert_dylib" \
                    "$WORK/msapp/ms-app.app/Contents/Resources/update/insert_dylib"; do
            if [ -f "$cand" ]; then IDB="$cand"; break; fi
        done
        if [ -z "$IDB" ]; then
            echo "  (fetching insert_dylib helper from MacSploit.app zip...)"
            [ -f "$WORK/ms-app.zip" ] || curl -fL --progress-bar --retry 3 -o "$WORK/ms-app.zip" "$APP_URL" \
                || fail "could not download MacSploit.app zip for insert_dylib"
            rm -rf "$WORK/idb"; mkdir -p "$WORK/idb"
            unzip -q -j "$WORK/ms-app.zip" '*/insert_dylib' -d "$WORK/idb" \
                || fail "could not extract insert_dylib from ms-app.zip"
            IDB="$WORK/idb/insert_dylib"
        fi
        cp "$IDB" "$WORK/insert_dylib" || fail "could not stage insert_dylib"
        chmod +x "$WORK/insert_dylib"
        "$WORK/insert_dylib" --inplace --strip-codesig "@rpath/macsploit.dylib" "$ROBLOX_BIN" \
            || fail "insert_dylib failed to patch RobloxPlayer"
        rbx_links_macsploit \
            || fail "insert_dylib ran but RobloxPlayer still does not reference macsploit.dylib"
        echo "Roblox now loads @rpath/macsploit.dylib."
    else
        echo "Roblox already set up to load macsploit.dylib."
    fi
    echo

    # ---- 4. patched dylib (activated copy: patched payload + this Mac's token)
    if [ -f "$DST" ] && [ "$(sha_of "$DST")" = "$SRC_SHA" ]; then
        echo "Patched dylib already in place."
    else
        if [ -f "$DST" ]; then
            BAK="$HOME/macsploit.dylib.backup-$(date +%Y%m%d-%H%M%S)"
            cp -p "$DST" "$BAK" && echo "Backed up previous dylib -> $BAK"
        fi
        cp "$SRC" "$DST" || fail "could not write $DST (permission denied? try: sudo bash Install.command)"
        chmod 644 "$DST" 2>/dev/null || true
        xattr -d com.apple.quarantine "$DST" 2>/dev/null || true
        [ "$(sha_of "$DST")" = "$SRC_SHA" ] || fail "copy verification failed"
        # Only matters if the file happens to carry a signature (normally unsigned).
        if codesign -dv "$DST" >/dev/null 2>&1; then
            codesign --force --sign - "$DST" >/dev/null 2>&1 || true
        fi
        echo "Installed patched MacSploit dylib (751.2, keyless) into:"
        echo "  $DST"
    fi
    echo

    # ---- 5. stop MacSploit's auto-update from clobbering the dylib -----
    SERVER_JSON="$(curl -fsSL -m 30 "$VERSION_URL" 2>/dev/null || true)"
    if [ -n "$SERVER_JSON" ]; then
        SRV_CLIENT="$(json_get "$SERVER_JSON" clientVersionUpload)"
        SRV_REL="$(json_get "$SERVER_JSON" relVersion)"
        if [ -n "$SRV_CLIENT" ] && [ "$SRV_CLIENT" != "$RBX_VERSION" ]; then
            echo "NOTE: MacSploit's server now lists Roblox $SRV_REL ($SRV_CLIENT), while this"
            echo "      patched dylib is built for $RBX_VERSION. Opening MacSploit may try to"
            echo "      auto-update; if 'out of date' comes back, ask for a newer dylib."
        fi
        mkdir -p "$DOWNLOADS_DIR" 2>/dev/null || true
        if printf '%s\n' "$SERVER_JSON" > "$DOWNLOADS_DIR/ms-version.json" 2>/dev/null; then
            echo "Saved MacSploit version info (relVersion ${SRV_REL:-?}) to $DOWNLOADS_DIR/ms-version.json"
            echo "so MacSploit does not auto-update and overwrite the patched dylib."
        else
            echo "WARNING: could not write $DOWNLOADS_DIR/ms-version.json."
            echo "         Allow Terminal access to Downloads and run Install.command again,"
            echo "         otherwise MacSploit may auto-update over the patched dylib on first open."
        fi
    else
        mkdir -p "$DOWNLOADS_DIR" 2>/dev/null || true
        if printf '%s\n' "$FALLBACK_VERSION_JSON" > "$DOWNLOADS_DIR/ms-version.json" 2>/dev/null; then
            echo "Could not reach api.macsploit.dev; wrote saved version info (751.2) instead."
        else
            echo "WARNING: could not write $DOWNLOADS_DIR/ms-version.json (allow Terminal access"
            echo "         to Downloads and re-run), otherwise MacSploit may auto-update over the patch."
        fi
    fi

    echo
    echo "=============================================================="
    echo " Done! Everything is installed."
    echo
    echo " Now open Macsploit from Applications (or Launchpad). It starts"
    echo " Roblox with the patched MacSploit client already loaded."
    echo
    echo "  - If Roblox or Macsploit are open now, quit them (Cmd+Q) first."
    echo "  - First launch may ask to allow Downloads / Documents and the"
    echo "    roblox.com keychain entry - click Allow."
    echo "  - This copy is permanently locked to this Mac (baked into"
    echo "    Install.command and macsploit.dylib). Keep the folder together;"
    echo "    on any other Mac - or if either file is edited/modified/swapped -"
    echo "    it deletes itself."
    echo "  - If Macsploit ever auto-updates and 'out of date' comes back,"
    echo "    run Install.command again."
    echo "=============================================================="
    exit 0
}

( main )
rc=$?
echo
read -n 1 -s -r -p "Press any key to close..."
echo
exit "$rc"
