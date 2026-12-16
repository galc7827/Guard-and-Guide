# Computer Check-Up Kit: opens a Mac window as its own small app (sourced by assess-mac.sh and
# update-mac.sh, which set SCRIPT_DIR to the collect folder).
#
# The window's script (AppleScript for the check-up window, JavaScript for the update window) is
# made into an app on this Mac by osacompile, in a temporary folder, so that it runs as its own
# app, with its name and the kit's icon in the menu bar and the Dock, on any macOS version and
# either chip. Its inputs are the lines of args.txt next to the app; it writes its process
# number to STATE/pid, and closes by itself when the script that opened it is gone. Nothing here
# runs but osacompile, codesign (to seal the app again after its icon is set) and open.

WIN_OPEN=""
# window_app LANG SCRIPT DIR NAME STATE ARGS...: makes DIR/NAME.app and opens it. WIN_OPEN is then
# the "open -W" process, which lasts as long as the window. False when it cannot be made.
window_app() {
  local lang="$1" src="$2" dir="$3" name="$4" state="$5" app icon a
  shift 5
  app="$dir/$name.app"
  command -v osacompile >/dev/null 2>&1 || return 1
  rm -rf "$dir" 2>/dev/null
  mkdir -p "$dir" || return 1
  osacompile -l "$lang" -o "$app" "$src" > "$dir/osacompile.log" 2>&1 || return 1
  [ -d "$app/Contents/MacOS" ] || return 1
  icon="$SCRIPT_DIR/../Computer Check-Up/Start Check-Up (Mac).app/Contents/Resources/AppIcon.icns"
  if [ -f "$icon" ] && [ -d "$app/Contents/Resources" ] && cp "$icon" "$app/Contents/Resources/applet.icns" 2>/dev/null; then
    command -v codesign >/dev/null 2>&1 && codesign --force --sign - "$app" >> "$dir/osacompile.log" 2>&1
  fi
  : > "$dir/args.txt" || return 1
  for a in "$@"; do printf '%s\n' "$a" >> "$dir/args.txt"; done
  rm -f "$state/pid"
  open -W -n "$app" < /dev/null > "$dir/open.log" 2>&1 &
  WIN_OPEN=$!
  return 0
}

# window_pid STATE: the window's own process number, once it has written it.
window_pid() {
  local p
  p=$(head -n 1 "$1/pid" 2>/dev/null | tr -cd '0-9')
  [ -n "$p" ] && echo "$p"
}

# window_close STATE OPENER: closes the window while it is open, that is while OPENER (the
# "open -W" process) still runs; then its process number cannot belong to anything else.
window_close() {
  local p
  [ -n "$2" ] && kill -0 "$2" 2>/dev/null || return 0
  p=$(window_pid "$1")
  [ -n "$p" ] && kill "$p" 2>/dev/null
  kill "$2" 2>/dev/null
  return 0
}
