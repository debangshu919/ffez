#!/bin/sh

# Install ffez on Linux or macOS from a GitHub Release.
#
# Downloads the matching Unix tarball, verifies SHA256, copies ffez into a
# user install directory, and adds that directory to PATH when needed. If
# FFmpeg is missing, the script can install it with the system package
# manager after asking, or print other install methods when none is available.
#
# Usage:
#   sh install.sh
#   sh install.sh --version 0.2.0
#   sh install.sh --install-dir "$HOME/.local/bin" --force
#   curl -fsSL https://raw.githubusercontent.com/debangshu919/ffez/main/install.sh | sh

set -eu

REPO_OWNER='debangshu919'
REPO_NAME='ffez'
GITHUB_API_ROOT="https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}"
GITHUB_DOWNLOAD_ROOT="https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/download"
USER_AGENT='ffez-unix-installer'
PATH_MARKER='# Added by ffez installer'

VERSION=''
INSTALL_DIR=''
FORCE=0
TEMP_ROOT=''
PATH_UPDATED=0

usage() {
    cat <<'EOF'
Install ffez on Linux or macOS from a GitHub Release.

Usage:
  install.sh [options]

Options:
  --version VERSION     Release version to install, for example 0.2.0 or v0.2.0.
                        Defaults to the latest GitHub Release.
  --install-dir DIR     Directory that will receive the ffez binary.
                        Defaults to $HOME/.local/bin.
  --force               Skip the FFmpeg prompt and install FFmpeg with the
                        system package manager when it is missing.
  -h, --help            Show this help.
EOF
}

use_color() {
    if [ "${CI:-}" = 'true' ]; then
        return 1
    fi
    if [ -n "${NO_COLOR:-}" ]; then
        return 1
    fi
    if [ -t 1 ]; then
        return 0
    fi
    return 1
}

print_text() {
    printf '%s\n' "$1"
}

print_banner() {
    print_text ''
    if use_color; then
        printf '  \033[36mffez\033[0m\n'
        printf '  \033[36mUnix installer\033[0m\n'
    else
        print_text '  ffez'
        print_text '  Unix installer'
    fi
    print_text ''
}

print_step() {
    if use_color; then
        printf '  \033[36m->\033[0m %s\n' "$1"
    else
        print_text "$1"
    fi
}

print_success() {
    if use_color; then
        printf '  \033[32mok %s\033[0m\n' "$1"
    else
        print_text "$1"
    fi
}

print_failure() {
    if use_color; then
        printf '\033[31m%s\033[0m\n' "$1" >&2
    else
        printf '%s\n' "$1" >&2
    fi
}

print_warning() {
    if use_color; then
        printf '  \033[33m%s\033[0m\n' "$1" >&2
    else
        printf '%s\n' "$1" >&2
    fi
}

die() {
    print_failure "Install failed: $1"
    exit 1
}

cleanup() {
    if [ -n "${TEMP_ROOT}" ] && [ -d "${TEMP_ROOT}" ]; then
        rm -rf "${TEMP_ROOT}"
    fi
}

trap cleanup EXIT
trap 'exit 1' INT TERM HUP

have_cmd() {
    command -v "$1" >/dev/null 2>&1
}

to_lower() {
    printf '%s' "$1" | tr 'A-F' 'a-f'
}

is_hex_sha256() {
    printf '%s' "$1" | grep -Eq '^[A-Fa-f0-9]{64}$'
}

trim() {
    printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

normalize_dir() {
    dir=$1
    while [ "${dir%/}" != "$dir" ] && [ "$dir" != '/' ]; do
        dir=${dir%/}
    done
    printf '%s\n' "$dir"
}

make_temp_dir() {
    if tmp=$(mktemp -d 2>/dev/null); then
        printf '%s\n' "$tmp"
        return 0
    fi
    mktemp -d -t ffez-install
}

github_token() {
    if [ -n "${GITHUB_TOKEN:-}" ]; then
        printf '%s\n' "$GITHUB_TOKEN"
        return 0
    fi
    if [ -n "${GH_TOKEN:-}" ]; then
        printf '%s\n' "$GH_TOKEN"
        return 0
    fi
    return 1
}

download_file() {
    url=$1
    dest=$2
    token=''
    if token=$(github_token); then
        :
    else
        token=''
    fi

    if have_cmd curl; then
        if [ -n "$token" ]; then
            curl -fsSL \
                -A "$USER_AGENT" \
                -H 'Accept: application/vnd.github+json' \
                -H "Authorization: Bearer ${token}" \
                -o "$dest" \
                "$url"
        else
            curl -fsSL \
                -A "$USER_AGENT" \
                -H 'Accept: application/vnd.github+json' \
                -o "$dest" \
                "$url"
        fi
        return $?
    fi

    if have_cmd wget; then
        if [ -n "$token" ]; then
            wget -q \
                -U "$USER_AGENT" \
                --header='Accept: application/vnd.github+json' \
                --header="Authorization: Bearer ${token}" \
                -O "$dest" \
                "$url"
        else
            wget -q \
                -U "$USER_AGENT" \
                --header='Accept: application/vnd.github+json' \
                -O "$dest" \
                "$url"
        fi
        return $?
    fi

    die 'Need curl or wget to download files.'
}

parse_tag_name() {
    file=$1
    tag=$(tr '\n' ' ' < "$file" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    tag=$(trim "$tag")
    if [ -z "$tag" ]; then
        return 1
    fi
    printf '%s\n' "$tag"
}

normalized_tag() {
    requested=$1
    if [ -z "$requested" ]; then
        return 0
    fi
    trimmed=$(trim "$requested")
    case $trimmed in
        v*) printf '%s\n' "$trimmed" ;;
        *) printf 'v%s\n' "$trimmed" ;;
    esac
}

resolve_release_tag() {
    requested=$1
    json_path="${TEMP_ROOT}/release.json"
    normalized=$(normalized_tag "$requested")

    if [ -z "$normalized" ]; then
        uri="${GITHUB_API_ROOT}/releases/latest"
    else
        uri="${GITHUB_API_ROOT}/releases/tags/${normalized}"
    fi

    if ! download_file "$uri" "$json_path"; then
        die "Could not read GitHub release metadata from ${uri}."
    fi

    if ! tag=$(parse_tag_name "$json_path"); then
        die 'GitHub did not return a release tag.'
    fi

    printf '%s\n' "$tag"
}

file_sha256() {
    path=$1
    if have_cmd sha256sum; then
        sha256sum "$path" | cut -d ' ' -f 1
        return 0
    fi
    if have_cmd shasum; then
        shasum -a 256 "$path" | cut -d ' ' -f 1
        return 0
    fi
    die 'Need sha256sum or shasum to verify the download.'
}

expected_sha256() {
    checksum_file=$1
    asset_name=$2

    while IFS= read -r line || [ -n "$line" ]; do
        line=$(trim "$line")
        if [ -z "$line" ]; then
            continue
        fi

        hash=${line%% *}
        rest=${line#"$hash"}
        rest=$(trim "$rest")
        name=${rest#\*}

        if [ "$name" = "$asset_name" ]; then
            if ! is_hex_sha256 "$hash"; then
                die "SHA256SUMS.txt has an invalid hash for ${asset_name}."
            fi
            to_lower "$hash"
            printf '\n'
            return 0
        fi
    done < "$checksum_file"

    die "SHA256SUMS.txt does not contain an entry for ${asset_name}."
}

assert_file_sha256() {
    path=$1
    expected=$2
    actual=$(to_lower "$(file_sha256 "$path")")
    expected=$(to_lower "$expected")
    if [ "$actual" != "$expected" ]; then
        die "SHA256 mismatch for $(basename "$path"). Expected ${expected}, got ${actual}."
    fi
}

is_musl() {
    if [ -f /etc/alpine-release ]; then
        return 0
    fi

    if have_cmd ldd; then
        if ldd --version 2>&1 | grep -qi musl; then
            return 0
        fi
    fi

    for candidate in \
        /lib/ld-musl-x86_64.so.1 \
        /lib/ld-musl-aarch64.so.1 \
        /lib/ld-musl-armhf.so.1 \
        /lib/ld-musl-i386.so.1
    do
        if [ -e "$candidate" ]; then
            return 0
        fi
    done

    return 1
}

detect_os() {
    uname -s
}

detect_target() {
    os=$(detect_os)
    arch=$(uname -m)

    case $os in
        Linux)
            libc='gnu'
            if is_musl; then
                libc='musl'
            fi
            case $arch in
                x86_64 | amd64)
                    printf 'x86_64-unknown-linux-%s\n' "$libc"
                    ;;
                aarch64 | arm64)
                    printf 'aarch64-unknown-linux-%s\n' "$libc"
                    ;;
                armv7l | armv7 | armhf | armv6l)
                    if [ "$libc" = 'musl' ]; then
                        die "Unsupported CPU architecture '${arch}' with musl. ffez Linux ARM builds are available for gnueabihf."
                    fi
                    printf '%s\n' 'armv7-unknown-linux-gnueabihf'
                    ;;
                *)
                    die "Unsupported CPU architecture '${arch}'. ffez Linux builds are available for x86_64, ARM64, and ARMv7."
                    ;;
            esac
            ;;
        Darwin)
            case $arch in
                x86_64)
                    printf '%s\n' 'x86_64-apple-darwin'
                    ;;
                arm64 | aarch64)
                    printf '%s\n' 'aarch64-apple-darwin'
                    ;;
                *)
                    die "Unsupported CPU architecture '${arch}'. ffez macOS builds are available for x86_64 and ARM64."
                    ;;
            esac
            ;;
        MINGW* | MSYS* | CYGWIN* | Windows_NT)
            die 'This installer supports Linux and macOS. On Windows, run install.ps1.'
            ;;
        *)
            die "Unsupported operating system '${os}'. This installer supports Linux and macOS."
            ;;
    esac
}

assert_supported_host() {
    os=$(detect_os)
    case $os in
        Linux | Darwin)
            return 0
            ;;
        MINGW* | MSYS* | CYGWIN* | Windows_NT)
            die 'This installer supports Linux and macOS. On Windows, run install.ps1.'
            ;;
        *)
            die "Unsupported operating system '${os}'. This installer supports Linux and macOS."
            ;;
    esac
}

default_install_dir() {
    if [ -z "${HOME:-}" ]; then
        die 'HOME is not set, so the default install directory cannot be determined.'
    fi
    printf '%s\n' "${HOME}/.local/bin"
}

resolve_install_dir() {
    requested=$1
    if [ -z "$requested" ]; then
        default_install_dir
        return 0
    fi

    case $requested in
        /*)
            normalize_dir "$requested"
            ;;
        *)
            normalize_dir "$(pwd)/${requested}"
            ;;
    esac
}

path_contains() {
    wanted=$(normalize_dir "$1")
    old_ifs=$IFS
    IFS=':'
    # PATH splitting is intentional here.
    # shellcheck disable=SC2086
    set -- ${PATH:-}
    IFS=$old_ifs

    for entry in "$@"; do
        if [ -z "$entry" ]; then
            continue
        fi
        existing=$(normalize_dir "$entry")
        if [ "$existing" = "$wanted" ]; then
            return 0
        fi
    done

    return 1
}

shell_rc_files() {
    if [ -z "${HOME:-}" ]; then
        return 0
    fi

    shell_name=$(basename "${SHELL:-/bin/sh}")
    os=$(detect_os)

    printf '%s\n' "${HOME}/.profile"

    case $shell_name in
        bash)
            printf '%s\n' "${HOME}/.bashrc"
            if [ "$os" = 'Darwin' ]; then
                printf '%s\n' "${HOME}/.bash_profile"
            fi
            ;;
        zsh)
            printf '%s\n' "${HOME}/.zshrc"
            if [ "$os" = 'Darwin' ]; then
                printf '%s\n' "${HOME}/.zprofile"
            fi
            ;;
    esac

    if [ -f "${HOME}/.bashrc" ]; then
        printf '%s\n' "${HOME}/.bashrc"
    fi
    if [ -f "${HOME}/.zshrc" ]; then
        printf '%s\n' "${HOME}/.zshrc"
    fi
    if [ "$os" = 'Darwin' ] && [ -f "${HOME}/.zprofile" ]; then
        printf '%s\n' "${HOME}/.zprofile"
    fi
    if [ "$os" = 'Darwin' ] && [ -f "${HOME}/.bash_profile" ]; then
        printf '%s\n' "${HOME}/.bash_profile"
    fi
}

unique_lines() {
    awk 'NF && !seen[$0]++'
}

rc_file_mentions_dir() {
    rc_file=$1
    dir=$2

    if [ ! -f "$rc_file" ]; then
        return 1
    fi
    if grep -F "$dir" "$rc_file" >/dev/null 2>&1; then
        return 0
    fi

    case $dir in
        "${HOME}"/*)
            rel=${dir#"${HOME}"/}
            if grep -F "\$HOME/${rel}" "$rc_file" >/dev/null 2>&1; then
                return 0
            fi
            if grep -F "${HOME}/${rel}" "$rc_file" >/dev/null 2>&1; then
                return 0
            fi
            ;;
    esac

    return 1
}

rc_files_contain_dir() {
    dir=$1
    found=''
    rc_list=$(shell_rc_files | unique_lines)
    old_ifs=$IFS
    IFS='
'
    # Intentional newline splitting of the rc file list.
    # shellcheck disable=SC2086
    set -- $rc_list
    IFS=$old_ifs

    for rc_file in "$@"; do
        if rc_file_mentions_dir "$rc_file" "$dir"; then
            found='yes'
            break
        fi
    done

    [ "$found" = 'yes' ]
}

path_export_line() {
    dir=$1
    case $dir in
        "${HOME}"/*)
            # The rc file should expand HOME and PATH when the shell starts.
            # shellcheck disable=SC2016
            printf 'export PATH="$HOME/%s:$PATH"\n' "${dir#"${HOME}"/}"
            ;;
        *)
            # shellcheck disable=SC2016
            printf 'export PATH="%s:$PATH"\n' "$dir"
            ;;
    esac
}

append_path_to_rc_file() {
    rc_file=$1
    dir=$2

    rc_dir=$(dirname "$rc_file")
    if [ ! -d "$rc_dir" ]; then
        mkdir -p "$rc_dir"
    fi

    if rc_file_mentions_dir "$rc_file" "$dir"; then
        return 1
    fi

    {
        printf '\n%s\n' "$PATH_MARKER"
        path_export_line "$dir"
    } >> "$rc_file"

    return 0
}

add_user_path_directory() {
    dir=$(normalize_dir "$1")
    updated=1

    if path_contains "$dir"; then
        PATH_UPDATED=0
        return 0
    fi

    rc_list=$(shell_rc_files | unique_lines)
    old_ifs=$IFS
    IFS='
'
    # Intentional newline splitting of the rc file list.
    # shellcheck disable=SC2086
    set -- $rc_list
    IFS=$old_ifs

    for rc_file in "$@"; do
        if append_path_to_rc_file "$rc_file" "$dir"; then
            updated=0
        fi
    done

    PATH="${dir}:${PATH:-}"
    export PATH

    if [ "$updated" -eq 0 ]; then
        PATH_UPDATED=1
    else
        PATH_UPDATED=0
    fi
}

extracted_binary() {
    extract_root=$1
    binary=$(find "$extract_root" -type f -name ffez | head -n 1)
    if [ -z "$binary" ] || [ ! -f "$binary" ]; then
        die 'The release archive did not contain ffez.'
    fi
    printf '%s\n' "$binary"
}

refresh_tool_path() {
    prefix=''
    if have_cmd brew; then
        prefix=$(brew --prefix 2>/dev/null || true)
        if [ -n "$prefix" ] && [ -d "${prefix}/bin" ]; then
            PATH="${prefix}/bin:${PATH:-}"
        fi
    fi

    for dir in /opt/homebrew/bin /usr/local/bin /home/linuxbrew/.linuxbrew/bin; do
        if [ -d "$dir" ]; then
            PATH="${dir}:${PATH:-}"
        fi
    done

    export PATH
}

ffmpeg_ready() {
    have_cmd ffmpeg && have_cmd ffprobe
}

can_prompt() {
    if [ "${CI:-}" = 'true' ]; then
        return 1
    fi
    if [ -t 0 ]; then
        return 0
    fi
    if [ -r /dev/tty ] && [ -w /dev/tty ]; then
        return 0
    fi
    return 1
}

read_yes_no() {
    prompt=$1
    answer=''

    if ! can_prompt; then
        return 1
    fi

    if [ -t 0 ]; then
        printf '%s' "$prompt"
        if ! read -r answer; then
            return 1
        fi
    else
        printf '%s' "$prompt" >/dev/tty
        if ! read -r answer </dev/tty; then
            return 1
        fi
    fi

    answer=$(trim "$answer")
    case $answer in
        '' | y | Y | yes | YES | Yes)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

run_privileged() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
        return $?
    fi
    if have_cmd sudo; then
        sudo "$@"
        return $?
    fi
    "$@"
}

detect_package_manager() {
    os=$(detect_os)

    if [ "$os" = 'Darwin' ]; then
        if have_cmd brew; then
            printf '%s\n' 'brew'
            return 0
        fi
        return 1
    fi

    if have_cmd apt-get; then
        printf '%s\n' 'apt-get'
        return 0
    fi
    if have_cmd dnf; then
        printf '%s\n' 'dnf'
        return 0
    fi
    if have_cmd yum; then
        printf '%s\n' 'yum'
        return 0
    fi
    if have_cmd pacman; then
        printf '%s\n' 'pacman'
        return 0
    fi
    if have_cmd apk; then
        printf '%s\n' 'apk'
        return 0
    fi
    if have_cmd zypper; then
        printf '%s\n' 'zypper'
        return 0
    fi
    if have_cmd brew; then
        printf '%s\n' 'brew'
        return 0
    fi

    return 1
}

print_ffmpeg_fallback() {
    os=$(detect_os)
    print_warning 'ffez needs ffmpeg and ffprobe on PATH.'
    print_text '  Install FFmpeg with one of these methods:'

    if [ "$os" = 'Darwin' ]; then
        print_text '    Homebrew: brew install ffmpeg'
        print_text '    Manual:   https://ffmpeg.org/download.html'
        return 0
    fi

    print_text '    Debian/Ubuntu: sudo apt-get install ffmpeg'
    print_text '    Fedora:        sudo dnf install ffmpeg'
    print_text '    Arch:          sudo pacman -S ffmpeg'
    print_text '    Alpine:        sudo apk add ffmpeg'
    print_text '    openSUSE:      sudo zypper install ffmpeg'
    print_text '    Homebrew:      brew install ffmpeg'
    print_text '    Manual:        https://ffmpeg.org/download.html'
}

install_ffmpeg_with_manager() {
    manager=$1
    print_step "Installing FFmpeg with ${manager}..."

    case $manager in
        brew)
            brew install ffmpeg
            ;;
        apt-get)
            run_privileged apt-get update
            run_privileged apt-get install -y ffmpeg
            ;;
        dnf)
            run_privileged dnf install -y ffmpeg
            ;;
        yum)
            run_privileged yum install -y ffmpeg
            ;;
        pacman)
            run_privileged pacman -Sy --noconfirm ffmpeg
            ;;
        apk)
            run_privileged apk add ffmpeg
            ;;
        zypper)
            run_privileged zypper install -y ffmpeg
            ;;
        *)
            die "Unsupported package manager '${manager}'."
            ;;
    esac
}

install_ffmpeg_if_needed() {
    skip_prompt=$1

    if ffmpeg_ready; then
        print_success 'FFmpeg and ffprobe are already on PATH.'
        return 0
    fi

    manager=''
    if manager=$(detect_package_manager); then
        :
    else
        manager=''
    fi

    if [ -z "$manager" ]; then
        print_ffmpeg_fallback
        return 0
    fi

    should_install=$skip_prompt
    if [ "$should_install" -ne 1 ]; then
        if read_yes_no "FFmpeg was not found. Install it with ${manager}? [Y/n] "; then
            should_install=1
        else
            should_install=0
        fi
    fi

    if [ "$should_install" -ne 1 ]; then
        print_ffmpeg_fallback
        return 0
    fi

    set +e
    install_ffmpeg_with_manager "$manager"
    ffmpeg_status=$?
    set -e
    if [ "$ffmpeg_status" -ne 0 ]; then
        print_warning "${manager} could not install FFmpeg."
        print_ffmpeg_fallback
        return 0
    fi

    hash -r 2>/dev/null || true
    refresh_tool_path

    if ffmpeg_ready; then
        print_success 'FFmpeg and ffprobe are now available.'
    else
        print_warning "${manager} finished, but ffmpeg or ffprobe is still missing from PATH. Open a new terminal, or use another install method."
        print_ffmpeg_fallback
    fi
}

parse_args() {
    while [ $# -gt 0 ]; do
        case $1 in
            -h | --help)
                usage
                exit 0
                ;;
            --force)
                FORCE=1
                shift
                ;;
            --version)
                if [ $# -lt 2 ]; then
                    die '--version requires a value.'
                fi
                VERSION=$2
                shift 2
                ;;
            --version=*)
                VERSION=${1#--version=}
                shift
                ;;
            --install-dir)
                if [ $# -lt 2 ]; then
                    die '--install-dir requires a value.'
                fi
                INSTALL_DIR=$2
                shift 2
                ;;
            --install-dir=*)
                INSTALL_DIR=${1#--install-dir=}
                shift
                ;;
            --)
                shift
                break
                ;;
            -*)
                die "Unknown option '$1'."
                ;;
            *)
                die "Unexpected argument '$1'."
                ;;
        esac
    done
}

main() {
    parse_args "$@"
    assert_supported_host

    if ! have_cmd tar; then
        die 'Need tar to extract the release archive.'
    fi
    if ! have_cmd curl && ! have_cmd wget; then
        die 'Need curl or wget to download files.'
    fi

    target=$(detect_target)
    resolved_install_dir=$(resolve_install_dir "$INSTALL_DIR")

    TEMP_ROOT=$(make_temp_dir)
    tag=$(resolve_release_tag "$VERSION")
    asset_name="ffez-${tag}-${target}.tar.gz"
    download_root="${GITHUB_DOWNLOAD_ROOT}/${tag}"
    archive_uri="${download_root}/${asset_name}"
    checksum_uri="${download_root}/SHA256SUMS.txt"

    print_banner
    print_step "Installing ffez ${tag} for ${target}"

    archive_path="${TEMP_ROOT}/${asset_name}"
    checksum_path="${TEMP_ROOT}/SHA256SUMS.txt"
    extract_root="${TEMP_ROOT}/extract"

    print_step "Downloading ${asset_name}"
    if ! download_file "$archive_uri" "$archive_path"; then
        die "Download failed: ${archive_uri}."
    fi
    if ! download_file "$checksum_uri" "$checksum_path"; then
        die "Download failed: ${checksum_uri}."
    fi
    if [ ! -f "$archive_path" ]; then
        die "Download did not create ${archive_path}."
    fi

    print_step 'Verifying SHA256 checksum'
    expected_hash=$(expected_sha256 "$checksum_path" "$asset_name")
    assert_file_sha256 "$archive_path" "$expected_hash"
    print_success 'SHA256 checksum matched'

    print_step 'Extracting ffez'
    mkdir -p "$extract_root"
    tar -xzf "$archive_path" -C "$extract_root"
    binary_path=$(extracted_binary "$extract_root")

    mkdir -p "$resolved_install_dir"
    destination_binary="${resolved_install_dir}/ffez"
    cp "$binary_path" "$destination_binary"
    chmod 755 "$destination_binary"
    print_success "Installed ${destination_binary}"

    if path_contains "$resolved_install_dir" || rc_files_contain_dir "$resolved_install_dir"; then
        PATH_UPDATED=0
        print_step "${resolved_install_dir} is already on PATH."
        if ! path_contains "$resolved_install_dir"; then
            PATH="${resolved_install_dir}:${PATH:-}"
            export PATH
        fi
    else
        add_user_path_directory "$resolved_install_dir"
        if [ "$PATH_UPDATED" -eq 1 ]; then
            print_success "Added ${resolved_install_dir} to PATH."
        else
            print_step "${resolved_install_dir} is already on PATH."
        fi
    fi

    install_ffmpeg_if_needed "$FORCE"

    print_step 'Installed version:'
    if ! "$destination_binary" --version; then
        die "ffez --version failed."
    fi

    if [ "$PATH_UPDATED" -eq 1 ]; then
        print_step 'Open a new terminal so other windows pick up the PATH change.'
    fi

    print_success 'ffez is ready.'
    if use_color; then
        printf '     \033[36mRun: ffez --help\033[0m\n'
    else
        print_text '     Run: ffez --help'
    fi
    print_text ''
}

main "$@"
