#!/usr/bin/env bash
# 重启当前已安装的输入法（不重编、不动数据）。
#
# 针对 ~/Library/Input Methods 下已装好的那份 .app，做两件事：
#   1. 重启它的后台 service（launchctl kickstart）：换过二进制也只在这里生效，
#      所以必须一起重启，否则前台起来的仍是旧逻辑；
#   2. 踢掉 IME 控制器进程，让 IMK 用新 service 重新拉起。
# 输入法当前不是选中输入源时没有控制器进程，只会重启 service，切过去时自动拉起新的。
#
# 默认 release 变体; dev 变体的 label / .app / 数据目录均隔离, 用 --dev 指定。
#
# 用法:
#   scripts/mac/run.sh          # release 变体
#   scripts/mac/run.sh --dev    # dev 变体 (WindInputDev / to.feng.windinput.service.dev)
set -euo pipefail

bold() { printf "\033[1m%s\033[0m\n" "$*"; }
info() { printf "  %s\n" "$*"; }
warn() { printf "\033[33m  %s\033[0m\n" "$*"; }
err()  { printf "\033[31m[错误] %s\033[0m\n" "$*" >&2; }

VARIANT="release"
LABEL="to.feng.windinput.service"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dev) VARIANT="dev"; LABEL="to.feng.windinput.service.dev"; shift ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) err "未知参数: $1"; exit 2 ;;
    esac
done

# 变体对应的 .app 目录名 (WindInput / WindInputDev); 两变体可执行同名, 靠 .app 路径分变体。
app_name_for_variant() { [[ "$VARIANT" == dev ]] && echo "WindInputDev" || echo "WindInput"; }

APP_INSTALLED="$HOME/Library/Input Methods/$(app_name_for_variant).app"

# 重启后台 service。注意 app 不会自动重连 service 的请求通道（只有 push 通道会），
# 所以下面必须再踢一次控制器，否则表现为「输入法在、但按键没反应」。
restart_service() {
    if ! launchctl kickstart -k "gui/$(id -u)/$LABEL"; then
        err "service 重启失败 (LaunchAgent 未注册, 先跑 dev.sh p1 / pd1 安装)"
        return 1
    fi
    info "service 已重启"
}

# 踢掉控制器实例让 IMK 重拉；跳过正在 --register-input-source 的那个，别打断注册。
# 没有进程 = 输入法当前不是选中输入源, 只提示, 不算失败。
kick_ime_app() {
    local appname pids pid args killed=0
    appname="$(app_name_for_variant)"
    pids=$(pgrep -f "$appname.app/Contents/MacOS/WindInput" 2>/dev/null) || {
        info "输入法当前未运行 (不是选中输入源), 切换到它时会自动拉起"
        return 0
    }
    for pid in $pids; do
        args=$(ps -o args= -p "$pid" 2>/dev/null || true)
        case "$args" in
            *--register-input-source*) info "跳过正在注册的进程 $pid" ;;
            *) kill "$pid" 2>/dev/null && killed=1 ;;
        esac
    done
    [[ $killed -eq 1 ]] && info "控制器已重启 — IMK 将按需重拉并连上新 service"
    return 0
}

bold "==> 重启输入法 ($(app_name_for_variant))"
if [[ ! -d "$APP_INSTALLED" ]]; then
    err "未安装: $APP_INSTALLED (先跑 dev.sh p1 / pd1)"
    exit 1
fi
restart_service
kick_ime_app
