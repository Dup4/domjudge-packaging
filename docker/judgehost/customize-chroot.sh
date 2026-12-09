#!/bin/bash
#
# Apply the ICPC contest image's compiler setup to an existing DOMjudge judge
# chroot.
#
# Mirrors scripts/dj_make_chroot from
# https://github.com/cubercsl/icpc-contest-image/blob/master/scripts/dj_make_chroot:
# GCC 14 instead of Ubuntu 24.04's default GCC 13, PyPy from the PyPy PPA, and
# the Kotlin compiler pinned by the contest image's assets.lock.yml.
#
# Must run as root on the host, with wget, unzip and sha256sum available.
#
# Usage: customize-chroot.sh [chroot-dir]

set -euo pipefail

CHROOTDIR="${1:-/chroot/domjudge}"

in_chroot() {
    chroot "$CHROOTDIR" /bin/bash -c "$*"
}

# The chroot has the default gcc/g++ metapackages (GCC 13), while the contest
# image uses GCC 14.
echo "[..] Installing GCC 14"
in_chroot "apt-get update && apt-get install -y gcc-14 g++-14"
in_chroot "apt-get remove --purge -y gcc g++ && apt-get autoremove --purge -y"

# Like the contest image, shadow the unversioned compiler names in
# /usr/local/bin, which comes before /usr/bin in PATH.
in_chroot "ln -sf /usr/bin/gcc-14 /usr/local/bin/gcc"
in_chroot "ln -sf /usr/bin/g++-14 /usr/local/bin/g++"

# The contest image installs PyPy from the PyPy PPA, pinned above the version
# shipped in the Ubuntu archive.
echo "[..] Installing PyPy from the PyPy PPA"
in_chroot "apt-get install -y ca-certificates curl gpg"
in_chroot "install -d -m 0755 /etc/apt/keyrings"
in_chroot "set -o pipefail; curl -fsSL --retry 3 'https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x3B1D93188D599ECE4592396A324F0C1C324B808A' \
    | gpg --dearmor --yes -o /etc/apt/keyrings/pypy.gpg"

CHROOT_CODENAME="$(in_chroot '. /etc/os-release && printf %s "$VERSION_CODENAME"')"
CHROOT_ARCH="$(in_chroot '/usr/bin/dpkg --print-architecture')"

cat > "$CHROOTDIR/etc/apt/sources.list.d/pypy.sources" <<EOF
Types: deb
URIs: https://ppa.launchpadcontent.net/pypy/ppa/ubuntu
Suites: $CHROOT_CODENAME
Components: main
Architectures: $CHROOT_ARCH
Signed-By: /etc/apt/keyrings/pypy.gpg
EOF

cat > "$CHROOTDIR/etc/apt/preferences.d/pypy" <<'EOF'
Package: pypy3 pypy3-dev pypy3-lib pypy3-tk pypy3-doc
Pin: release o=LP-PPA-pypy
Pin-Priority: 1001
EOF

in_chroot "apt-get update && apt-get install -y pypy3"

# ICPC 2025 requires kotlin compiler
echo "[..] Installing Kotlin compiler"
KOTLIN_VERSION="1.9.24"
KOTLIN_URL="https://github.com/JetBrains/kotlin/releases/download/v${KOTLIN_VERSION}/kotlin-compiler-${KOTLIN_VERSION}.zip"
# The same artifact pinned by the contest image's assets.lock.yml.
KOTLIN_SHA256="eb7b68e01029fa67bc8d060ee54c12018f2c60ddc438cf21db14517229aa693b"

# Download and verify the Kotlin compiler, then install it into the chroot
wget -q "${KOTLIN_URL}" -O /tmp/kotlin-compiler.zip
echo "${KOTLIN_SHA256}  /tmp/kotlin-compiler.zip" | sha256sum -c -
mkdir -p "$CHROOTDIR/usr/local/lib"
unzip -qo /tmp/kotlin-compiler.zip -d "$CHROOTDIR/usr/local/lib/"
rm /tmp/kotlin-compiler.zip

# Create symlinks for kotlin binaries in chroot
mkdir -p "$CHROOTDIR/usr/local/bin"
ln -sf /usr/local/lib/kotlinc/bin/kotlinc "$CHROOTDIR/usr/local/bin/kotlinc"
ln -sf /usr/local/lib/kotlinc/bin/kotlin "$CHROOTDIR/usr/local/bin/kotlin"

# Keep the downloaded debs out of the packaged chroot.
in_chroot "apt-get clean"

echo "[..] Chroot customized: GCC 14, PyPy PPA, Kotlin ${KOTLIN_VERSION}"
