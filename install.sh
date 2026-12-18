#!/bin/sh
# shellcheck shell=dash
# shellcheck disable=SC3043

# The official scpr installer.
# It runs on Unix-like shells and installs the latest scpr release from GitHub.

main() {
    if [ "${KSH_VERSION-}" = 'Version JM 93t+ 2010-03-05' ]; then
        err 'the installer does not work with this ksh93 version; please try bash'
    fi

    set -u
    parse_args "$@"

    local _arch
    _arch="${ARCH:-$(ensure get_architecture)}"
    assert_nz "${_arch}" "arch"
    echo "Detected architecture: ${_arch}"

    local _bin_name
    case "${_arch}" in
        *windows*) _bin_name="scpr.exe" ;;
        *) _bin_name="scpr" ;;
    esac

    local _tmp_dir
    _tmp_dir="$(mktemp -d)" || err "mktemp: could not create temporary directory"
    cd "${_tmp_dir}" || err "cd: failed to enter directory: ${_tmp_dir}"
    echo "Temporary directory: ${_tmp_dir}"

    local _package
    ensure download_scpr "${_arch}"
    _package="${PACKAGE_PATH}"
    assert_nz "${_package}" "package"
    echo "Downloaded package: ${_package}"

    maybe_verify_checksum "${_package}"

    case "${_package}" in
        *.tar.gz) need_cmd tar; ensure tar -xf "${_package}" ;;
        *.zip) need_cmd unzip; ensure unzip -oq "${_package}" ;;
        *) err "unsupported package format: ${_package}" ;;
    esac

    local _filename_no_ext
    _filename_no_ext=$(basename "${_package}" | sed -E 's/\.(tar\.gz|zip)$//')

    ensure try_sudo mkdir -p -- "${BIN_DIR}"
    ensure try_sudo cp -- "${_filename_no_ext}/${_bin_name}" "${BIN_DIR}/${_bin_name}"
    ensure try_sudo chmod +x "${BIN_DIR}/${_bin_name}"
    echo "Installed scpr to ${BIN_DIR}"

    if [ -d "${_filename_no_ext}/man" ]; then
        ensure try_sudo mkdir -p -- "${MAN_DIR}/man1"
        find "${_filename_no_ext}/man" -type f -name '*.1' -exec "${SUDO}" cp -- {} "${MAN_DIR}/man1/" \; 2>/dev/null || true
        echo "Installed manpages to ${MAN_DIR}"
    fi

    if [ -f "${_filename_no_ext}/README.md" ]; then
        ensure try_sudo mkdir -p -- "${DOC_DIR}/scpr"
        ensure try_sudo cp -- "${_filename_no_ext}/README.md" "${DOC_DIR}/scpr/README.md"
        echo "Installed documentation to ${DOC_DIR}"
    fi

    ensure try_sudo mkdir -p -- "${LIC_DIR}/scpr"
    for _file in COPYRIGHT LICENSE-APACHE LICENSE-MIT; do
        if [ -f "${_filename_no_ext}/${_file}" ]; then
            ensure try_sudo cp -- "${_filename_no_ext}/${_file}" "${LIC_DIR}/scpr/${_file}"
        fi
    done
    echo "Installed license files to ${LIC_DIR}"

    echo ""
    echo "scpr is installed!"
    if ! echo ":${PATH}:" | grep -Fq ":${BIN_DIR}:"; then
        echo "Note: ${BIN_DIR} is not on your \$PATH."
        echo "Add it to your shell profile before using scpr."
    fi
}

parse_args() {
    BIN_DIR_DEFAULT="${HOME}/.local/bin"
    DATA_HOME_DEFAULT="${XDG_DATA_HOME:-${HOME}/.local/share}"
    MAN_DIR_DEFAULT="${DATA_HOME_DEFAULT}/man"
    DOC_DIR_DEFAULT="${DATA_HOME_DEFAULT}/doc"
    LIC_DIR_DEFAULT="${DATA_HOME_DEFAULT}/licenses"
    SUDO_DEFAULT="sudo"
    BIN_DIR="${BIN_DIR_DEFAULT}"
    MAN_DIR="${MAN_DIR_DEFAULT}"
    DOC_DIR="${DOC_DIR_DEFAULT}"
    LIC_DIR="${LIC_DIR_DEFAULT}"
    SUDO="${SUDO_DEFAULT}"
    PACKAGE_PATH=""
    CHECKSUM_URL=""

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --arch) ARCH="$2" && shift 2 ;;
            --arch=*) ARCH="${1#*=}" && shift 1 ;;
            --bin-dir) BIN_DIR="$2" && shift 2 ;;
            --bin-dir=*) BIN_DIR="${1#*=}" && shift 1 ;;
            --man-dir) MAN_DIR="$2" && shift 2 ;;
            --man-dir=*) MAN_DIR="${1#*=}" && shift 1 ;;
            --sudo) SUDO="$2" && shift 2 ;;
            --sudo=*) SUDO="${1#*=}" && shift 1 ;;
            -h|--help) usage && exit 0 ;;
            *) err "Unknown option: $1" ;;
        esac
    done
}

usage() {
    local _text_heading _text_reset _arch
    _text_heading="$(tput bold || true 2>/dev/null)$(tput smul || true 2>/dev/null)"
    _text_reset="$(tput sgr0 || true 2>/dev/null)"
    _arch="$(get_architecture || true)"
    cat <<EOF
Install scpr from https://github.com/ffimnsr/scpr-rs

${_text_heading}Usage:${_text_reset}
  install.sh [OPTIONS]

${_text_heading}Options:${_text_reset}
  --arch       Override detected architecture [current: ${_arch}]
  --bin-dir    Override the installation directory [default: ${BIN_DIR_DEFAULT}]
  --man-dir    Override the manpage directory [default: ${MAN_DIR_DEFAULT}]
  --sudo       Override the command used to elevate privileges [default: ${SUDO_DEFAULT}]
  -h, --help   Print help
EOF
}

download_scpr() {
    local _arch _dld _releases_url _releases _package_url _filename _ext _package
    _arch="$1"

    if check_cmd curl; then
        _dld=curl
    elif check_cmd wget; then
        _dld=wget
    else
        need_cmd 'curl or wget'
    fi

    need_cmd grep
    _releases_url="https://api.github.com/repos/ffimnsr/scpr-rs/releases/latest"

    case "${_dld}" in
        curl) _releases="$(curl -fsSL "${_releases_url}")" || err "curl: failed to download ${_releases_url}" ;;
        wget) _releases="$(wget -qO- "${_releases_url}")" || err "wget: failed to download ${_releases_url}" ;;
        *) err "unsupported downloader: ${_dld}" ;;
    esac

    echo "${_releases}" | grep -q 'API rate limit exceeded' &&
        err "GitHub API rate limit exceeded. Please try again later."

    _package_url="$(echo "${_releases}" | grep '"browser_download_url"' | cut -d '"' -f 4 | grep -- "${_arch}\(\.tar\.gz\|\.zip\)$")" ||
        err "scpr has not yet been packaged for your architecture (${_arch})."

    _filename=$(basename "${_package_url}")
    case "${_package_url}" in
        *.tar.gz) _ext="tar.gz" ;;
        *.zip) _ext="zip" ;;
        *) err "unsupported package format: ${_package_url}" ;;
    esac

    _package="${_filename:-scpr.${_ext}}"
    case "${_dld}" in
        curl) curl -fsSL -o "${_package}" "${_package_url}" || err "curl: failed to download ${_package_url}" ;;
        wget) wget -qO "${_package}" "${_package_url}" || err "wget: failed to download ${_package_url}" ;;
        *) err "unsupported downloader: ${_dld}" ;;
    esac

    CHECKSUM_URL="$(echo "${_releases}" | grep '"browser_download_url"' | cut -d '"' -f 4 | grep -- "$(basename "${_package_url}")\.sha256$" || true)"
    [ -n "${CHECKSUM_URL}" ] || err "checksum asset not found for ${_package}"
    PACKAGE_PATH="${_package}"
}

maybe_verify_checksum() {
    local _package _checksum_file _expected _actual
    _package="$1"

    [ -n "${CHECKSUM_URL-}" ] ||
        err "no checksum URL available for ${_package}; refusing to install unverified download"

    _checksum_file="$(basename "${CHECKSUM_URL}")"
    if check_cmd curl; then
        curl -fsSL -o "${_checksum_file}" "${CHECKSUM_URL}" || err "curl: failed to download ${CHECKSUM_URL}"
    elif check_cmd wget; then
        wget -qO "${_checksum_file}" "${CHECKSUM_URL}" || err "wget: failed to download ${CHECKSUM_URL}"
    else
        return 0
    fi

    _expected="$(parse_checksum_file "${_checksum_file}" "$(basename "${_package}")")"
    [ -n "${_expected}" ] ||
        err "checksum file ${_checksum_file} does not contain an entry for $(basename "${_package}")"

    _actual="$(compute_sha256 "${_package}")"
    [ -n "${_actual}" ] || err "failed to compute SHA-256 for ${_package}"

    if [ "${_actual}" != "${_expected}" ]; then
        err "checksum mismatch for ${_package}: expected ${_expected}, got ${_actual}"
    fi

    echo "Verified SHA-256 for ${_package}"
}

parse_checksum_file() {
    local _file _target _line _sum _name
    _file="$1"
    _target="$2"
    while IFS= read -r _line; do
        [ -n "${_line}" ] || continue
        case "${_line}" in
            *" "*)
                _sum="$(printf '%s' "${_line}" | awk '{print $1}')"
                _name="$(printf '%s' "${_line}" | awk '{print $2}' | sed 's/^\*//')"
                [ "${_name}" = "${_target}" ] && { printf '%s' "${_sum}"; return 0; }
                ;;
            *)
                printf '%s' "${_line}"
                return 0
                ;;
        esac
    done <"${_file}"
    return 0
}

compute_sha256() {
    local _file
    _file="$1"
    if check_cmd sha256sum; then
        sha256sum "${_file}" | awk '{print $1}'
    elif check_cmd shasum; then
        shasum -a 256 "${_file}" | awk '{print $1}'
    elif check_cmd openssl; then
        openssl dgst -sha256 "${_file}" | awk '{print $NF}'
    else
        err "need one of: sha256sum, shasum, or openssl"
    fi
}

try_sudo() {
    if "$@" >/dev/null 2>&1; then
        return 0
    fi
    need_sudo "${SUDO}" "$@"
}

need_sudo() {
    if ! check_cmd "${SUDO}"; then
        err "could not find \`${SUDO}\`. Install sudo or rerun the script with enough permissions."
    fi
    if ! "${SUDO}" -v; then
        err "sudo permissions not granted, aborting installation"
    fi
}

get_architecture() {
    local _ostype _cputype _bitness _arch _clibtype
    _ostype="$(uname -s)"
    _cputype="$(uname -m)"
    _clibtype="musl"

    if [ "${_ostype}" = Linux ]; then
        if [ "$(uname -o || true)" = Android ]; then
            _ostype=Android
        fi
    fi

    if [ "${_ostype}" = Darwin ] && [ "${_cputype}" = i386 ]; then
        if sysctl hw.optional.x86_64 | grep -q ': 1'; then
            _cputype=x86_64
        fi
    fi

    case "${_ostype}" in
        Android) _ostype=linux-android ;;
        Linux) check_proc; _ostype=unknown-linux-${_clibtype}; _bitness=$(get_bitness) ;;
        FreeBSD) _ostype=unknown-freebsd ;;
        NetBSD) _ostype=unknown-netbsd ;;
        DragonFly) _ostype=unknown-dragonfly ;;
        Darwin) _ostype=apple-darwin ;;
        MINGW*|MSYS*|CYGWIN*|Windows_NT) _ostype=pc-windows-msvc ;;
        *) err "unrecognized OS type: ${_ostype}" ;;
    esac

    case "${_cputype}" in
        i386|i486|i686|i786|x86) _cputype=i686 ;;
        arm64|aarch64) _cputype=aarch64 ;;
        x86_64|x86-64|x64|amd64) _cputype=x86_64 ;;
        *) err "unknown CPU type: ${_cputype}" ;;
    esac

    if [ "${_ostype}" = unknown-linux-musl ] && [ "${_bitness}" -eq 32 ]; then
        case "${_cputype}" in
            x86_64) _cputype=i686 ;;
            aarch64) _cputype=armv7 ;;
            *) ;;
        esac
    fi

    _arch="${_cputype}-${_ostype}"
    echo "${_arch}"
}

get_bitness() {
    need_cmd head
    local _current_exe_head
    _current_exe_head=$(head -c 5 /proc/self/exe)
    if [ "${_current_exe_head}" = "$(printf '\177ELF\001')" ]; then
        echo 32
    elif [ "${_current_exe_head}" = "$(printf '\177ELF\002')" ]; then
        echo 64
    else
        err "unknown platform bitness"
    fi
}

check_proc() {
    if ! test -L /proc/self/exe; then
        err "unable to find /proc/self/exe. Is /proc mounted?"
    fi
}

need_cmd() {
    if ! check_cmd "$1"; then
        err "need '$1' (command not found)"
    fi
}

check_cmd() {
    command -v -- "$1" >/dev/null 2>&1
}

ensure() {
    if ! "$@"; then
        err "command failed: $*"
    fi
}

assert_nz() {
    if [ -z "$1" ]; then
        err "found empty string: $2"
    fi
}

err() {
    echo "Error: $1" >&2
    exit 1
}

{ main "$@" || exit 1; }
