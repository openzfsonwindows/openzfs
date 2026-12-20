#!/bin/bash
# SPDX-License-Identifier: CDDL-1.0
#
# This file and its contents are supplied under the terms of the
# Common Development and Distribution License ("CDDL"), version 1.0.
# You may only use this file in accordance with the terms of version
# 1.0 of the CDDL.
#
# A full copy of the text of the CDDL should have accompanied this
# source.  A copy of the CDDL is also available via the Internet at
# https://opensource.org/license/CDDL-1.0.
#
#
# Re-sign the drivers for Windows 7, for a Win7 test installer.
#
# Usage: win7sign.sh [arch] [config]
#
#   arch    x64 (default)
#   config  Release (default) | Debug
#
# Windows 7 x64 will not load the EV (ECC) signed drivers, nor the Microsoft
# attestation signed ones, so use this instead of attestation.sh:
#
# 1: Compile project (out/build/<arch>-<config>)
# 2: Run this script, ie:
#        contrib/windows/win7sign.sh x64 Release
#    It signs OpenZFS.sys/.cat and OpenZVOL.sys/.cat in place with a
#    self made RSA test certificate, both SHA-1 and SHA-256, and writes
#    out/build/<arch>-<config>/win7/ with the public certificate and
#    win7-prepare.cmd.
# 3: Run Inno Setup and produce the installer, as normal.
# 4: Give the installer AND the win7 directory to the Win7 user. They run
#    win7-prepare.cmd as administrator, reboot, then run the installer.
#
# The test certificate lives in your "Current User\Personal" store and is
# created on first use, so its private key never leaves this machine.
# Set OPENZFS_WIN7_SHA1 to the thumbprint of another RSA code signing
# certificate to use that instead.
#
# Windows 7 additionally needs the SHA-2 updates KB4490628 then KB4474419
# (for the catalogs and the installer), and the VC++ redistributable.

set -euo pipefail

ARCH="${1:-x64}"
CONFIG="${2:-Release}"

case "$ARCH" in
	x64) ;;
	*) echo "Unknown arch '$ARCH' (Windows 7 is x64 only)"; exit 1 ;;
esac
case "$CONFIG" in
	Debug|Release) ;;
	*) echo "Unknown config '$CONFIG' (Debug or Release)"; exit 1 ;;
esac

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

FLAVOUR="${ARCH}-${CONFIG}"
BUILD="out/build/${FLAVOUR}"
DRV="$BUILD/module/os/windows/driver"
ZVOL="$BUILD/module/os/windows/zvol/driver"
OUT="$BUILD/win7"
SUBJECT="CN=OpenZFS on Windows Win7 Test"

if [ ! -d "$BUILD" ]; then
	echo "Build dir not found: $BUILD"
	exit 1
fi

WDK_BASE_PATH="/c/Program Files (x86)/Windows Kits/10/bin"
LATEST_VERSION=$(ls "$WDK_BASE_PATH" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1)
SIGNTOOL="$WDK_BASE_PATH/$LATEST_VERSION/x64/signtool.exe"

FILES=(
	"$DRV/OpenZFS.sys"
	"$DRV/OpenZFS.cat"
	"$ZVOL/OpenZVOL.sys"
	"$ZVOL/OpenZVOL.cat"
)
for f in "${FILES[@]}"; do
	if [ ! -f "$f" ]; then
		echo "Missing $f - compile first"
		exit 1
	fi
done

mkdir -p "$OUT"
CER="$OUT/OpenZFS-Win7-Test.cer"

# Find, or create, the test certificate. Prints its thumbprint.
THUMB="${OPENZFS_WIN7_SHA1:-}"
if [ -z "$THUMB" ]; then
	THUMB=$(powershell.exe -NoProfile -NonInteractive -Command "
	    \$s = '$SUBJECT'
	    \$c = Get-ChildItem Cert:\\CurrentUser\\My |
	        Where-Object { \$_.Subject -eq \$s -and \$_.HasPrivateKey -and
	        \$_.PublicKey.Oid.FriendlyName -eq 'RSA' -and
	        \$_.NotAfter -gt (Get-Date) } |
	        Sort-Object NotAfter -Descending | Select-Object -First 1
	    if (-not \$c) {
	        \$c = New-SelfSignedCertificate -Subject \$s -Type CodeSigningCert \
	            -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 \
	            -CertStoreLocation Cert:\\CurrentUser\\My \
	            -NotAfter (Get-Date).AddYears(10)
	    }
	    \$c.Thumbprint" | tr -d '\r' | tail -n 1)
fi
if ! [[ "$THUMB" =~ ^[0-9A-Fa-f]{40}$ ]]; then
	echo "Could not find or create the test certificate (got '$THUMB')"
	exit 1
fi
echo "Using certificate $THUMB"

# The public half, for the Win7 machine to trust.
powershell.exe -NoProfile -NonInteractive -Command "
    \$c = Get-Item Cert:\\CurrentUser\\My\\$THUMB
    Export-Certificate -Cert \$c -FilePath '$(cygpath -w "$CER")' |
        Out-Null"

# SHA-1 first, then add SHA-256 (-as): the first works with no updates on
# Windows 7, the second is what Windows 7 with the SHA-2 updates prefers.
# Test certificates need no timestamp.
for f in "${FILES[@]}"; do
	W="$(cygpath -w "$f")"
	echo "Signing $f"
	"$SIGNTOOL" sign -sha1 "$THUMB" -fd sha1 "$W"
	"$SIGNTOOL" sign -as -sha1 "$THUMB" -fd sha256 "$W"
done

# What the Win7 user runs first.
cat > "$OUT/win7-prepare.cmd" <<'EOF'
@echo off
rem Prepare Windows 7 for the OpenZFS test drivers. Run as administrator,
rem then reboot, then run the OpenZFS installer.
setlocal

net session >nul 2>&1
if errorlevel 1 (
	echo Please run this as administrator.
	exit /b 1
)

set CER=%~dp0OpenZFS-Win7-Test.cer
if not exist "%CER%" (
	echo Cannot find %CER%
	exit /b 1
)

echo Checking Windows updates ...
set MISSING=
for %%K in (KB2999226 KB4490628 KB4474419) do (
	wmic qfe get hotfixid | find "%%K" >nul
	if errorlevel 1 set MISSING=%MISSING% %%K
)
if defined MISSING (
	echo.
	echo Missing updates:%MISSING%
	echo Install KB2999226 ^(Universal C Runtime^), then KB4490628, then
	echo KB4474419 ^(SHA-2 code signing^), reboot, and run this again.
	echo Also install the Visual C++ 2015-2022 x64 redistributable.
	echo.
)

echo Trusting the OpenZFS test certificate ...
certutil -addstore Root "%CER%" || exit /b 1
certutil -addstore TrustedPublisher "%CER%" || exit /b 1

echo Turning on test signing ...
bcdedit /set testsigning on || exit /b 1

echo.
echo Done. Reboot, then run the OpenZFS installer. Windows will show
echo "Test Mode" on the desktop while test signing is on.
endlocal
EOF
# cmd.exe wants CRLF
sed -i 's/$/\r/' "$OUT/win7-prepare.cmd"

echo ""
echo "Test certificate and win7-prepare.cmd are in $OUT"
echo "Now run Inno Setup to produce the installer, and give the Win7 user"
echo "the installer and the $OUT directory."
