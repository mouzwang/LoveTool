#!/bin/zsh

set -eu
set -o pipefail

LABEL="com.yusir.ledgerreplica.auto-resign"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RENEW_SCRIPT="$SCRIPT_DIR/auto_resign.sh"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$LABEL.plist"
STATE_DIR="$HOME/Library/Application Support/LedgerReplicaAutoResign"
LOG_DIR="$HOME/Library/Logs/LedgerReplicaAutoResign"
LAUNCHD_LOG="$LOG_DIR/launchd.log"
DOMAIN="gui/$(/usr/bin/id -u)"

status() {
    if /bin/launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
        /bin/echo "Auto-resign service: loaded"
    else
        /bin/echo "Auto-resign service: not loaded"
    fi
    "$RENEW_SCRIPT" --status
}

uninstall_service() {
    /bin/launchctl bootout "$DOMAIN" "$PLIST_PATH" >/dev/null 2>&1 || true
    /bin/rm -f "$PLIST_PATH"
    /bin/echo "Removed $LABEL. Renewal state and logs were kept in:"
    /bin/echo "  $STATE_DIR"
    /bin/echo "  $LOG_DIR"
}

case "${1:---install}" in
    --status)
        status
        exit 0
        ;;
    --uninstall)
        uninstall_service
        exit 0
        ;;
    --install) ;;
    *)
        /bin/echo "Usage: install_auto_resign.sh [--install|--status|--uninstall]" >&2
        exit 2
        ;;
esac

if [[ ! -x "$RENEW_SCRIPT" ]]; then
    /bin/chmod 755 "$RENEW_SCRIPT"
fi

/bin/mkdir -p "$LAUNCH_AGENTS_DIR" "$STATE_DIR" "$LOG_DIR"
temp_plist="$(/usr/bin/mktemp "$LAUNCH_AGENTS_DIR/$LABEL.XXXXXX")"
trap '/bin/rm -f "$temp_plist" 2>/dev/null || true' EXIT INT TERM

/usr/bin/plutil -create xml1 "$temp_plist"
/usr/bin/plutil -insert Label -string "$LABEL" "$temp_plist"
/usr/bin/plutil -insert ProgramArguments -array "$temp_plist"
/usr/bin/plutil -insert ProgramArguments.0 -string "$RENEW_SCRIPT" "$temp_plist"
/usr/bin/plutil -insert ProgramArguments.1 -string "--check" "$temp_plist"
/usr/bin/plutil -insert RunAtLoad -bool true "$temp_plist"
/usr/bin/plutil -insert StartInterval -integer 21600 "$temp_plist"
/usr/bin/plutil -insert ProcessType -string Background "$temp_plist"
/usr/bin/plutil -insert LowPriorityIO -bool true "$temp_plist"
/usr/bin/plutil -insert Nice -integer 10 "$temp_plist"
/usr/bin/plutil -insert WorkingDirectory -string "$(cd "$SCRIPT_DIR/.." && pwd)" "$temp_plist"
/usr/bin/plutil -insert StandardOutPath -string "$LAUNCHD_LOG" "$temp_plist"
/usr/bin/plutil -insert StandardErrorPath -string "$LAUNCHD_LOG" "$temp_plist"
/usr/bin/plutil -insert EnvironmentVariables -dictionary "$temp_plist"
/usr/bin/plutil -insert EnvironmentVariables.DEVELOPER_DIR -string "/Applications/Xcode.app/Contents/Developer" "$temp_plist"

/usr/bin/plutil -lint "$temp_plist"
/bin/chmod 644 "$temp_plist"
/bin/mv -f "$temp_plist" "$PLIST_PATH"
trap - EXIT INT TERM

/bin/launchctl bootout "$DOMAIN" "$PLIST_PATH" >/dev/null 2>&1 || true
/bin/launchctl bootstrap "$DOMAIN" "$PLIST_PATH"
/bin/launchctl enable "$DOMAIN/$LABEL"

/bin/echo "Installed $LABEL. It checks every 6 hours and renews when 48 hours or less remain."
status
