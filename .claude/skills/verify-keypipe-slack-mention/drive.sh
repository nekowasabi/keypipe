#!/bin/bash
# Drives the tidy-slack rule (alt+@) on a draft in Slack's composer in Chrome and checks that a
# mention survives as a mention. See SKILL.md. Usage: drive.sh doctor | run | clean
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
state=${KEYPIPE_VERIFY_DIR:-$HOME/.local/state/keypipe/verify-slack-mention}
bin=$state/bin
log=${LOG:-$HOME/.local/state/keypipe/keypipe.log}
config=${CONFIG:-$HOME/.config/keypipe/config.json}
env_file=$HOME/.config/keypipe/verify-slack.env
[ -f "$env_file" ] && . "$env_file"

die() { echo "FAIL $*" >&2; exit 1; }
need_env() {
  for v in SLACK_TEAM SLACK_DM SLACK_HANDLE; do
    [ -n "${!v:-}" ] || die "$v is unset (put it in $env_file)"
  done
}
build() {
  mkdir -p "$bin"
  for n in ax pb; do
    if [ ! -x "$bin/$n" ] || [ "$here/$n.swift" -nt "$bin/$n" ]; then
      swiftc -O -o "$bin/$n" "$here/$n.swift" || die "swiftc $n.swift"
    fi
  done
}
osa() { local a=(); for l in "$@"; do a+=(-e "$l"); done; osascript "${a[@]}"; }
# Why: System Events types into whatever is in front. Every key and press below is preceded by
# this, so a window that takes the front mid-run (a terminal, a dialog) never receives them.
guard() { "$bin/ax" check || { echo "ABORT: front app is $("$bin/ax" front), not the focused Slack composer; no key sent" >&2; exit 3; }; }
keys() { guard; osa "tell application \"System Events\" to $1"; sleep "${2:-0.3}"; }
# Why: typed keys go through the IME (ATOK turned "kp verify" into kana and "@" into a full-width
# sign, and selecting the ABC source did not reach Chrome), so text goes in by Cmd+V, never typed.
paste() { printf %s "$1" | pbcopy; keys 'keystroke "v" using command down' "${2:-0.4}"; }
press() { guard; "$bin/ax" press "$1" >/dev/null || die "no button \"$1\" in the Slack window"; sleep "${2:-0.5}"; }
rule_check() {
  /usr/bin/osascript -l JavaScript -e "function run(a){var c=JSON.parse(\$.NSString.stringWithContentsOfFileEncodingError(a[0],4,null).js);$1}" "$config"
}

doctor() {
  local ok=0 pid cmd cwd
  build
  pid=$(pgrep -x keypipe | head -1)
  [ -n "$pid" ] && echo "ok   keypipe running (pid $pid)" || { echo "FAIL keypipe not running (make start)"; ok=1; }
  # Why: make start launches the app by a relative path, so compare the cwd plus the command.
  cmd=$(ps -o command= -p "${pid:-0}"); cwd=$(lsof -a -p "${pid:-0}" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
  case "$cmd" in "$root/.build/Keypipe.app/"*|".build/Keypipe.app/"*) ;; *) cmd= ;; esac
  if [ -n "$cmd" ] && { [ "${cmd#/}" != "$cmd" ] || [ "$cwd" = "$root" ]; }; then
    echo "ok   daemon is this checkout's .build/Keypipe.app"
  else echo "FAIL daemon is not $root/.build/Keypipe.app"; ok=1; fi
  if rule_check 'var r=c.rules.filter(function(x){return x.hotkey==="alt+@"});return r.length===1&&r[0].name==="tidy-slack"?"ok":"bad"' | grep -q ok; then
    echo "ok   exactly one alt+@ rule and it is tidy-slack"
  else echo "FAIL $config: need exactly one alt+@ rule named tidy-slack"; ok=1; fi
  rule_check 'return c.rules.some(function(x){return x.hotkey==="ctrl+@"})?"has":"none"' | grep -q none \
    && echo "ok   no ctrl+@ rule" || echo "WARN ctrl+@ rule still in $config (the operator decided to delete it)"
  "$bin/ax" check >/dev/null 2>&1; [ $? -le 1 ] && echo "ok   Accessibility grant for this terminal" || { echo "FAIL no Accessibility grant for this terminal"; ok=1; }
  osa 'tell application "Google Chrome" to get URL of tabs of windows' 2>/dev/null | grep -q "app.slack.com" \
    && echo "ok   a Slack tab is open in Chrome" || { echo "FAIL no app.slack.com tab in Chrome"; ok=1; }
  return $ok
}

# Copies the whole draft and saves Slack's own model of it (slack/texty JSON) to $1.
# Why: Accessibility shows a mention and the text "@name" the same way (one AXStaticText, no class,
# no link, 2026-12-01); the copy carries each mention as an op with attributes.slackmention.id.
texty() { keys 'keystroke "a" using command down'; keys 'keystroke "c" using command down' 0.6; keys 'key code 124'; "$bin/pb" texty >"$1" || echo '{}' >"$1"; }
mentions() { grep -o '"slackmention":{"id":"[^"]*"' "$1" | wc -l | tr -d ' '; }
ids() { grep -o '"slackmention":{"id":"[^"]*"' "$1" | cut -d'"' -f6 | tr '\n' ' '; }
links() { grep -o '"slackslug":{"id":"[^"]*"' "$1" | cut -d'"' -f6 | tr '\n' ' '; }
# The character Opt+@ itself types into Chrome (¥ with ATOK, “ with ABC) must not survive the tidy.
typed() { grep -c -E '¥|“' "$1"; }
# The text without spaces, line breaks and punctuation: the tidy may only add those.
words() { perl -CSD -Mutf8 -0777 -pe 's/[\s、。，．,.!！?？]//g' "$1"; }

run() {
  doctor >/dev/null || { doctor; die "doctor"; }
  local id n0 n1 mark
  id=$(date +%Y%m%d-%H%M%S)
  out=$state/evidence/$id; mkdir -p "$out"
  pbpaste >"$out/clipboard.before" 2>/dev/null
  # Open the self DM in the Slack tab and bring Chrome to the front.
  osa 'tell application "Google Chrome"' 'repeat with w in windows' 'set i to 0' 'repeat with t in tabs of w' 'set i to i + 1' \
    'if URL of t contains "app.slack.com" then' "set URL of t to \"https://app.slack.com/client/$SLACK_TEAM/$SLACK_DM\"" \
    'set active tab index of w to i' 'set index of w to 1' 'activate' 'return' 'end if' 'end repeat' 'end repeat' 'end tell' >/dev/null
  sleep "${LOAD_WAIT:-5}"
  "$bin/ax" focus >/dev/null || die "could not focus the Slack composer in the front Chrome window"
  keys 'keystroke "a" using command down'
  keys 'key code 51'                                  # delete: start from an empty draft
  paste "${TEXT_HEAD:-https://example.com/keypipe-verify
確認です }"
  press "メンバーをメンションする" 1                  # Slack's @ button: inserts @ and opens the picker
  paste "$SLACK_HANDLE" "${COMPLETE_WAIT:-3}"
  keys 'key code 48' 1                                # Tab accepts the suggestion; Return is never sent
  paste "${TEXT_TAIL:- よろしくお願いします}"
  "$bin/ax" dump >"$out/before.ax"; "$bin/ax" value >"$out/before.value"
  texty "$out/before.texty.json"
  n0=$(mentions "$out/before.texty.json")
  # Why: the hotkey types a character at the caret; mid-text is where a trailing strip misses it.
  local back; back=$(printf %s "${TEXT_TAIL:- よろしくお願いします}" | wc -m | tr -d ' ')
  keys 'key code 125 using command down'
  for _ in $(seq 1 "$back"); do keys 'key code 123' 0.03; done
  mark=$(wc -l <"$log")
  keys 'keystroke "@" using option down'
  for _ in $(seq 1 ${FIRE_WAIT:-40}); do tail -n +"$((mark + 1))" "$log" | grep -q '^keypipe hud alt+@' && break; sleep 0.5; done
  sleep 1
  tail -n +"$((mark + 1))" "$log" >"$out/keypipe.log"
  guard
  "$bin/pb" >"$out/clipboard.after-fire"
  "$bin/ax" dump >"$out/after.ax"; "$bin/ax" value >"$out/after.value"
  texty "$out/after.texty.json"
  n1=$(mentions "$out/after.texty.json")
  {
    echo "mentions before=$n0 [$(ids "$out/before.texty.json")] after=$n1 [$(ids "$out/after.texty.json")]"
    echo "links before=[$(links "$out/before.texty.json")] after=[$(links "$out/after.texty.json")]"
    echo "typed key left after=$(typed "$out/after.texty.json")"
    grep -q '^keypipe hud alt+@ ok' "$out/keypipe.log" && echo "fire ok" || echo "fire NOT ok"
    cmp -s "$out/before.value" "$out/after.value" && echo "text unchanged" || echo "text changed"
  } >"$out/result.txt"
  if [ "${SEND:-0}" = 1 ]; then press "今すぐ送信する" 2; echo "sent to $SLACK_DM" >>"$out/result.txt"; fi
  cat "$out/result.txt"; echo "evidence: $out"
  [ "$n0" -ge 1 ] || die "the draft had no mention node before the fire; the journey did not set up"
  grep -q '^keypipe hud alt+@ ok' "$out/keypipe.log" || die "tidy-slack did not finish ok (see $out/keypipe.log)"
  [ "$(ids "$out/before.texty.json")" = "$(ids "$out/after.texty.json")" ] || die "mentions went from [$(ids "$out/before.texty.json")] to [$(ids "$out/after.texty.json")]"
  [ -n "$(links "$out/before.texty.json")" ] || die "the draft had no link before the fire; the journey did not set up"
  [ "$(links "$out/before.texty.json")" = "$(links "$out/after.texty.json")" ] || die "links went from [$(links "$out/before.texty.json")] to [$(links "$out/after.texty.json")]"
  [ "$(typed "$out/after.texty.json")" = 0 ] || die "the character Opt+@ typed is still in the draft"
  [ "$(words "$out/before.value")" = "$(words "$out/after.value")" ] || die "the tidy changed words: $(words "$out/before.value") -> $(words "$out/after.value")"
  echo "PASS mention, link and words kept, typed key gone"
}

clean() {
  local last
  build
  if "$bin/ax" check; then keys 'keystroke "a" using command down'; keys 'key code 51'; echo "draft cleared"
  else echo "composer not focused in front; draft left as is"; fi
  last=$(ls -1d "$state"/evidence/* 2>/dev/null | tail -1)
  [ -n "$last" ] && [ -f "$last/clipboard.before" ] && pbcopy <"$last/clipboard.before" && echo "clipboard restored (plain text) from $last"
  echo "evidence kept under $state/evidence"
}

case "${1:-run}" in
  doctor) need_env; doctor ;;
  run) need_env; build; run ;;
  clean) clean ;;
  *) echo "usage: $0 doctor | run | clean" >&2; exit 2 ;;
esac
