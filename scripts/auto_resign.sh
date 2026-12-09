#!/bin/zsh

set -u
set -o pipefail

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/Applications/Xcode.app/Contents/Developer/usr/bin"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="${LOVETOOL_AUTO_RESIGN_PROJECT_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"

# Machine-specific values (device id, team id) live in an untracked config file so the
# repository stays free of personal identifiers. Environment variables win over the file.
CONFIG_FILE="${LOVETOOL_AUTO_RESIGN_CONFIG:-$SCRIPT_DIR/auto_resign.conf}"
if [[ -f "$CONFIG_FILE" ]]; then
    # shellcheck disable=SC1090
    . "$CONFIG_FILE"
fi

PROJECT_PATH="${LOVETOOL_AUTO_RESIGN_PROJECT_PATH:-$PROJECT_DIR/LoveTool.xcodeproj}"
SCHEME="${LOVETOOL_AUTO_RESIGN_SCHEME:-LoveTool}"
BUNDLE_ID="${LOVETOOL_AUTO_RESIGN_BUNDLE_ID:-com.yusir.lovetool}"
TEAM_ID="${LOVETOOL_AUTO_RESIGN_TEAM_ID:-}"
DEVICE_ID="${LOVETOOL_AUTO_RESIGN_DEVICE_ID:-}"
RENEW_BEFORE_SECONDS="${LOVETOOL_AUTO_RESIGN_RENEW_BEFORE_SECONDS:-172800}"
STATE_DIR="${LOVETOOL_AUTO_RESIGN_STATE_DIR:-$HOME/Library/Application Support/LoveToolAutoResign}"
LOG_DIR="${LOVETOOL_AUTO_RESIGN_LOG_DIR:-$HOME/Library/Logs/LoveToolAutoResign}"
DERIVED_DATA_DIR="${LOVETOOL_AUTO_RESIGN_DERIVED_DATA_DIR:-$STATE_DIR/DerivedData}"
PROFILE_CACHE_DIR="${LOVETOOL_AUTO_RESIGN_PROFILE_CACHE_DIR:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"
STATE_FILE="$STATE_DIR/state"
FAILURE_FILE="$STATE_DIR/last_failure"
FAILURE_NOTIFICATION_FILE="$STATE_DIR/last_failure_notification_epoch"
LOCK_DIR="$STATE_DIR/run.lock"
LOG_FILE="$LOG_DIR/auto-resign.log"
APP_PATH="$DERIVED_DATA_DIR/Build/Products/Debug-iphoneos/LoveTool.app"
PROFILE_PATH="$APP_PATH/embedded.mobileprovision"
WIDGET_APPEX_PATH="$APP_PATH/PlugIns/LoveToolWidget.appex"

MODE="${1:---check}"

usage() {
    /bin/cat <<'EOF'
Usage: auto_resign.sh [--check|--force|--dry-run|--status]

Reads scripts/auto_resign.conf (see auto_resign.conf.example) for TEAM_ID and
DEVICE_ID. Environment variables override the file.

  --check    Renew only when the installed signing window has 48 hours or less.
  --force    Build, sign, and install immediately.
  --dry-run  Show whether renewal is due without changing the app or device.
  --status   Print the latest successful renewal state.
EOF
}

if [[ "$MODE" != "--status" && "$MODE" != "--dry-run" ]]; then
    if [[ -z "$TEAM_ID" || -z "$DEVICE_ID" ]]; then
        /bin/echo "ERROR: TEAM_ID and DEVICE_ID are not configured." >&2
        /bin/echo "Copy scripts/auto_resign.conf.example to scripts/auto_resign.conf and fill it in." >&2
        exit 2
    fi
fi

case "$MODE" in
    --check|--force|--dry-run|--status) ;;
    -h|--help)
        usage
        exit 0
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac

/bin/mkdir -p "$STATE_DIR" "$LOG_DIR" "$DERIVED_DATA_DIR"

if [[ -f "$LOG_FILE" ]] && (( $(/usr/bin/stat -f %z "$LOG_FILE" 2>/dev/null || /bin/echo 0) > 2097152 )); then
    /bin/mv -f "$LOG_FILE" "$LOG_FILE.1"
fi

if [[ "$MODE" != "--status" ]]; then
    if [[ -t 1 ]]; then
        exec > >(/usr/bin/tee -a "$LOG_FILE") 2>&1
    else
        exec >>"$LOG_FILE" 2>&1
    fi
fi

log() {
    /bin/echo "[$(/bin/date '+%Y-%m-%d %H:%M:%S')] $*"
}

state_value() {
    local key="$1"
    [[ -f "$STATE_FILE" ]] || return 1
    /usr/bin/awk -F= -v key="$key" '$1 == key { print substr($0, index($0, "=") + 1) }' "$STATE_FILE" | /usr/bin/tail -n 1
}

is_unsigned_integer() {
    [[ "$1" == <-> ]]
}

format_epoch() {
    local epoch="$1"
    if is_unsigned_integer "$epoch"; then
        /bin/date -r "$epoch" '+%Y-%m-%d %H:%M:%S'
    else
        /bin/echo "unknown"
    fi
}

notify_user() {
    local title="$1"
    local message="$2"
    /usr/bin/osascript - "$title" "$message" >/dev/null 2>&1 <<'APPLESCRIPT' || true
on run argv
    display notification (item 2 of argv) with title (item 1 of argv)
end run
APPLESCRIPT
}

notify_failure_once() {
    local message="$1"
    local now last_notification
    now="$(/bin/date +%s)"
    last_notification="$(/bin/cat "$FAILURE_NOTIFICATION_FILE" 2>/dev/null || /bin/echo 0)"
    if ! is_unsigned_integer "$last_notification" || (( now - last_notification >= 43200 )); then
        notify_user "爱情工具箱自动续签失败" "$message"
        /bin/echo "$now" >"$FAILURE_NOTIFICATION_FILE"
    fi
}

record_failure() {
    local message="$1"
    log "ERROR: $message"
    /bin/echo "$(/bin/date '+%Y-%m-%d %H:%M:%S') $message" >"$FAILURE_FILE"
    notify_failure_once "$message"
}

print_status() {
    local expiry_epoch last_success profile_uuid remaining now
    expiry_epoch="$(state_value expiry_epoch 2>/dev/null || true)"
    last_success="$(state_value last_success_epoch 2>/dev/null || true)"
    profile_uuid="$(state_value profile_uuid 2>/dev/null || true)"
    now="$(/bin/date +%s)"

    /bin/echo "Service: com.yusir.lovetool.auto-resign"
    /bin/echo "Device: $DEVICE_ID"
    /bin/echo "Project: $PROJECT_PATH"
    if is_unsigned_integer "$last_success"; then
        /bin/echo "Last successful install: $(format_epoch "$last_success")"
    else
        /bin/echo "Last successful install: none"
    fi
    if is_unsigned_integer "$expiry_epoch"; then
        remaining=$(( expiry_epoch - now ))
        /bin/echo "Signing expires: $(format_epoch "$expiry_epoch")"
        /bin/echo "Remaining seconds: $remaining"
    else
        /bin/echo "Signing expires: unknown"
    fi
    /bin/echo "Provisioning profile: ${profile_uuid:-unknown}"
    /bin/echo "Log: $LOG_FILE"
    if [[ -f "$FAILURE_FILE" ]]; then
        /bin/echo "Last failure: $(/bin/cat "$FAILURE_FILE")"
    fi
}

if [[ "$MODE" == "--status" ]]; then
    print_status
    exit 0
fi

acquire_lock() {
    if /bin/mkdir "$LOCK_DIR" 2>/dev/null; then
        return 0
    fi

    local lock_mtime now
    lock_mtime="$(/usr/bin/stat -f %m "$LOCK_DIR" 2>/dev/null || /bin/echo 0)"
    now="$(/bin/date +%s)"
    if is_unsigned_integer "$lock_mtime" && (( now - lock_mtime > 14400 )); then
        /bin/rmdir "$LOCK_DIR" 2>/dev/null || return 1
        /bin/mkdir "$LOCK_DIR" 2>/dev/null
        return $?
    fi
    return 1
}

if ! acquire_lock; then
    log "Another renewal check is already running; skipping."
    exit 0
fi
trap '/bin/rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT INT TERM

now_epoch="$(/bin/date +%s)"
known_expiry_epoch="$(state_value expiry_epoch 2>/dev/null || true)"
known_profile_uuid="$(state_value profile_uuid 2>/dev/null || true)"
remaining_seconds=-1
if is_unsigned_integer "$known_expiry_epoch"; then
    remaining_seconds=$(( known_expiry_epoch - now_epoch ))
fi

renewal_due=1
if [[ "$MODE" != "--force" ]] && (( remaining_seconds > RENEW_BEFORE_SECONDS )); then
    renewal_due=0
fi

if [[ "$MODE" == "--dry-run" ]]; then
    if (( renewal_due == 1 )); then
        log "Dry run: renewal is due. Remaining seconds: $remaining_seconds"
    else
        log "Dry run: renewal is not due. Remaining seconds: $remaining_seconds"
    fi
    exit 0
fi

if (( renewal_due == 0 )); then
    log "Signing remains valid until $(format_epoch "$known_expiry_epoch"); no renewal needed."
    exit 0
fi

log "Renewal is due; checking whether the paired iPhone is reachable."
if ! /usr/bin/xcrun devicectl device info details --device "$DEVICE_ID" --timeout 30 >/dev/null 2>&1; then
    log "The iPhone is not reachable over USB or the paired Wi-Fi connection; will retry later."
    if (( remaining_seconds >= 0 && remaining_seconds <= 86400 )); then
        notify_failure_once "签名将在 24 小时内到期，但手机当前不可达。请让 Mac 与 iPhone 连接同一 Wi-Fi，或临时连接数据线。"
    fi
    exit 0
fi

if [[ ! -d "$PROJECT_PATH" ]]; then
    record_failure "找不到 Xcode 工程：$PROJECT_PATH"
    exit 1
fi

cached_profile_paths=()
cached_profile_backups=()
if (( remaining_seconds <= RENEW_BEFORE_SECONDS )); then
    for stale_uuid in "$known_profile_uuid" "$(state_value widget_profile_uuid 2>/dev/null || true)"; do
        if ! /bin/echo "$stale_uuid" | /usr/bin/grep -Eq '^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$'; then continue; fi
        stale_path="$PROFILE_CACHE_DIR/$stale_uuid.mobileprovision"
        if [[ -f "$stale_path" ]]; then
            /bin/mkdir -p "$STATE_DIR/StaleProfiles"
            stale_backup="$STATE_DIR/StaleProfiles/$stale_uuid.$now_epoch.mobileprovision"
            if ! /bin/mv "$stale_path" "$stale_backup"; then
                record_failure "无法暂存即将到期的 Xcode 描述文件，已停止续签。"
                exit 1
            fi
            cached_profile_paths+=("$stale_path")
            cached_profile_backups+=("$stale_backup")
            log "Moved an expiring app/widget cached profile aside so Xcode can request a fresh one."
        fi
    done
fi

restore_cached_profile() {
    local profile_index
    for ((profile_index = 1; profile_index <= ${#cached_profile_paths}; profile_index++)); do
        if [[ -f "${cached_profile_backups[$profile_index]}" && ! -e "${cached_profile_paths[$profile_index]}" ]]; then
            /bin/mv "${cached_profile_backups[$profile_index]}" "${cached_profile_paths[$profile_index]}" || true
        fi
    done
}

build_actions=(build)
if (( remaining_seconds <= RENEW_BEFORE_SECONDS )); then
    build_actions=(clean build)
fi

log "The iPhone is reachable. Building with automatic provisioning."
if ! /usr/bin/xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME" \
    -configuration Debug \
    -destination "id=$DEVICE_ID" \
    -derivedDataPath "$DERIVED_DATA_DIR" \
    -allowProvisioningUpdates \
    "${build_actions[@]}"; then
    restore_cached_profile
    record_failure "Xcode 构建或自动签名失败，请查看日志：$LOG_FILE"
    exit 1
fi

if [[ ! -f "$PROFILE_PATH" ]]; then
    record_failure "构建成功，但产物中没有描述文件。"
    exit 1
fi

profile_plist="$(/usr/bin/mktemp "$STATE_DIR/profile.XXXXXX")"
trap '/bin/rm -f "$profile_plist" 2>/dev/null || true; /bin/rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT INT TERM
if ! /usr/bin/security cms -D -i "$PROFILE_PATH" >"$profile_plist" 2>/dev/null; then
    record_failure "无法读取新签名的描述文件。"
    exit 1
fi

profile_uuid="$(/usr/bin/plutil -extract UUID raw -o - "$profile_plist" 2>/dev/null || true)"
profile_app_id="$(/usr/bin/plutil -extract Entitlements.application-identifier raw -o - "$profile_plist" 2>/dev/null || true)"
profile_expiry_raw="$(/usr/bin/plutil -extract ExpirationDate raw -o - "$profile_plist" 2>/dev/null || true)"
profile_expiry_epoch="$(/bin/date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$profile_expiry_raw" '+%s' 2>/dev/null || true)"

if [[ "$profile_app_id" != "$TEAM_ID.$BUNDLE_ID" ]]; then
    record_failure "新描述文件的 App ID 不匹配，已停止安装。"
    exit 1
fi
if ! /usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices' "$profile_plist" 2>/dev/null | /usr/bin/grep -Fq "$DEVICE_ID"; then
    record_failure "新描述文件不包含目标 iPhone，已停止安装。"
    exit 1
fi
profile_now_epoch="$(/bin/date +%s)"
if ! is_unsigned_integer "$profile_expiry_epoch" || (( profile_expiry_epoch <= profile_now_epoch )); then
    record_failure "新描述文件的有效期异常，已停止安装。"
    exit 1
fi
if (( remaining_seconds <= RENEW_BEFORE_SECONDS )); then
    if (( profile_expiry_epoch - profile_now_epoch <= RENEW_BEFORE_SECONDS )); then
        record_failure "Xcode 仍使用将在 48 小时内到期的描述文件，已停止安装并将在下次后台检查时重试。"
        exit 1
    fi
    if is_unsigned_integer "$known_expiry_epoch" && (( profile_expiry_epoch <= known_expiry_epoch )); then
        record_failure "新描述文件的到期时间没有延长，已停止安装并将在下次后台检查时重试。"
        exit 1
    fi
fi
if ! /usr/bin/codesign --verify --deep --strict "$APP_PATH" >/dev/null 2>&1; then
    record_failure "新 App 的代码签名校验失败，已停止安装。"
    exit 1
fi

widget_min_expiry="$profile_now_epoch"
if (( remaining_seconds <= RENEW_BEFORE_SECONDS )); then
    widget_min_expiry=$((profile_now_epoch + RENEW_BEFORE_SECONDS))
fi
if ! /usr/bin/python3 "$SCRIPT_DIR/verify_growth_signing.py" --app "$APP_PATH" --team "$TEAM_ID" --device "$DEVICE_ID" --min-expiry-epoch "$widget_min_expiry"; then
    restore_cached_profile
    record_failure "桌面组件签名、共享容器或有效期校验失败，已停止安装。"
    exit 1
fi
if ! /usr/bin/security cms -D -i "$WIDGET_APPEX_PATH/embedded.mobileprovision" >"$profile_plist" 2>/dev/null; then
    restore_cached_profile
    record_failure "无法读取桌面组件描述文件，已停止安装。"
    exit 1
fi
widget_profile_uuid="$(/usr/bin/plutil -extract UUID raw -o - "$profile_plist")"
widget_expiry_raw="$(/usr/bin/plutil -extract ExpirationDate raw -o - "$profile_plist")"
widget_expiry_epoch="$(/bin/date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$widget_expiry_raw" '+%s' 2>/dev/null || true)"
if ! is_unsigned_integer "$widget_expiry_epoch"; then
    restore_cached_profile
    record_failure "桌面组件有效期解析失败，已停止安装。"
    exit 1
fi
# Renew before either embedded profile expires, including when the widget expires first.
if (( widget_expiry_epoch < profile_expiry_epoch )); then
    profile_expiry_epoch="$widget_expiry_epoch"
fi

log "Installing the renewed app over the existing bundle without uninstalling it."
if ! /usr/bin/xcrun devicectl device install app \
    --device "$DEVICE_ID" \
    --timeout 120 \
    "$APP_PATH"; then
    record_failure "覆盖安装失败；原 App 与数据未被主动卸载。请查看日志：$LOG_FILE"
    exit 1
fi

if ! /usr/bin/xcrun devicectl device info apps \
    --device "$DEVICE_ID" \
    --bundle-id "$BUNDLE_ID" \
    --timeout 30 >/dev/null 2>&1; then
    record_failure "安装命令完成，但未能在手机上确认 App。"
    exit 1
fi

success_epoch="$(/bin/date +%s)"
state_tmp="$(/usr/bin/mktemp "$STATE_DIR/state.XXXXXX")"
{
    /bin/echo "widget_profile_uuid=$widget_profile_uuid"
    /bin/echo "last_success_epoch=$success_epoch"
    /bin/echo "expiry_epoch=$profile_expiry_epoch"
    /bin/echo "profile_uuid=$profile_uuid"
    /bin/echo "device_id=$DEVICE_ID"
    /bin/echo "bundle_id=$BUNDLE_ID"
} >"$state_tmp"
/bin/mv -f "$state_tmp" "$STATE_FILE"
/bin/rm -f "$FAILURE_FILE" "$FAILURE_NOTIFICATION_FILE"

expiry_display="$(/bin/date -r "$profile_expiry_epoch" '+%m月%d日 %H:%M')"
log "Renewal succeeded. New signing expiration: $(format_epoch "$profile_expiry_epoch")"
notify_user "爱情工具箱已自动续签" "已覆盖安装且保留原数据，新签名有效到 $expiry_display。"
