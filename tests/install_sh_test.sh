#!/bin/sh

# Tests for install.sh. Run from the repository root:
#   sh tests/install_sh_test.sh
#   FFEZ_INSTALL_TEST_TAG=force sh tests/install_sh_test.sh

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "${SCRIPT_DIR}/.." && pwd)
INSTALLER="${REPO_ROOT}/install.sh"
PINNED_VERSION='0.2.0'
TEST_TAG=${FFEZ_INSTALL_TEST_TAG:-core}

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
WORK_ROOT=''
ORIGINAL_HOME=${HOME:-}
ORIGINAL_PATH=${PATH:-}
ORIGINAL_SHELL=${SHELL:-}

# Invoked by the EXIT trap.
# shellcheck disable=SC2329
cleanup_tests() {
    HOME=$ORIGINAL_HOME
    PATH=$ORIGINAL_PATH
    SHELL=$ORIGINAL_SHELL
    export HOME PATH SHELL

    if [ -n "${WORK_ROOT}" ] && [ -d "${WORK_ROOT}" ]; then
        rm -rf "${WORK_ROOT}"
    fi
}

trap cleanup_tests EXIT
trap 'exit 1' INT TERM HUP

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

pass() {
    printf 'PASS: %s\n' "$1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

skip() {
    printf 'SKIP: %s\n' "$1"
    SKIP_COUNT=$((SKIP_COUNT + 1))
}

assert_contains() {
    haystack=$1
    needle=$2
    message=$3
    case $haystack in
        *"$needle"*)
            return 0
            ;;
        *)
            fail "${message}: expected to find '${needle}'"
            return 1
            ;;
    esac
}

assert_not_contains() {
    haystack=$1
    needle=$2
    message=$3
    case $haystack in
        *"$needle"*)
            fail "${message}: did not expect to find '${needle}'"
            return 1
            ;;
        *)
            return 0
            ;;
    esac
}

assert_file_exists() {
    path=$1
    message=$2
    if [ -f "$path" ]; then
        return 0
    fi
    fail "${message}: missing ${path}"
    return 1
}

assert_file_missing() {
    path=$1
    message=$2
    if [ ! -e "$path" ]; then
        return 0
    fi
    fail "${message}: unexpected ${path}"
    return 1
}

count_rc_mentions() {
    dir=$1
    count=0
    for rc_file in "${HOME}/.profile" "${HOME}/.bashrc" "${HOME}/.zshrc" "${HOME}/.zprofile" "${HOME}/.bash_profile"; do
        if [ -f "$rc_file" ]; then
            matches=$(grep -F -c "$dir" "$rc_file" || true)
            rel=''
            case $dir in
                "${HOME}"/*)
                    rel=${dir#"${HOME}"/}
                    home_matches=$(grep -F -c "\$HOME/${rel}" "$rc_file" || true)
                    matches=$((matches + home_matches))
                    ;;
            esac
            count=$((count + matches))
        fi
    done
    printf '%s\n' "$count"
}

command_path() {
    command -v "$1" 2>/dev/null || true
}

link_command() {
    name=$1
    dest_dir=$2
    src=$(command_path "$name")
    if [ -z "$src" ]; then
        return 0
    fi
    if [ ! -e "${dest_dir}/${name}" ]; then
        ln -s "$src" "${dest_dir}/${name}"
    fi
}

is_excluded_name() {
    name=$1
    shift
    for excluded in "$@"; do
        if [ "$name" = "$excluded" ]; then
            return 0
        fi
    done
    return 1
}

build_path_without() {
    dest_dir=$1
    shift
    mkdir -p "$dest_dir"

    # Keep the tools install.sh needs, minus the commands under test.
    for name in \
        awk basename bash cat chmod cp curl cut dash dirname env find grep \
        gzip head id ln ls mkdir mktemp mv rm sed sh sha256sum shasum tar \
        tr uname wget which xargs
    do
        if ! is_excluded_name "$name" "$@"; then
            link_command "$name" "$dest_dir"
        fi
    done

    printf '%s\n' "$dest_dir"
}

build_path_hiding() {
    dest_dir=$1
    shift
    mkdir -p "$dest_dir"

    old_ifs=$IFS
    IFS=':'
    # shellcheck disable=SC2086
    set -- $ORIGINAL_PATH
    IFS=$old_ifs

    for entry in "$@"; do
        if [ -z "$entry" ] || [ ! -d "$entry" ]; then
            continue
        fi
        for file in "$entry"/*; do
            if [ ! -e "$file" ]; then
                continue
            fi
            name=$(basename "$file")
            # Homebrew derives its prefix from the brew executable path, so the
            # real brew binary must stay on PATH instead of a temp symlink.
            if is_excluded_name "$name" ffmpeg ffprobe brew; then
                continue
            fi
            if [ ! -e "${dest_dir}/${name}" ]; then
                ln -s "$file" "${dest_dir}/${name}"
            fi
        done
    done

    brew_bin=$(PATH=$ORIGINAL_PATH command -v brew 2>/dev/null || true)
    if [ -n "$brew_bin" ]; then
        cat > "${dest_dir}/brew" <<EOF
#!/bin/sh
exec "${brew_bin}" "\$@"
EOF
        chmod 755 "${dest_dir}/brew"
    fi

    printf '%s\n' "$dest_dir"
}

prepare_home() {
    HOME="${WORK_ROOT}/home-$1"
    mkdir -p "$HOME"
    SHELL='/bin/bash'
    PATH=$ORIGINAL_PATH
    export HOME SHELL PATH
}

run_installer() {
    expect_failure=$1
    shift

    set +e
    output=$(
        CI=true \
        HOME="$HOME" \
        PATH="$PATH" \
        SHELL="$SHELL" \
        GITHUB_TOKEN="${GITHUB_TOKEN:-}" \
        GH_TOKEN="${GH_TOKEN:-}" \
        sh "$INSTALLER" "$@" 2>&1
    )
    status=$?
    set -e

    if [ "$expect_failure" -eq 1 ]; then
        if [ "$status" -eq 0 ]; then
            fail "installer succeeded but a failure was expected
${output}"
            return 1
        fi
    elif [ "$status" -ne 0 ]; then
        fail "installer failed with exit code ${status}
${output}"
        return 1
    fi

    printf '%s\n' "$output"
    return 0
}

run_core_tests() {
    prepare_home 'unknown-version'
    install_dir="${WORK_ROOT}/unknown-version"
    if output=$(run_installer 1 --version 9.9.9 --install-dir "$install_dir"); then
        if assert_contains "$output" 'Install failed:' 'unknown version'; then
            if assert_file_missing "${install_dir}/ffez" 'unknown version'; then
                pass 'fails for an unknown version and does not install a binary'
            fi
        fi
    fi

    prepare_home 'latest'
    install_dir="${WORK_ROOT}/latest"
    if output=$(run_installer 0 --install-dir "$install_dir"); then
        if assert_contains "$output" 'Installing ffez v' 'latest release'; then
            if assert_file_exists "${install_dir}/ffez" 'latest release'; then
                version_output=$("${install_dir}/ffez" --version)
                if assert_contains "$version_output" 'ffez ' 'latest release version'; then
                    mentions=$(count_rc_mentions "$install_dir")
                    if [ "$mentions" -ge 1 ]; then
                        pass 'installs the latest release into a custom directory'
                    else
                        fail 'latest release: install directory was not added to shell startup files'
                    fi
                fi
            fi
        fi
    fi

    prepare_home 'pinned-plain'
    install_dir="${WORK_ROOT}/pinned-plain"
    if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir"); then
        version_output=$("${install_dir}/ffez" --version)
        if assert_contains "$version_output" "ffez ${PINNED_VERSION}" 'pinned plain version'; then
            pass 'accepts a pinned version without a v prefix'
        fi
    fi

    prepare_home 'pinned-tag'
    install_dir="${WORK_ROOT}/pinned-tag"
    if output=$(run_installer 0 --version "v${PINNED_VERSION}" --install-dir "$install_dir"); then
        version_output=$("${install_dir}/ffez" --version)
        if assert_contains "$version_output" "ffez ${PINNED_VERSION}" 'pinned tag version'; then
            pass 'accepts a pinned version with a v prefix'
        fi
    fi

    prepare_home 'reinstall'
    install_dir="${WORK_ROOT}/reinstall"
    if run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir" >/dev/null; then
        first_mentions=$(count_rc_mentions "$install_dir")
        if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir"); then
            if assert_contains "$output" 'already on PATH' 'reinstall'; then
                mentions=$(count_rc_mentions "$install_dir")
                if [ "$first_mentions" -ge 1 ] && [ "$mentions" -eq "$first_mentions" ]; then
                    if assert_file_exists "${install_dir}/ffez" 'reinstall'; then
                        pass 'reinstalls into the same directory without duplicating PATH'
                    fi
                else
                    fail "reinstall: PATH mentions changed from ${first_mentions} to ${mentions}"
                fi
            fi
        fi
    fi

    prepare_home 'default-dir'
    if output=$(run_installer 0 --version "$PINNED_VERSION"); then
        default_dir="${HOME}/.local/bin"
        if assert_file_exists "${default_dir}/ffez" 'default install dir'; then
            mentions=$(count_rc_mentions "$default_dir")
            if [ "$mentions" -ge 1 ]; then
                pass 'installs into the default user directory when --install-dir is omitted'
            else
                fail 'default install dir: PATH entry was not written to shell startup files'
            fi
        fi
    fi

    prepare_home 'ffmpeg-present'
    install_dir="${WORK_ROOT}/ffmpeg-present"
    if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir"); then
        if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
            if assert_contains "$output" 'FFmpeg and ffprobe are already on PATH' 'ffmpeg present'; then
                if assert_not_contains "$output" 'sudo apt-get install ffmpeg' 'ffmpeg present'; then
                    pass 'skips FFmpeg setup when ffmpeg and ffprobe are already on PATH'
                fi
            fi
        else
            skip 'skips FFmpeg setup when ffmpeg and ffprobe are already on PATH'
        fi
    fi

    prepare_home 'ffmpeg-missing'
    install_dir="${WORK_ROOT}/ffmpeg-missing"
    hidden_path=$(build_path_without "${WORK_ROOT}/bin-no-ffmpeg" ffmpeg ffprobe)
    PATH=$hidden_path
    export PATH
    if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir"); then
        PATH=$ORIGINAL_PATH
        export PATH
        if assert_file_exists "${install_dir}/ffez" 'ffmpeg missing'; then
            if assert_contains "$output" 'ffez needs ffmpeg and ffprobe on PATH' 'ffmpeg missing'; then
                os=$(uname -s)
                if [ "$os" = 'Darwin' ]; then
                    if assert_contains "$output" 'brew install ffmpeg' 'ffmpeg missing'; then
                        pass 'prints other FFmpeg install methods when FFmpeg is missing in CI'
                    fi
                else
                    if assert_contains "$output" 'sudo apt-get install ffmpeg' 'ffmpeg missing'; then
                        if assert_contains "$output" 'sudo dnf install ffmpeg' 'ffmpeg missing'; then
                            if assert_contains "$output" 'https://ffmpeg.org/download.html' 'ffmpeg missing'; then
                                pass 'prints other FFmpeg install methods when FFmpeg is missing in CI'
                            fi
                        fi
                    fi
                fi
            fi
        fi
    else
        PATH=$ORIGINAL_PATH
        export PATH
    fi

    prepare_home 'pkg-missing'
    install_dir="${WORK_ROOT}/pkg-missing"
    hidden_path=$(build_path_without "${WORK_ROOT}/bin-no-pkg" ffmpeg ffprobe apt-get dnf yum pacman apk zypper brew)
    PATH=$hidden_path
    export PATH
    if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir"); then
        PATH=$ORIGINAL_PATH
        export PATH
        if assert_file_exists "${install_dir}/ffez" 'package manager missing'; then
            os=$(uname -s)
            if [ "$os" = 'Darwin' ]; then
                if assert_contains "$output" 'brew install ffmpeg' 'package manager missing'; then
                    if assert_not_contains "$output" 'Installing FFmpeg with' 'package manager missing'; then
                        pass 'prints other FFmpeg install methods when the package manager is missing'
                    fi
                fi
            else
                if assert_contains "$output" 'sudo apt-get install ffmpeg' 'package manager missing'; then
                    if assert_contains "$output" 'https://ffmpeg.org/download.html' 'package manager missing'; then
                        if assert_not_contains "$output" 'Installing FFmpeg with' 'package manager missing'; then
                            pass 'prints other FFmpeg install methods when the package manager is missing'
                        fi
                    fi
                fi
            fi
        fi
    else
        PATH=$ORIGINAL_PATH
        export PATH
    fi

    prepare_home 'help'
    if output=$(run_installer 0 --help); then
        if assert_contains "$output" '--install-dir' 'help'; then
            if assert_contains "$output" '--force' 'help'; then
                pass 'prints help'
            fi
        fi
    fi

    prepare_home 'unknown-flag'
    if output=$(run_installer 1 --not-a-real-flag); then
        if assert_contains "$output" 'Install failed:' 'unknown flag'; then
            pass 'fails for an unknown flag'
        fi
    fi
}

run_force_tests() {
    os=$(uname -s)
    manager=''
    if [ "$os" = 'Darwin' ]; then
        if command -v brew >/dev/null 2>&1; then
            manager='brew'
        fi
    elif command -v apt-get >/dev/null 2>&1; then
        manager='apt-get'
    elif command -v dnf >/dev/null 2>&1; then
        manager='dnf'
    elif command -v brew >/dev/null 2>&1; then
        manager='brew'
    fi

    if [ -z "$manager" ]; then
        skip 'installs FFmpeg with the system package manager when --force is set and FFmpeg is missing'
        return 0
    fi

    # Keep the real HOME so Homebrew and other package managers can find their
    # caches and prefixes. A fake HOME is enough for the core PATH tests.
    HOME=$ORIGINAL_HOME
    SHELL=${ORIGINAL_SHELL:-/bin/bash}
    export HOME SHELL

    for rc_name in .profile .bashrc .zshrc .zprofile .bash_profile; do
        if [ -f "${ORIGINAL_HOME}/${rc_name}" ]; then
            cp "${ORIGINAL_HOME}/${rc_name}" "${WORK_ROOT}/rc-backup-${rc_name}"
        fi
    done

    install_dir="${WORK_ROOT}/ffmpeg-force"
    hidden_path=$(build_path_hiding "${WORK_ROOT}/bin-force")
    PATH=$hidden_path
    export PATH

    if output=$(run_installer 0 --version "$PINNED_VERSION" --install-dir "$install_dir" --force); then
        PATH=$ORIGINAL_PATH
        if [ -x /opt/homebrew/bin/ffmpeg ]; then
            PATH="/opt/homebrew/bin:${PATH}"
        fi
        if [ -x /usr/local/bin/ffmpeg ]; then
            PATH="/usr/local/bin:${PATH}"
        fi
        export PATH
        if assert_contains "$output" "Installing FFmpeg with ${manager}" 'force ffmpeg'; then
            if assert_file_exists "${install_dir}/ffez" 'force ffmpeg'; then
                if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
                    pass 'installs FFmpeg with the system package manager when --force is set and FFmpeg is missing'
                else
                    fail "force ffmpeg: ffmpeg or ffprobe is still missing after --force
${output}"
                fi
            fi
        fi
    else
        PATH=$ORIGINAL_PATH
        export PATH
        fail "force ffmpeg: installer failed
${output}"
    fi

    for rc_name in .profile .bashrc .zshrc .zprofile .bash_profile; do
        if [ -f "${WORK_ROOT}/rc-backup-${rc_name}" ]; then
            cp "${WORK_ROOT}/rc-backup-${rc_name}" "${ORIGINAL_HOME}/${rc_name}"
        elif [ -f "${ORIGINAL_HOME}/${rc_name}" ]; then
            rm -f "${ORIGINAL_HOME}/${rc_name}"
        fi
    done
}

if [ ! -f "$INSTALLER" ]; then
    printf 'Installer not found: %s\n' "$INSTALLER" >&2
    exit 1
fi

if ! command -v mktemp >/dev/null 2>&1; then
    printf 'Need mktemp to run installer tests.\n' >&2
    exit 1
fi

WORK_ROOT=$(mktemp -d 2>/dev/null || mktemp -d -t ffez-install-tests)
chmod 755 "$INSTALLER" || true

printf 'Running install.sh tests (%s)\n' "$TEST_TAG"

case $TEST_TAG in
    core)
        run_core_tests
        ;;
    force)
        run_force_tests
        ;;
    all)
        run_core_tests
        run_force_tests
        ;;
    *)
        printf 'Unknown FFEZ_INSTALL_TEST_TAG: %s\n' "$TEST_TAG" >&2
        exit 1
        ;;
esac

printf '\n%s passed, %s failed, %s skipped\n' "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT"

if [ "$FAIL_COUNT" -ne 0 ]; then
    exit 1
fi

if [ "$PASS_COUNT" -eq 0 ]; then
    printf 'No tests ran.\n' >&2
    exit 1
fi

exit 0
