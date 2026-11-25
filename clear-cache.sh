#!/usr/bin/env bash
# =============================================================================
#  Cache Cleaner - free up space on your Mac (Xcode, iOS, Android, Flutter)
#  Works with the bash that comes with macOS (3.2+). No install needed.
#
#  How to use:
#    ./clear-cache.sh                 Open the menu (use the arrow keys)
#    ./clear-cache.sh --select        Choose what to clean
#    ./clear-cache.sh --all           Clean everything (asks first)
#    ./clear-cache.sh --only 2,4,6    Clean only these numbers
#    ./clear-cache.sh --list          Show what can be cleaned and how big it is
#    ./clear-cache.sh --scan          Find the biggest folders
#    ./clear-cache.sh --logs          Show saved log files
#
#  Every run saves a log with timestamps to ~/Library/Logs/clear-cache/
#
#  Options:
#    -d, --dir <path>   Where to look for Flutter projects (default: ~/Desktop)
#    -n, --dry-run      Practice mode: show what would happen, delete nothing
#    -y, --yes          Don't ask before cleaning
#    -h, --help         Show this help
# =============================================================================

set -u

VERSION="2.0.0"
DRY_RUN=0
ASSUME_YES=0
SCAN_DIRS=()
FLUTTER_PROJECTS_CACHE=""
FLUTTER_PROJECTS_SCANNED=0
SIZE_KB=()
SIZES_READY=0
KEY=""
STATUS=""
REASON=""
LOG_DIR="$HOME/Library/Logs/clear-cache"
LOG_FILE="/dev/null"

# Per-run results
BEFORE=(); AFTER=(); ITEM_STATUS=(); ITEM_REASON=()

# Your temp folder (/var/folders/xx/yyy) — where Xcode device leftovers live
USER_TMP_DIR=$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null); USER_TMP_DIR=${USER_TMP_DIR%/}
USER_CACHE_DIR=$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null); USER_CACHE_DIR=${USER_CACHE_DIR%/}
USER_VAR_BASE=$(dirname "${USER_TMP_DIR:-/nonexistent/x}")
VSCODE_DIR="$HOME/Library/Application Support/Code"

# ---------- Colors ----------
if [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_CYAN=$'\033[36m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_RED=""; C_GREEN=""; C_YELLOW=""; C_CYAN=""
fi

has() { command -v "$1" >/dev/null 2>&1; }
err() { printf "%sERROR:%s %s\n" "$C_RED" "$C_RESET" "$*" >&2; }
LINE="----------------------------------------------------------------"
DLINE="================================================================"

# ---------- What can be cleaned ----------
# Position in the list = item number (starts at 1)
GROUPS_NAME=("" "iOS / Xcode" "Android / Flutter" "Other apps")
ITEM_GROUP=(1 1 1 1 1 1 1 1  2 2 2 2 2  3 3 3 3 3)
ITEM_NAME=(
  "Unused simulators"
  "Xcode build files"
  "Xcode app archives"
  "iPhone support files"
  "Simulator cache"
  "Xcode cache"
  "Xcode device leftovers"
  "CocoaPods cache"
  "Gradle cache"
  "Gradle downloads"
  "Dart helper cache"
  "Flutter package cache"
  "Flutter project builds"
  "Android Studio cache"
  "VS Code cache"
  "Chrome cache"
  "npm cache"
  "Homebrew leftovers"
)
ITEM_HINT=(
  "Removes simulators that no longer work."
  "Xcode makes these again the next time you build."
  "Old app builds. Careful: they also hold crash report data."
  "Xcode copies these again when you plug in your iPhone."
  "The Simulator makes this again when it needs it."
  "Xcode makes this again when it needs it."
  "Big files Xcode leaves behind when it reads your iPhone."
  "CocoaPods downloads it again on the next 'pod install'."
  "Gradle makes this again the next time you build."
  "Gradle downloads itself again on the next build."
  "Helps your editor understand Dart. Close VS Code and Android Studio first."
  "Shared Flutter packages. Run 'flutter pub get' in your projects after."
  "Runs 'flutter clean' in every Flutter project in: %SCANDIRS%"
  "Close Android Studio first."
  "Close VS Code first. Your settings and extensions stay."
  "Close Chrome first. Your logins and bookmarks stay."
  "npm downloads it again on the next 'npm install'."
  "Removes old Homebrew downloads."
)
ITEM_COUNT=${#ITEM_NAME[@]}
ID_SIMS=1
ID_XCDEVICE=7
ID_PUB_CACHE=12
ID_FLUTTER_CLEAN=13

item_name()  { printf "%s" "${ITEM_NAME[$(( $1 - 1 ))]}"; }
item_group() { echo "${ITEM_GROUP[$(( $1 - 1 ))]}"; }
item_hint() {
  local hint="${ITEM_HINT[$(( $1 - 1 ))]}" dirs
  dirs=$(printf "%s, " "${SCAN_DIRS[@]}" | sed "s|$HOME|~|g; s|, $||")
  printf "%s" "${hint//%SCANDIRS%/$dirs}"
}

# Print the folders that exist, one per line
glob_dirs() {
  local d
  for d in "$@"; do [ -d "$d" ] && echo "$d"; done
  return 0
}

vscode_cache_dirs() {
  glob_dirs "$VSCODE_DIR/Cache" "$VSCODE_DIR/CachedData" "$VSCODE_DIR/CachedExtensionVSIXs" \
            "$VSCODE_DIR/Code Cache" "$VSCODE_DIR/GPUCache" "$VSCODE_DIR/DawnGraphiteCache" \
            "$VSCODE_DIR/DawnWebGPUCache" "$HOME/Library/Caches/com.microsoft.VSCode"*
}

xcdevice_dirs() {
  [ -d "$USER_VAR_BASE" ] || return 0
  glob_dirs "$USER_CACHE_DIR/com.apple.dt.xcdevice"
  find "$USER_VAR_BASE" -maxdepth 3 -type d -name "*xcdevice*" \
       ! -path "$USER_CACHE_DIR/com.apple.dt.xcdevice" -prune 2>/dev/null
}

# Folders used to measure each item's size
item_paths() {
  case "$1" in
    1)  ;;
    2)  echo "$HOME/Library/Developer/Xcode/DerivedData" ;;
    3)  echo "$HOME/Library/Developer/Xcode/Archives" ;;
    4)  glob_dirs "$HOME/Library/Developer/Xcode/"*"DeviceSupport" ;;
    5)  echo "$HOME/Library/Developer/CoreSimulator/Caches" ;;
    6)  echo "$HOME/Library/Caches/com.apple.dt.Xcode" ;;
    7)  xcdevice_dirs ;;
    8)  echo "$HOME/Library/Caches/CocoaPods" ;;
    9)  glob_dirs "$HOME/.gradle/caches" "$HOME/.gradle/daemon" ;;
    10) glob_dirs "$HOME/.gradle/wrapper/dists" ;;
    11) glob_dirs "$HOME/.dartServer/.analysis-driver" ;;
    12) echo "${PUB_CACHE:-$HOME/.pub-cache}" ;;
    13) flutter_build_paths ;;
    14) glob_dirs "$HOME/Library/Caches/Google/AndroidStudio"* ;;
    15) vscode_cache_dirs ;;
    16) glob_dirs "$HOME/Library/Caches/Google/Chrome" ;;
    17) echo "$HOME/.npm/_cacache" ;;
    18) has brew && brew --cache 2>/dev/null ;;
  esac
}

# ---------- Find Flutter projects ----------
find_flutter_projects() {
  if [ "$FLUTTER_PROJECTS_SCANNED" -eq 0 ]; then
    local d f
    FLUTTER_PROJECTS_CACHE=""
    for d in "${SCAN_DIRS[@]}"; do
      [ -d "$d" ] || continue
      while IFS= read -r f; do
        # Only projects that use the Flutter SDK
        grep -qE '^[[:space:]]*sdk:[[:space:]]*flutter' "$f" 2>/dev/null || continue
        FLUTTER_PROJECTS_CACHE="${FLUTTER_PROJECTS_CACHE}$(dirname "$f")"$'\n'
      done < <(find "$d" -maxdepth 5 \
                 \( -name node_modules -o -name .pub-cache -o -name build -o -name .dart_tool \
                    -o -name .symlinks -o -name Pods -o -name .git -o -name ephemeral \) -prune \
                 -o -name pubspec.yaml -type f -print 2>/dev/null)
    done
    FLUTTER_PROJECTS_SCANNED=1
  fi
  printf "%s" "$FLUTTER_PROJECTS_CACHE"
}

flutter_build_paths() {
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [ -d "$p/build" ] && echo "$p/build"
    [ -d "$p/.dart_tool" ] && echo "$p/.dart_tool"
  done <<< "$FLUTTER_PROJECTS_CACHE"
}

# ---------- Sizes ----------
size_kb() {
  local total=0 p kb
  while IFS= read -r p; do
    [ -n "$p" ] && [ -e "$p" ] || continue
    kb=$(du -sk "$p" 2>/dev/null | awk '{print $1}')
    total=$(( total + ${kb:-0} ))
  done
  echo "$total"
}

measure() { if [ "$1" -eq "$ID_SIMS" ]; then echo 0; else item_paths "$1" | size_kb; fi; }

human() {
  awk -v kb="$1" 'BEGIN{
    split("KB MB GB TB", u, " "); i=1; s=kb
    while (s >= 1024 && i < 4) { s/=1024; i++ }
    if (i==1) printf "%d %s", s, u[i]; else printf "%.1f %s", s, u[i]
  }'
}

# Size text for an item (a dash when we can't measure it)
size_txt() {
  if [ "$1" -eq "$ID_SIMS" ]; then echo "-"; else human "${2:-0}"; fi
}

progress() { [ -t 1 ] && printf "\r  %s%s%s\033[K" "$C_DIM" "$*" "$C_RESET"; return 0; }
progress_done() { [ -t 1 ] && printf "\r\033[K"; return 0; }

compute_sizes() {
  local i
  FLUTTER_PROJECTS_SCANNED=0
  progress "Checking sizes..."
  find_flutter_projects >/dev/null
  for ((i = 1; i <= ITEM_COUNT; i++)); do
    progress "Checking sizes... $i of $ITEM_COUNT"
    SIZE_KB[$i]=$(measure "$i")
  done
  progress_done
  SIZES_READY=1
}

ensure_sizes() { [ "$SIZES_READY" -eq 1 ] || compute_sizes; }

sum_kb() {
  local i t=0
  for i in $1; do t=$(( t + ${SIZE_KB[$i]:-0} )); done
  echo "$t"
}

group_items() {
  local i
  for ((i = 1; i <= ITEM_COUNT; i++)); do [ "$(item_group "$i")" = "$1" ] && printf "%d " "$i"; done
}

free_kb() { df -k "$HOME" | awk 'NR==2{print $4}'; }

# ---------- Log + action history ----------
# Every command is written to the log file with a timestamp, and added to the
# "COMMANDS RUN" table that is shown at the end.
ACT_N=0
ACT_TIME=(); ACT_ITEM=(); ACT_CMD=(); ACT_RES=(); ACT_SECS=()
CUR_ITEM=""

ts() { date '+%Y-%m-%d %H:%M:%S'; }
tilde() { local s="$*"; printf "%s" "${s//$HOME/~}"; }

# log TAG message...   ->   [2026-11-25 11:01:25] TAG    message
log() {
  local tag="$1"; shift
  printf "[%s] %-6s %s\n" "$(ts)" "$tag" "$(tilde "$*")" >> "$LOG_FILE"
}

add_action() {   # $1 = command, $2 = result, $3 = seconds
  ACT_N=$((ACT_N + 1))
  ACT_TIME[$ACT_N]=$(date '+%H:%M:%S')
  ACT_ITEM[$ACT_N]=$CUR_ITEM
  ACT_CMD[$ACT_N]=$(tilde "$1")
  ACT_RES[$ACT_N]=$2
  ACT_SECS[$ACT_N]=$3
}

# Mark the current item as skipped (with a reason) and stop it
skip() {
  STATUS="skipped"; REASON="$1"
  log SKIP "$CUR_ITEM: $1"
  add_action "(not run) $1" "SKIP" 0
  return 1
}

# run_as "<command to show>" <real command...>
# Runs the command, saves its output to the log, and records the result.
run_as() {
  local show="$1" t0=$SECONDS rc secs
  shift
  if [ "$DRY_RUN" -eq 1 ]; then
    log PLAN "$show"
    add_action "$show" "PRACTICE" 0
    return 0
  fi
  log RUN "$show"
  "$@" < /dev/null 2>&1 | while IFS= read -r line; do log OUT "$line"; done
  rc=${PIPESTATUS[0]}
  secs=$((SECONDS - t0))
  if [ "$rc" -eq 0 ]; then
    log OK "exit code 0, took ${secs}s"
    add_action "$show" "OK" "$secs"
  else
    log FAIL "exit code $rc, took ${secs}s"
    add_action "$show" "FAIL($rc)" "$secs"
  fi
  return "$rc"
}

run() { run_as "$*" "$@"; }

# Empty a folder (keep the folder itself). Only inside your home folder.
empty_dir() {
  local dir="$1"
  case "$dir" in
    "$HOME"/?*) ;;
    *) STATUS="failed"; REASON="Not allowed outside your home folder"
       log FAIL "refused to touch $dir (outside home folder)"
       add_action "rm -rf $dir/*" "REFUSED" 0
       return 1 ;;
  esac
  if [ ! -d "$dir" ]; then
    log INFO "folder not found, nothing to do: $dir"
    add_action "rm -rf $dir/*" "NO FILES" 0
    return 0
  fi
  run_as "rm -rf $dir/*" find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
}

empty_item_paths() {
  local p rc=0 found=0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    found=1
    empty_dir "$p" || rc=1
  done < <(item_paths "$1")
  if [ "$found" -eq 0 ]; then
    log INFO "no folders found for $CUR_ITEM, nothing to do"
    add_action "(nothing to clean)" "NO FILES" 0
  fi
  return $rc
}

need() { has "$1" || skip "'$1' is not installed"; }

# Skip if an app is still open ($1 = app name, $2 = part of its program path)
need_closed() {
  if ps -axo comm= 2>/dev/null | grep -qF "$2"; then
    skip "$1 is open. Quit it first (Cmd+Q)"
  fi
}

clean_xcdevice() {
  local p found=0
  pgrep -x xcdevice >/dev/null 2>&1 && { skip "Xcode is still reading your iPhone. Try again later"; return 1; }
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    # Safety: must be in your temp folder and have "xcdevice" in the name
    case "$p" in
      "$USER_VAR_BASE"/*xcdevice*) found=1; run rm -rf "$p" ;;
      *) log INFO "left alone (unexpected path): $p" ;;
    esac
  done < <(xcdevice_dirs)
  if [ "$found" -eq 0 ]; then
    log INFO "no Xcode device leftovers found"
    add_action "(nothing to clean)" "NO FILES" 0
  fi
}

do_flutter_clean() {
  need flutter || return 1
  local p n=0 failed=0
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    n=$((n + 1))
    progress "Cleaning... project $n: ${p##*/}"
    run_as "cd $p && flutter clean" sh -c 'cd "$1" && flutter clean' _ "$p" || failed=$((failed + 1))
  done < <(find_flutter_projects)
  if [ "$n" -eq 0 ]; then
    REASON="No Flutter projects found"
    log INFO "no Flutter projects found in: ${SCAN_DIRS[*]}"
    add_action "(no Flutter projects found)" "NO FILES" 0
  fi
  if [ "$failed" -gt 0 ]; then STATUS="failed"; REASON="$failed of $n projects failed"; return 1; fi
  return 0
}

do_item() {
  case "$1" in
    1)  need xcrun && run xcrun simctl delete unavailable ;;
    2|3|4|6|9|10) empty_item_paths "$1" ;;
    5)  need_closed "Simulator" "Simulator.app/Contents/MacOS/Simulator" && empty_item_paths 5 ;;
    7)  clean_xcdevice ;;
    8)  need pod && run pod cache clean --all ;;
    11) need_closed "VS Code" "Visual Studio Code.app/Contents/MacOS" \
          && need_closed "Android Studio" "Android Studio.app/Contents/MacOS" \
          && empty_item_paths 11 ;;
    12) need flutter && run flutter pub cache clean --force ;;
    13) do_flutter_clean ;;
    14) need_closed "Android Studio" "Android Studio.app/Contents/MacOS" && empty_item_paths 14 ;;
    15) need_closed "VS Code" "Visual Studio Code.app/Contents/MacOS" && empty_item_paths 15 ;;
    16) need_closed "Chrome" "Google Chrome.app/Contents/MacOS/Google Chrome" && empty_item_paths 16 ;;
    17) need npm && run npm cache clean --force ;;
    18) need brew && run brew cleanup -s ;;
  esac
}

# ---------- Picking items ----------
is_selected() { case " $2 " in *" $1 "*) return 0 ;; esac; return 1; }

# "1 3 5-7,9" -> "1 3 5 6 7 9" (only valid numbers)
parse_selection() {
  local input="${1//,/ }" tok a b i out=""
  for tok in $input; do
    if [[ "$tok" =~ ^([0-9]+)-([0-9]+)$ ]]; then
      a=${BASH_REMATCH[1]}; b=${BASH_REMATCH[2]}
      for ((i = a; i <= b; i++)); do out="$out $i"; done
    elif [[ "$tok" =~ ^[0-9]+$ ]]; then
      out="$out $tok"
    fi
  done
  for i in $out; do
    if [ "$i" -ge 1 ] && [ "$i" -le "$ITEM_COUNT" ]; then echo "$i"; fi
  done | sort -n -u | tr '\n' ' '
}

toggle() {
  local item="$1" list="$2" i out=""
  if is_selected "$item" "$list"; then
    for i in $list; do [ "$i" = "$item" ] || out="$out $i"; done
  else
    out="$list $item"
  fi
  [ -n "${out// /}" ] || return 0
  printf "%s\n" $out | sort -n -u | tr '\n' ' '
}

count_words() { set -- $1; echo $#; }

confirm() {
  [ "$ASSUME_YES" -eq 1 ] && return 0
  local ans
  printf "  %s" "$1"
  read -r -p " [y/N] " ans
  [[ "$ans" =~ ^[Yy]([Ee][Ss])?$ ]]
}

# ---------- Clean the picked items ----------
execute() {
  local selection="$1" i n total=0 free_before free_after t0 icon msg saved
  if [ -z "${selection// /}" ]; then
    printf "  Nothing picked.\n"
    return 0
  fi
  n=$(count_words "$selection")

  # Fresh "before" sizes
  ensure_sizes
  for i in $selection; do
    progress "Checking sizes... $(item_name "$i")"
    BEFORE[$i]=$(measure "$i"); total=$(( total + BEFORE[i] ))
  done
  progress_done

  if [ "$DRY_RUN" -eq 1 ]; then
    printf "  %sPractice mode:%s nothing will be deleted.\n\n" "$C_YELLOW$C_BOLD" "$C_RESET"
  else
    printf "  Ready to clean %s%d item%s%s (about %s%s%s).\n" \
      "$C_BOLD" "$n" "$([ "$n" -gt 1 ] && echo s)" "$C_RESET" "$C_GREEN" "$(human "$total")" "$C_RESET"
    printf "  %sYour apps and projects stay safe. Only cache files are removed.%s\n\n" "$C_DIM" "$C_RESET"
    if ! confirm "Start cleaning?"; then
      printf "\n  Okay, nothing was deleted.\n"
      return 0
    fi
    echo
  fi

  open_log
  free_before=$(free_kb)
  log START "Cache Cleaner $VERSION"
  log INFO "macOS $(sw_vers -productVersion 2>/dev/null || uname -r), bash $BASH_VERSION"
  log INFO "practice mode: $([ "$DRY_RUN" -eq 1 ] && echo on || echo off)"
  log INFO "flutter projects folder: ${SCAN_DIRS[*]}"
  log INFO "picked $n item(s): $selection"
  log INFO "free space before: $(human "$free_before")"
  ACT_N=0
  t0=$SECONDS
  for i in $selection; do
    progress "Cleaning... $(item_name "$i")"
    STATUS="done"; REASON=""; CUR_ITEM=$(item_name "$i")
    log ITEM "#$i $CUR_ITEM (size before: $(size_txt "$i" "${BEFORE[$i]}"))"
    if ! do_item "$i"; then
      [ "$STATUS" = "done" ] && { STATUS="failed"; REASON="Something went wrong. See the log file"; }
    fi
    if [ "$DRY_RUN" -eq 1 ] || [ "$STATUS" = "skipped" ]; then
      AFTER[$i]=${BEFORE[$i]}
    else
      AFTER[$i]=$(measure "$i")
    fi
    ITEM_STATUS[$i]=$STATUS; ITEM_REASON[$i]=$REASON
    log RESULT "#$i $CUR_ITEM: $STATUS$([ -n "$REASON" ] && echo " ($REASON)"), size after: $(size_txt "$i" "${AFTER[$i]}")"
    progress_done

    saved=$(( BEFORE[i] - AFTER[i] )); [ "$saved" -lt 0 ] && saved=0
    case "$STATUS" in
      done)
        icon="${C_GREEN}[ OK ]${C_RESET}"
        if [ "$DRY_RUN" -eq 1 ] && [ "${BEFORE[$i]}" -eq 0 ] && [ "$i" -ne "$ID_SIMS" ]; then msg="already clean"
        elif [ "$DRY_RUN" -eq 1 ]; then msg="could free $(size_txt "$i" "${BEFORE[$i]}")"
        elif [ "$i" -eq "$ID_SIMS" ]; then msg="done"
        elif [ "${BEFORE[$i]}" -eq 0 ]; then msg="already clean"
        else msg="freed $(human "$saved")"; fi
        [ -n "$REASON" ] && msg="$REASON" ;;
      skipped) icon="${C_YELLOW}[SKIP]${C_RESET}"; msg="$REASON" ;;
      *)       icon="${C_RED}[FAIL]${C_RESET}";    msg="$REASON" ;;
    esac
    printf "  %s %-24s %s%s%s\n" "$icon" "$(item_name "$i")" "$C_DIM" "$msg" "$C_RESET"
  done
  free_after=$(free_kb)
  log INFO "free space after: $(human "$free_after")"
  log END "finished in $(( SECONDS - t0 ))s"

  # Screen: commands table (cut to fit the window) + summary
  print_actions "$(term_cols)"
  local report
  report=$(print_summary "$selection" "$free_before" "$free_after" $(( SECONDS - t0 )))
  printf "%s\n" "$report"

  # Log file: full commands table (nothing cut) + summary, without colors
  {
    echo
    print_actions 400
    printf "%s\n" "$report"
  } | sed "s/$(printf '\033')\[[0-9;]*m//g" >> "$LOG_FILE"
  SIZES_READY=0
}

term_cols() {
  local c
  c=$(tput cols 2>/dev/null) || c=100
  [ "${c:-0}" -gt 40 ] 2>/dev/null || c=100
  echo "$c"
}

open_log() {
  mkdir -p "$LOG_DIR" 2>/dev/null
  LOG_FILE="$LOG_DIR/$(date +%Y-%m-%d_%H-%M-%S).log"
  : > "$LOG_FILE" 2>/dev/null || LOG_FILE="/dev/null"
  # Keep only the newest 50 logs
  ls -1t "$LOG_DIR"/*.log 2>/dev/null | tail -n +51 | while IFS= read -r old; do rm -f "$old"; done
}

# Table of every command that was run (or skipped)
# $1 = max width of the table
print_actions() {
  local width="$1" k cw cmd item last="" color res
  [ "$ACT_N" -gt 0 ] || return 0
  # fixed columns: "  " + #(3) + TIME(8) + ITEM(22) + RESULT(9) + TOOK(5) + gaps
  cw=$(( width - 2 - 4 - 9 - 23 - 10 - 5 - 1 ))
  [ "$cw" -lt 24 ] && cw=24
  if [ "$width" -ge 400 ]; then
    cw=7
    for ((k = 1; k <= ACT_N; k++)); do [ ${#ACT_CMD[$k]} -gt "$cw" ] && cw=${#ACT_CMD[$k]}; done
  fi
  echo
  printf "  %sCOMMANDS RUN%s\n\n" "$C_BOLD" "$C_RESET"
  printf "  %s%-3s %-8s %-22s %-*s %-9s %5s%s\n" "$C_DIM" "#" "TIME" "ITEM" "$cw" "COMMAND" "RESULT" "TOOK" "$C_RESET"
  printf "  %s%s%s\n" "$C_DIM" "$(printf '%*s' $((3 + 1 + 8 + 1 + 22 + 1 + cw + 1 + 9 + 1 + 5)) '' | tr ' ' '-')" "$C_RESET"
  for ((k = 1; k <= ACT_N; k++)); do
    cmd=${ACT_CMD[$k]}
    [ ${#cmd} -gt "$cw" ] && cmd="${cmd:0:$((cw - 3))}..."
    item=${ACT_ITEM[$k]}; [ "$item" = "$last" ] && item=""; last=${ACT_ITEM[$k]}
    res=${ACT_RES[$k]}
    case "$res" in
      OK) color=$C_GREEN ;; SKIP|PRACTICE|"NO FILES") color=$C_YELLOW ;; *) color=$C_RED ;;
    esac
    printf "  %-3s %-8s %-22s %-*s %s%-9s%s %4ss\n" "$k" "${ACT_TIME[$k]}" "$item" "$cw" "$cmd" \
      "$color" "$res" "$C_RESET" "${ACT_SECS[$k]}"
  done
}

# List saved log files
show_logs() {
  local f n=0
  printf "  %sLOG FILES%s  %s(newest first, up to 50 are kept)%s\n\n" "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    n=$((n + 1))
    printf "  %-3s %s  %s%6s lines%s\n" "$n" "$(tilde "$f")" "$C_DIM" "$(wc -l < "$f" | tr -d ' ')" "$C_RESET"
  done < <(ls -1t "$LOG_DIR"/*.log 2>/dev/null | head -15)
  if [ "$n" -eq 0 ]; then
    printf "  No logs yet. A log is saved every time you clean.\n"
  else
    printf "\n  %sRead the newest one:%s  less %s\n" "$C_DIM" "$C_RESET" "$(tilde "$(ls -1t "$LOG_DIR"/*.log | head -1)")"
    printf "  %sOpen the folder:%s      open %s\n" "$C_DIM" "$C_RESET" "$(tilde "$LOG_DIR")"
  fi
}

print_summary() {
  local selection="$1" free_before="$2" free_after="$3" secs="$4"
  local i b a s tb=0 ta=0 ts=0 c_done=0 c_skip=0 c_fail=0 icon diff
  echo
  if [ "$DRY_RUN" -eq 1 ]; then
    printf "  %sPRACTICE RUN FINISHED. Nothing was deleted.%s\n\n" "$C_BOLD" "$C_RESET"
    printf "  %s       %-24s %10s %12s%s\n" "$C_DIM" "ITEM" "SIZE" "COULD FREE" "$C_RESET"
  else
    printf "  %sALL DONE. Here is what changed.%s\n\n" "$C_BOLD" "$C_RESET"
    printf "  %s       %-24s %10s %10s %10s%s\n" "$C_DIM" "ITEM" "BEFORE" "AFTER" "FREED" "$C_RESET"
  fi

  for i in $selection; do
    b=${BEFORE[$i]:-0}; a=${AFTER[$i]:-0}
    case "${ITEM_STATUS[$i]}" in
      done)    icon="${C_GREEN}[ OK ]${C_RESET}"; c_done=$((c_done + 1)) ;;
      skipped) icon="${C_YELLOW}[SKIP]${C_RESET}"; c_skip=$((c_skip + 1)) ;;
      *)       icon="${C_RED}[FAIL]${C_RESET}";    c_fail=$((c_fail + 1)) ;;
    esac
    if [ "$DRY_RUN" -eq 1 ]; then
      s=$b; [ "${ITEM_STATUS[$i]}" = "done" ] || s=0
      tb=$((tb + b)); ts=$((ts + s))
      printf "  %s %-24s %10s %12s\n" "$icon" "$(item_name "$i")" "$(size_txt "$i" "$b")" \
        "$([ "$s" -gt 0 ] && human "$s" || echo "-")"
    else
      s=$(( b - a )); [ "$s" -lt 0 ] && s=0
      tb=$((tb + b)); ta=$((ta + a)); ts=$((ts + s))
      printf "  %s %-24s %10s %10s %s%10s%s\n" "$icon" "$(item_name "$i")" \
        "$(size_txt "$i" "$b")" "$(size_txt "$i" "$a")" \
        "$C_GREEN" "$([ "$s" -gt 0 ] && human "$s" || echo "-")" "$C_RESET"
    fi
  done

  printf "  %s%s%s\n" "$C_DIM" "${LINE:0:64}" "$C_RESET"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf "  %s       %-24s %10s %s%12s%s\n" "$C_BOLD" "TOTAL" "$(human "$tb")" "$C_GREEN" "$(human "$ts")" "$C_RESET"
  else
    printf "  %s       %-24s %10s %10s %s%10s%s\n" "$C_BOLD" "TOTAL" "$(human "$tb")" "$(human "$ta")" \
      "$C_GREEN" "$(human "$ts")" "$C_RESET"
  fi
  echo

  diff=$(( free_after - free_before ))
  if [ "$DRY_RUN" -eq 0 ]; then
    printf "  Free space:  %s  ->  %s%s%s" "$(human "$free_before")" "$C_GREEN$C_BOLD" "$(human "$free_after")" "$C_RESET"
    if [ "$diff" -gt 0 ]; then printf "   %s(+%s)%s" "$C_GREEN" "$(human "$diff")" "$C_RESET"; fi
    echo
  fi
  local word="cleaned"; [ "$DRY_RUN" -eq 1 ] && word="ready"
  printf "  Result:      %s%d $word%s, %s%d skipped%s, %s%d failed%s, took %ds\n" \
    "$C_GREEN" "$c_done" "$C_RESET" "$C_YELLOW" "$c_skip" "$C_RESET" "$C_RED" "$c_fail" "$C_RESET" "$secs"

  if [ $((c_skip + c_fail)) -gt 0 ]; then
    printf "\n  %sNEEDS A LOOK%s\n" "$C_BOLD" "$C_RESET"
    for i in $selection; do
      [ "${ITEM_STATUS[$i]}" = "done" ] && continue
      printf "   * %s - %s\n" "$(item_name "$i")" "${ITEM_REASON[$i]}"
    done
  fi

  printf "\n  %sTIPS%s\n" "$C_BOLD" "$C_RESET"
  if is_selected "$ID_PUB_CACHE" "$selection" || is_selected "$ID_FLUTTER_CLEAN" "$selection"; then
    printf "   * Run %sflutter pub get%s in your project before you build again.\n" "$C_CYAN" "$C_RESET"
  fi
  if is_selected "$ID_XCDEVICE" "$selection"; then
    printf "   * If Xcode device leftovers come back: open Xcode > Window > Devices and\n"
    printf "     Simulators, pick your iPhone, and wait for \"Copying cache files\" to finish.\n"
  fi
  printf "   * Restart your Mac so the Storage page shows the new numbers.\n"
  [ "$LOG_FILE" != "/dev/null" ] && printf "\n  %sLog saved to %s%s\n" "$C_DIM" "$(tilde "$LOG_FILE")" "$C_RESET"
  return 0
}

# ---------- Find big folders ----------
scan_disk() {
  local tmp
  tmp=$(mktemp -t clearcache) || return 1
  printf "  %sBIGGEST FOLDERS%s\n\n" "$C_BOLD" "$C_RESET"
  progress "Looking around your Mac... this can take a minute"
  {
    du -sk "$HOME"/Library/Developer/* "$HOME"/Library/Developer/Xcode/* \
           "$HOME"/Library/Caches/* "$HOME/Library/Application Support"/* \
           "$HOME"/Library/Containers/* "$HOME"/.[!.]* "$HOME"/* 2>/dev/null
    [ -d "$USER_VAR_BASE" ] && du -sk "$USER_VAR_BASE"/* 2>/dev/null
  } | sort -rn -u | head -20 > "$tmp"
  progress_done
  while read -r kb path; do
    printf "  %s%10s%s   %s\n" "$C_CYAN" "$(human "$kb")" "$C_RESET" "${path/#$HOME/~}"
  done < "$tmp"
  rm -f "$tmp"
  printf "\n  %sTIPS%s\n" "$C_BOLD" "$C_RESET"
  printf "   * Old simulators: Xcode > Window > Devices and Simulators\n"
  printf "   * Old Android emulators: Android Studio > Device Manager\n"
  if has ncdu; then
    printf "   * For a closer look, run: %sncdu ~%s\n" "$C_CYAN" "$C_RESET"
  else
    printf "   * For a closer look: %sbrew install ncdu%s, then %sncdu ~%s\n" "$C_CYAN" "$C_RESET" "$C_CYAN" "$C_RESET"
  fi
}

open_storage_settings() {
  open "x-apple.systempreferences:com.apple.settings.Storage" 2>/dev/null \
    || open "/System/Library/PreferencePanes/StorageManagement.prefPane" 2>/dev/null
}

# ---------- Screen ----------
hide_cursor() { [ -t 1 ] && printf "\033[?25l"; return 0; }
show_cursor() { [ -t 1 ] && printf "\033[?25h"; return 0; }
clear_screen() { [ -t 1 ] && printf "\033[2J\033[H"; return 0; }
trap 'show_cursor' EXIT
trap 'show_cursor; echo; exit 130' INT TERM

# Read one key into KEY (up/down/enter/space/esc/letter)
read_key() {
  local k rest
  if ! IFS= read -rsn1 k; then KEY="eof"; return; fi
  if [ "$k" = $'\033' ]; then
    rest=""
    IFS= read -rsn2 -t 1 rest || true
    case "$rest" in
      "[A"|"OA") KEY="up" ;;
      "[B"|"OB") KEY="down" ;;
      *) KEY="esc" ;;
    esac
  else
    case "$k" in
      "")  KEY="enter" ;;
      " ") KEY="space" ;;
      k|K) KEY="up" ;;
      j|J) KEY="down" ;;
      *)   KEY="$k" ;;
    esac
  fi
}

pause() {
  [ "$ASSUME_YES" -eq 1 ] && return
  printf "\n  %sPress any key to go back%s" "$C_DIM" "$C_RESET"
  read_key
}

header() {
  printf "\n  %sCACHE CLEANER v%s%s  |  Free space: %s%s%s" \
    "$C_BOLD" "$VERSION" "$C_RESET" "$C_GREEN" "$(human "$(free_kb)")" "$C_RESET"
  [ "$DRY_RUN" -eq 1 ] && printf "  |  %s[PRACTICE MODE]%s" "$C_YELLOW$C_BOLD" "$C_RESET"
  printf "\n  %s\n\n" "${DLINE:0:64}"
}

keys_bar() { printf "\n  %s%s%s\n" "$C_DIM" "$*" "$C_RESET"; }

# Read-only list (for --list / --all)
print_list() {
  local i g last=0
  ensure_sizes
  for ((i = 1; i <= ITEM_COUNT; i++)); do
    g=$(item_group "$i")
    if [ "$g" != "$last" ]; then [ "$last" -ne 0 ] && echo; printf "  %s%s%s\n" "$C_BOLD" "${GROUPS_NAME[$g]}" "$C_RESET"; last=$g; fi
    printf "  %s%2d%s  %-24s %s%10s%s\n" "$C_DIM" "$i" "$C_RESET" "$(item_name "$i")" \
      "$C_CYAN" "$(size_txt "$i" "${SIZE_KB[$i]}")" "$C_RESET"
  done
  echo
}

# Checklist screen (like a to-do list)
checklist() {
  local cur=1 sel="" i g last box ptr name n gi all
  hide_cursor
  while true; do
    ensure_sizes
    clear_screen
    header
    printf "  %sCHOOSE WHAT TO CLEAN%s\n\n" "$C_BOLD" "$C_RESET"

    last=0
    for ((i = 1; i <= ITEM_COUNT; i++)); do
      g=$(item_group "$i")
      if [ "$g" != "$last" ]; then
        [ "$last" -ne 0 ] && echo
        printf "  %s%s%s\n" "$C_DIM" "${GROUPS_NAME[$g]}" "$C_RESET"; last=$g
      fi
      if is_selected "$i" "$sel"; then box="${C_GREEN}[x]${C_RESET}"; else box="${C_DIM}[ ]${C_RESET}"; fi
      name=$(printf "%-24s" "$(item_name "$i")")
      if [ "$i" -eq "$cur" ]; then
        ptr="${C_CYAN}${C_BOLD}>${C_RESET}"; name="${C_BOLD}${name}${C_RESET}"
      else
        ptr=" "
      fi
      printf "  %s %s %s %s%10s%s\n" "$ptr" "$box" "$name" "$C_CYAN" "$(size_txt "$i" "${SIZE_KB[$i]}")" "$C_RESET"
    done

    printf "\n  %sNote: %s%s\n" "$C_DIM" "$(item_hint "$cur")" "$C_RESET"
    n=$(count_words "$sel")
    printf "\n  Picked: %s%d of %d%s  |  About %s%s%s\n" \
      "$C_BOLD" "$n" "$ITEM_COUNT" "$C_RESET" "$C_GREEN" "$(human "$(sum_kb "$sel")")" "$C_RESET"
    keys_bar "[Up/Down] move  [Space] pick  [A]ll  [N]one  [G]roup  [P]ractice  [Enter] clean  [Q] back"

    read_key
    case "$KEY" in
      up)    cur=$(( cur > 1 ? cur - 1 : ITEM_COUNT )) ;;
      down)  cur=$(( cur < ITEM_COUNT ? cur + 1 : 1 )) ;;
      space|x|X) sel=$(toggle "$cur" "$sel") ;;
      a|A)   sel=$(parse_selection "1-$ITEM_COUNT") ;;
      n|N)   sel="" ;;
      g|G)   # pick (or unpick) the whole group of the current item
             all=1
             for gi in $(group_items "$(item_group "$cur")"); do is_selected "$gi" "$sel" || all=0; done
             for gi in $(group_items "$(item_group "$cur")"); do
               if [ "$all" -eq 1 ] || ! is_selected "$gi" "$sel"; then sel=$(toggle "$gi" "$sel"); fi
             done ;;
      p|P|d|D) DRY_RUN=$(( 1 - DRY_RUN )) ;;
      r|R)   SIZES_READY=0 ;;
      enter)
        [ -z "${sel// /}" ] && continue
        show_cursor; clear_screen; header
        execute "$sel"
        pause
        sel=""; hide_cursor ;;
      q|Q|esc|eof) show_cursor; return ;;
    esac
  done
}

main_menu() {
  local cur=1 i g opts all
  hide_cursor
  while true; do
    ensure_sizes
    all=$(parse_selection "1-$ITEM_COUNT")
    opts=(
      "Clean everything"
      "Choose what to clean"
      "Find big folders"
      "Show log files"
      "Open Storage settings"
      "Practice mode: $([ "$DRY_RUN" -eq 1 ] && echo "${C_YELLOW}On${C_RESET}" || echo "Off")"
      "Check sizes again"
      "Quit"
    )
    clear_screen
    header
    printf "  You can free up about %s%s%s\n\n" "$C_GREEN$C_BOLD" "$(human "$(sum_kb "$all")")" "$C_RESET"
    for ((g = 1; g < ${#GROUPS_NAME[@]}; g++)); do
      printf "    %-20s %s%10s%s\n" "${GROUPS_NAME[$g]}" "$C_CYAN" "$(human "$(sum_kb "$(group_items "$g")")")" "$C_RESET"
    done
    echo
    for ((i = 1; i <= ${#opts[@]}; i++)); do
      if [ "$i" -eq "$cur" ]; then
        printf "  %s> %s%s\n" "$C_CYAN$C_BOLD" "${opts[$((i - 1))]}" "$C_RESET"
      else
        printf "    %s\n" "${opts[$((i - 1))]}"
      fi
    done
    if [ "$cur" -eq 6 ]; then
      printf "\n  %sNote: Practice mode shows what would happen, but deletes nothing.%s\n" "$C_DIM" "$C_RESET"
    else
      echo
    fi
    keys_bar "[Up/Down] move  [Enter] select  [1-8] jump  [Q] quit"

    read_key
    case "$KEY" in
      up)    cur=$(( cur > 1 ? cur - 1 : ${#opts[@]} )) ;;
      down)  cur=$(( cur < ${#opts[@]} ? cur + 1 : 1 )) ;;
      [1-8]) cur=$KEY; KEY="enter" ;;
      q|Q|esc|eof) show_cursor; clear_screen; echo "  Bye."; exit 0 ;;
    esac
    if [ "$KEY" = "enter" ]; then
      case "$cur" in
        1) show_cursor; clear_screen; header; execute "$all"; pause; hide_cursor ;;
        2) checklist; hide_cursor ;;
        3) clear_screen; header; scan_disk; pause ;;
        4) clear_screen; header; show_logs; pause ;;
        5) open_storage_settings ;;
        6) DRY_RUN=$(( 1 - DRY_RUN )) ;;
        7) SIZES_READY=0 ;;
        8) show_cursor; clear_screen; echo "  Bye."; exit 0 ;;
      esac
    fi
  done
}

usage() {
  sed -n '3,21p' "$0" | sed 's/^# \{0,1\}//'
}

# ---------- Start ----------
main() {
  local mode="menu" only=""

  while [ $# -gt 0 ]; do
    case "$1" in
      -a|--all) mode="all" ;;
      -s|--select) mode="select" ;;
      -l|--list) mode="list" ;;
      --scan) mode="scan" ;;
      --logs) mode="logs" ;;
      -o|--only) shift; mode="only"; only="${1-}" ;;
      -d|--dir) shift; [ -n "${1-}" ] && SCAN_DIRS+=("${1%/}") ;;
      -n|--dry-run) DRY_RUN=1 ;;
      -y|--yes) ASSUME_YES=1 ;;
      -v|--version) echo "$VERSION"; exit 0 ;;
      -h|--help) usage; exit 0 ;;
      *) err "Unknown option: $1"; usage; exit 1 ;;
    esac
    shift
  done

  [ ${#SCAN_DIRS[@]} -eq 0 ] && SCAN_DIRS=("$HOME/Desktop")
  [ "$(uname)" = "Darwin" ] || err "This tool is made for macOS."

  case "$mode" in
    menu)   main_menu ;;
    select) checklist ;;
    scan)   header; scan_disk ;;
    logs)   header; show_logs ;;
    all)    header; execute "$(parse_selection "1-$ITEM_COUNT")" ;;
    only)   header; execute "$(parse_selection "$only")" ;;
    list)   header; print_list
            printf "  %sFlutter projects found%s\n" "$C_BOLD" "$C_RESET"
            find_flutter_projects | sed "s|$HOME|~|; s|^|   * |"
            echo ;;
  esac
}

main "$@"
