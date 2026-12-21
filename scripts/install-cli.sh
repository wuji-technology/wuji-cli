#!/bin/sh
set -u

# "latest" 从最新正式 Release 的 SHA256SUMS 解析。
# 设 VERSION=x.y.z 或 vX.Y.Z 可指定具体版本。
VERSION="${VERSION:-latest}"
GITHUB_REPO="${GITHUB_REPO:-wuji-technology/wuji-cli}"

BINARY_NAME="wuji"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"

info()  { printf "\033[36m[INFO]\033[0m %s\n" "$*"; }
warn()  { printf "\033[33m[WARN]\033[0m %s\n" "$*"; }
error() { printf "\033[31m[ERROR]\033[0m %s\n" "$*" >&2; exit 1; }
success() { printf "\033[32m[SUCCESS]\033[0m %s\n" "$*"; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || error "need '$1'"; }

# 在 /dev/tty 上询问，默认答案为 yes；返回 0（是）或 1（否）。
# 没有控制终端时（管道 / CI / 容器）静默返回。
prompt_yesno() {
    ( : < /dev/tty ) 2>/dev/null || return 1
    printf "\033[36m[INFO]\033[0m %s [Y/n] " "$1" > /dev/tty
    IFS= read -r _reply < /dev/tty || return 1
    case "$_reply" in
        [nN]|[nN][oO]) return 1 ;;
        *)             return 0 ;;
    esac
}

# 从公开仓下载并执行 install-skills.sh
install_skills() {
    SKILLS_URL="https://raw.githubusercontent.com/${GITHUB_REPO}/main/scripts/install-skills.sh"
    _tmpfile=$(mktemp) || { warn "cannot create temp file"; return; }

    if command -v curl >/dev/null 2>&1; then
        curl -fsSL -o "$_tmpfile" "$SKILLS_URL" || { warn "skills download failed, skipping"; rm -f "$_tmpfile"; return; }
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$_tmpfile" "$SKILLS_URL" || { warn "skills download failed, skipping"; rm -f "$_tmpfile"; return; }
    else
        rm -f "$_tmpfile"
        warn "need curl or wget to install skills, skipping"
        return
    fi

    [ -s "$_tmpfile" ] || { warn "skills download empty, skipping"; rm -f "$_tmpfile"; return; }

    GITHUB_REPO="$GITHUB_REPO" VERSION="$VERSION" sh "$_tmpfile" || warn "skills installation failed, skipping"
    rm -f "$_tmpfile"
}

# 检查安装目录是否在 PATH 中，不在则追加到 shell 配置文件
ensure_path() {
    case ":$PATH:" in
        *:"$1":*) return 0 ;;
    esac

    target=""
    case "${SHELL:-}" in
        */zsh) target="$HOME/.zshrc" ;;
        */bash)
            if [ "$(uname -s)" = "Darwin" ]; then
                target="$HOME/.bash_profile"
            else
                target="$HOME/.bashrc"
            fi
            ;;
        *) target="$HOME/.profile" ;;
    esac

    # 如果目标文件不存在，但存在其它已有的 profile 文件，优先沿用已有配置
    if [ ! -f "$target" ]; then
        if [ -f "$HOME/.profile" ]; then
            target="$HOME/.profile"
        elif [ -f "$HOME/.bashrc" ]; then
            target="$HOME/.bashrc"
        elif [ -f "$HOME/.bash_profile" ]; then
            target="$HOME/.bash_profile"
        elif [ -f "$HOME/.zshrc" ]; then
            target="$HOME/.zshrc"
        else
            touch "$target"
        fi
    fi

    line="export PATH=\"$1:\$PATH\""
    if ! grep -qF "$1" "$target"; then
        echo "" >> "$target"
        echo "$line" >> "$target"
    fi

    info "added $1 to PATH ($target)"
    info "run 'source $target' or restart your shell to apply"
}

# 探测本机对应的 release 目标三元组。
detect_target() {
    os=$(uname -s)
    arch=$(uname -m)
    case "$os:$arch" in
        Linux:x86_64|Linux:amd64)   echo "x86_64-unknown-linux-gnu" ;;
        Linux:aarch64|Linux:arm64)  echo "aarch64-unknown-linux-gnu" ;;
        Darwin:aarch64|Darwin:arm64) echo "aarch64-apple-darwin" ;;
        Darwin:x86_64|Darwin:amd64)
            # 在 Apple Silicon 上，sysctl.proc_translated 为 1 表示进程处于 Rosetta 翻译模式
            if [ "$(sysctl -in sysctl.proc_translated 2>/dev/null)" = "1" ]; then
                echo "aarch64-apple-darwin"
            else
                error "WUJI CLI currently only supports Apple Silicon (arm64) on macOS"
            fi
            ;;
        *) error "unsupported platform: $os/$arch" ;;
    esac
}

# 下载文件（用单行进度条替代默认的统计表输出）
download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fL --progress-bar "$1" -o "$2"
    else
        wget -q --show-progress -O "$2" "$1"
    fi
}

# 仅安装 Skills 时解析版本；安装 CLI 时要求目标归档有唯一摘要。
read_sha256sums() {
    LC_ALL=C awk -v version="$VERSION" -v suffix="_${TARGET:-}.tar.gz" -v skip_cli="${WUJI_SKIP_CLI:-}" '
        {
            sub(/\r$/, "")
            if (NF != 2 || length($1) != 64 || $1 !~ /^[0-9a-fA-F]+$/) next
            if (!match($2, /^wuji_[0-9]+\.[0-9]+\.[0-9]+_/)) next
            found = substr($2, 6, RLENGTH - 6)
            if (version != "latest" && version != found) next
            if (skip_cli == "1") {
                if (resolved != "" && resolved != found) invalid = 1
            } else {
                if ($2 != "wuji_" found suffix) next
                if (resolved != "") invalid = 1
            }
            resolved = found
            digest = tolower($1)
        }
        END {
            if (invalid || resolved == "") exit 1
            print resolved, digest
        }
    ' "$1"
}

verify_sha256() {
    file="$1"
    asset="$2"
    expected="$3"

    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum "$file" | awk '{print $1}')
    elif command -v shasum >/dev/null 2>&1; then
        actual=$(shasum -a 256 "$file" | awk '{print $1}')
    else
        error "need sha256sum or shasum to verify $asset"
    fi
    if [ "$actual" != "$expected" ]; then
        error "sha256 mismatch for $asset: expected $expected, got $actual (corrupted download, please retry the installation)"
    fi
    info "sha256 verified: $actual"
}

# 解析 Release 清单；成功时设置 VERSION / EXPECTED_HASH。
# 默认失败即退出；传入 soft 时失败仅告警并返回 1，由调用方决定是否跳过。
resolve_release_entry() {
    soft="${1:-}"
    _resolve_fail() {
        if [ "$soft" = soft ]; then
            warn "$1"
            return 1
        fi
        error "$1"
    }
    command -v mktemp >/dev/null 2>&1 || _resolve_fail "need mktemp" || return 1
    { command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; } || _resolve_fail "need curl or wget" || return 1
    case "$VERSION" in
        latest) release_path=latest/download ;;
        *) release_path="download/v$VERSION" ;;
    esac
    TMP_DIR=$(mktemp -d) || _resolve_fail "cannot create temporary directory" || return 1
    trap 'rm -rf "$TMP_DIR"' EXIT
    sums_url="https://github.com/${GITHUB_REPO}/releases/$release_path/SHA256SUMS"
    download "$sums_url" "$TMP_DIR/SHA256SUMS" || _resolve_fail "cannot download SHA256SUMS for $VERSION from $GITHUB_REPO; check your network connection or choose a published version with a checksum file" || return 1
    entry=$(read_sha256sums "$TMP_DIR/SHA256SUMS") || _resolve_fail "SHA256SUMS has no unique valid entry for $VERSION${TARGET:+ ($TARGET)}" || return 1
    if [ "$VERSION" = latest ]; then
        info "latest version: ${entry%% *}"
    fi
    VERSION="${entry%% *}"
    EXPECTED_HASH="${entry#* }"
}

main() {

    if [ "${WUJI_SKIP_CLI:-}" != "1" ] || [ "${WUJI_SKIP_SKILLS:-}" != "1" ]; then
        if [ "$VERSION" != latest ]; then
            case "$VERSION" in [vV]*) VERSION=${VERSION#?} ;; esac
            case "$VERSION" in *[!0-9.]*) error "invalid VERSION '$VERSION' (expected X.Y.Z, vX.Y.Z, or 'latest')" ;; esac
            printf '%s\n' "$VERSION" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || error "invalid VERSION '$VERSION' (expected X.Y.Z, vX.Y.Z, or 'latest')"
        fi
    fi

    if [ "${WUJI_SKIP_CLI:-}" != "1" ]; then
        need_cmd uname
        need_cmd tar
        TARGET=$(detect_target) || exit 1
    fi

    DEST="${INSTALL_DIR}/${BINARY_NAME}"

    if [ "${WUJI_SKIP_CLI:-}" != "1" ]; then
        resolve_release_entry
        ASSET="${BINARY_NAME}_${VERSION}_${TARGET}.tar.gz"
        URL="https://github.com/${GITHUB_REPO}/releases/download/v${VERSION}/${ASSET}"

        TMPFILE="$TMP_DIR/$ASSET"
        EXTRACT_DIR="$TMP_DIR/extract"

        info "downloading $URL to $TMPFILE"

        download "$URL" "$TMPFILE" || error "download failed, please try again later"

        verify_sha256 "$TMPFILE" "$ASSET" "$EXPECTED_HASH"

        entries=$(tar -tzf "$TMPFILE") || error "cannot read $ASSET"
        [ "$entries" = "$BINARY_NAME" ] || error "$ASSET must contain exactly one root-level $BINARY_NAME"
        mkdir -p "$EXTRACT_DIR" || error "cannot create extraction directory"
        EXTRACTED="$EXTRACT_DIR/$BINARY_NAME"
        tar -xOzf "$TMPFILE" > "$EXTRACTED" || error "cannot extract $ASSET"
        [ -f "$EXTRACTED" ] || error "$ASSET does not contain a regular $BINARY_NAME binary"

        # 校验版本后安装二进制
        chmod +x "$EXTRACTED"
        reported_version=$("$EXTRACTED" --version 2>/dev/null | awk 'END {print $NF}')
        [ "$reported_version" = "$VERSION" ] || error "$BINARY_NAME reports version '${reported_version:-<missing>}', expected '$VERSION'"

        mkdir -p "$INSTALL_DIR" || error "cannot create $INSTALL_DIR"

        info "installing $EXTRACTED to $DEST"

        mv "$EXTRACTED" "$DEST" || error "cannot install to $DEST (is $INSTALL_DIR writable?)"

        echo ""
        success "WUJI CLI installed to $DEST"
        success "run 'wuji --help' to get started"

        # 确保安装目录在 PATH 中。检查前不能先改 PATH，否则检查恒真、
        # rc 文件永远不会被写入。
        ensure_path "$INSTALL_DIR"
    else
        info "WUJI_SKIP_CLI set, skipping CLI installation"
    fi

    # ── 可选：安装 Agent Skills ──
    echo ""
    if [ "${WUJI_SKIP_SKILLS:-}" = "1" ]; then
        info "WUJI_SKIP_SKILLS set, skipping skills installation"
    elif prompt_yesno "Install WUJI CLI Agent skills?"; then
        if [ "$VERSION" = latest ]; then
            if resolve_release_entry soft; then
                install_skills
            else
                warn "cannot resolve latest version for skills, skipping skills installation"
            fi
        else
            install_skills
        fi
    else
        info "Skipped. Install skills later via:"
        info "  npx skills add ${GITHUB_REPO} -g"
        info "  curl -fsSL https://raw.githubusercontent.com/${GITHUB_REPO}/main/scripts/install-skills.sh | sh"
    fi

    echo ""
    info "Setup complete"
    echo ""
}

main
