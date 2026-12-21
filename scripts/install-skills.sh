#!/bin/sh
set -u

GITHUB_REPO="${GITHUB_REPO:-wuji-technology/wuji-cli}"

# VERSION 指定要安装的 Skills 对应的 release 版本（如 2026.8.31，不带 v）。
# 空 / latest → 跟随公开仓库默认分支（main 恒为最新发版配套内容，向后兼容）。
# CLI 自更新同步（wuji update / wuji update --skills）会注入当前 CLI 版本，
# 让 Skills 与该 release tag 下的配套内容严格对齐；install-cli.sh 的 VERSION
# 会被子进程继承，首装即按 CLI 版本配套安装。
VERSION="${VERSION:-}"

BASE_URL="https://github.com/${GITHUB_REPO}"

# 脚本兜底只写默认 Skills 目录，供 CLI 复检；npx 负责向各 agent 分发。
SKILLS_DIR="$HOME/.agents/skills"

info()  { printf "\033[36m[INFO]\033[0m %s\n" "$*"; }
warn()  { printf "\033[33m[WARN]\033[0m %s\n" "$*"; }
error() { printf "\033[31m[ERROR]\033[0m %s\n" "$*" >&2; exit 1; }
success() { printf "\033[32m[SUCCESS]\033[0m %s\n" "$*"; }

need_cmd() { command -v "$1" >/dev/null 2>&1 || error "need '$1'"; }

# script_install — 克隆仓库并把 skills/ 复制到 ~/.agents/skills
script_install() {
    need_cmd git
    need_cmd mktemp

    info "downloading skills from $BASE_URL"

    TMP_DIR=$(mktemp -d)
    trap 'rm -rf "$TMP_DIR"' EXIT  # 确保退出时清理

    if [ -n "$REF" ]; then
        info "installing skills from release tag $REF"
        git clone --depth 1 --branch "$REF" "$BASE_URL" "$TMP_DIR" \
            || error "failed to clone $BASE_URL at tag $REF (release not published?)"
    else
        git clone --depth 1 "$BASE_URL" "$TMP_DIR" || error "failed to clone $BASE_URL"
    fi
    [ -d "$TMP_DIR/skills" ] || error "no skills/ directory in $BASE_URL"

    mkdir -p "$SKILLS_DIR" || error "cannot create $SKILLS_DIR"
    cp -a "$TMP_DIR/skills/." "$SKILLS_DIR/" || error "failed to copy skills to $SKILLS_DIR"

    success "installed skills to $SKILLS_DIR"
    info "If your AI agent cannot find the skills, ask it to install them from $SKILLS_DIR/wuji-*."
}

main() {
    # VERSION → release tag 名（v 前缀）。空 / latest → 空串（跟随默认分支）。
    # 其它值必须是 X.Y.Z。error 直接调用（非命令替换），无效值整脚本退出。
    # POSIX glob 的 * 可匹配任意字符且无结尾锚定，单条 [0-9]*.[0-9]*.[0-9]*
    # 会把 1.2.3x / 1x.2.3 放行；故先按字符白名单与形态拒绝（含非数字点字符、
    # 首尾点、连续点、三个及以上点），再要求恰好两点（*.*.* 即两点）。
    case "$VERSION" in
        "" | latest) REF="" ;;
        *[!0-9.]* | .* | *. | *..* | *.*.*.*)
            error "invalid VERSION '$VERSION' (expected X.Y.Z, 'latest', or empty)" ;;
        *.*.*) REF="v$VERSION" ;;
        *) error "invalid VERSION '$VERSION' (expected X.Y.Z, 'latest', or empty)" ;;
    esac

    if [ "${WUJI_SKILLS_USE_SCRIPT:-}" = "1" ]; then
        info "WUJI_SKILLS_USE_SCRIPT set, using script install"
        script_install
        return
    fi

    if ! command -v npx >/dev/null 2>&1; then
        info "npx not found, using script install"
        script_install
        return
    fi

    # VERSION 指定时用 owner/repo#vX.Y.Z 形式让 npx skills 检出该 release tag
    SOURCE="$GITHUB_REPO${REF:+#${REF}}"
    if npx --yes skills add "$SOURCE" -g -y; then
        return
    fi
    warn "npx skills add failed, trying script install..."
    script_install
}

main
