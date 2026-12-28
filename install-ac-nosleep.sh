#!/bin/bash
set -euo pipefail

# 전원 어댑터가 연결된 동안에는 덮개를 닫아도 맥이 잠들지 않게 하는 데몬을 설치한다.
# 배터리로 바뀌면 차단을 풀어 원래 잠자기 설정대로 동작한다.
#
# install (clone 없이):
#   curl -fsSL https://raw.githubusercontent.com/rimgosu/script/refs/heads/main/install-ac-nosleep.sh | sudo bash
#
# 옵션:
#   --uninstall      데몬을 제거하고 잠자기 차단을 해제
#
# macOS 전용이며 root 권한이 필요하다.

LABEL="local.ac-nosleep"
BIN="/Library/PrivilegedHelperTools/$LABEL.sh"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
UNINSTALL=0

while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) echo "usage: sudo bash install-ac-nosleep.sh [--uninstall]"; exit 0 ;;
    *) echo "알 수 없는 옵션: $1" >&2; exit 1 ;;
  esac
done

[ "$(uname -s)" = "Darwin" ] || { echo "macOS 전용 스크립트입니다." >&2; exit 1; }
[ "$(id -u)" = "0" ] || { echo "root 권한이 필요합니다. sudo 로 실행하세요." >&2; exit 1; }

# 재설치/제거 모두 기존 데몬부터 내린다
launchctl bootout "system/$LABEL" 2>/dev/null || true

if [ "$UNINSTALL" = "1" ]; then
  rm -f "$BIN" "$PLIST"
  pmset -a disablesleep 0
  echo "✓ 제거 완료 (잠자기 차단 해제)"
  exit 0
fi

# 1. 전원 상태에 따라 disablesleep 을 켜고 끄는 스크립트
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
cat > "$BIN" <<'SH'
#!/bin/bash
# 전원 연결: 잠자기 차단 / 배터리: 차단 해제
PATH=/usr/bin:/bin:/usr/sbin:/sbin
cur=$(pmset -g | awk '/SleepDisabled/{print $2}')
src=$(pmset -g batt | head -1)
case "$src" in
  *"AC Power"*)
    [ "${cur:-0}" = 1 ] || pmset -a disablesleep 1 ;;
  *"Battery Power"*)
    if [ "${cur:-0}" = 1 ]; then
      pmset -a disablesleep 0
      # 덮개가 닫힌 채 전원이 뽑혔으면 바로 재움
      if ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'; then
        pmset sleepnow
      fi
    fi ;;
esac
SH
chown root:wheel "$BIN"
chmod 755 "$BIN"

# 2. 10초마다 실행하는 LaunchDaemon
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$BIN</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>10</integer>
</dict></plist>
PL
chown root:wheel "$PLIST"
chmod 644 "$PLIST"
launchctl bootstrap system "$PLIST"
echo "✓ 설치: $BIN"
echo "✓ 등록: $PLIST"

# 3. 적용 확인
sleep 2
echo
pmset -g batt | head -1
pmset -g | grep SleepDisabled || echo "SleepDisabled 표시 없음 (전원 연결 상태라면 적용 실패)"
