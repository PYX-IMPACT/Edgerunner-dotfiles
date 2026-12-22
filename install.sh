#!/usr/bin/env bash
# Edgerunner-dotfiles installer (Arch Linux)
#
#   ./install.sh              menu (arrow keys / j k, enter)
#   ./install.sh install      back up your setup, install packages + fonts + dotfiles, enable services
#   ./install.sh update       git pull, then sync changed files and any new packages
#   ./install.sh deps         only install / verify packages and fonts
#   ./install.sh doctor       check everything the rice needs is present (changes nothing)
#   ./install.sh uninstall    remove the dotfiles and restore your backup
#   ./install.sh status
#   flags: -y/--yes  assume yes    --no-deps  skip packages    --fast  no animations    NO_COLOR=1
#
# Repo layout
#   home/              -> ~          (home/.config/quickshell/settings is the settings app)
#   etc/               -> /etc       (sudo)
#   extras/dconf.ini                 loaded with `dconf load /`
#   packages.txt                     official-repo packages, one per line   (a|b = first one available)
#   packages-aur.txt                 AUR packages, built with yay/paru
# Export your live setup into the repo with `dotsync`, publish with `dotpush`.

set -Eeuo pipefail
shopt -s nullglob

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/edgerunner-dotfiles"
MANIFEST="$STATE_DIR/manifest.tsv"
META="$STATE_DIR/meta"
BACKUP_ROOT="$HOME/.dotfiles-backup"
OLD_HOME="/home/whoami"          # absolute paths in the configs; rewritten to $HOME when the username differs

# never installed from the repo
EXCLUDES=('*/.git/*' '*.md' 'LICENSE*' 'install.sh' '*.bak' '*.bak.*' '*~'
          'Gallery/*' 'extras/*' 'packages.txt' 'packages-aur.txt'
          'etc/fonts/*' 'etc/gtk-3.0/*' 'etc/zsh/*')

# the settings app must be in the repo (checked before every install)
SETTINGS_DIR="home/.config/quickshell/settings"
SETTINGS_FILES=(shell.qml Theme.qml HudButton.qml HudToggle.qml HudSlider.qml NavItem.qml SectionLabel.qml Stepper.qml
                CutFrame.qml DecryptText.qml PageDisplay.qml PageNetwork.qml PageAudio.qml PageWallpaper.qml PageEffects.qml
                sounds/vol.wav)

# binaries the rice calls  ->  package that provides them   (a|b = first available, aur:x = AUR)
# a line is only used when the configs in the repo mention the binary and it is missing on this machine
DEP_MAP=(
  "inotifywait|inotify-tools" "playerctl|playerctl" "brightnessctl|brightnessctl" "wpctl|wireplumber"
  "pw-play|pipewire" "pw-record|pipewire" "pactl|pipewire-pulse" "grim|grim" "slurp|slurp"
  "wl-copy|wl-clipboard" "wl-paste|wl-clipboard" "swaybg|swaybg" "thunar|thunar" "firefox|firefox"
  "kitty|kitty" "waybar|waybar" "rofi|rofi-wayland|rofi" "fastfetch|fastfetch"
  "nmcli|networkmanager" "bluetoothctl|bluez-utils" "jq|jq" "curl|curl" "git|git" "unzip|unzip"
  "cliphist|cliphist" "wtype|wtype" "btop|btop" "cava|cava" "pavucontrol|pavucontrol" "nvim|neovim"
  "fzf|fzf" "eza|eza" "bat|bat" "zoxide|zoxide" "starship|starship" "hyprlock|hyprlock"
  "hypridle|hypridle" "hyprpicker|hyprpicker" "dunst|dunst" "mako|mako" "swaync|swaync"
  "wlogout|wlogout" "qt6ct|qt6ct" "nwg-look|nwg-look" "ffmpeg|ffmpeg" "mpv|mpv" "mpvpaper|aur:mpvpaper"
)
# font name used in the configs  ->  package (bundled = shipped in the repo)
FONT_MAP=(
  "Rajdhani|bundled" "JetBrainsMono|ttf-jetbrains-mono-nerd" "JetBrains Mono|ttf-jetbrains-mono-nerd"
  "FiraCode|ttf-firacode-nerd" "Fira Code|ttf-firacode-nerd" "Font Awesome|ttf-font-awesome"
  "Symbols Nerd|ttf-nerd-fonts-symbols" "Noto Color Emoji|noto-fonts-emoji" "Iosevka|ttf-iosevka-nerd"
  "CaskaydiaCove|ttf-cascadia-code-nerd"
)
# binaries that must exist after install (doctor / final check)
REQUIRED=(hyprctl quickshell waybar kitty swaybg brightnessctl wpctl pw-play pw-record nmcli playerctl grim slurp wl-copy)

YES=0; DEPS=1; SKIP_PULL=0
FAILED=()
NATIVE=(); AUR=()
SYNC_LIST=""; AUR_HELPER=""; SUDO_KEEPALIVE=""; BACKUP_DIR=""; REHOME=0; FILESDB=0; READONLY=0
[[ $HOME != "$OLD_HOME" ]] && REHOME=1

# ================================================================== UI ====
if [[ -t 1 && -z ${NO_COLOR:-} ]]; then FANCY=1; else FANCY=0; fi
ANIM=$FANCY
[[ -n ${NO_ANIM:-} ]] && ANIM=0
CR=''; if ((FANCY)); then CR=$'\r\e[K'; fi
C_R='38;5;196'; C_R2='38;5;124'; C_P='38;5;204'; C_Y='38;5;226'; C_W='38;5;231'; C_T='38;5;252'; C_D='38;5;240'
W=68
GLY=(▓ ▒ ░ █ ▌ ▐ ╳ ┼ 0 1 A F 7 '#' '%' '&' '@')

c() { if ((FANCY)); then printf '\e[%sm%s\e[0m' "$1" "$2"; else printf '%s' "$2"; fi; }
info() { echo "  $(c "$C_R" '>>') $*"; }
ok()   { echo "  $(c "$C_D" '[') $(c "1;$C_Y" 'OK') $(c "$C_D" ']') $*"; }
warn() { echo "${CR}  $(c "$C_D" '[') $(c "1;$C_P" '!!') $(c "$C_D" ']') $*" >&2; }
die()  { show_cursor; echo "${CR}  $(c "$C_D" '[') $(c "1;$C_R" 'FAIL') $(c "$C_D" ']') $*" >&2; exit 1; }
hide_cursor() { if ((FANCY)); then printf '\e[?25l'; fi; }
show_cursor() { if ((FANCY)); then printf '\e[?25h'; fi; }
rep() { local s="" i; for ((i = 0; i < $2; i++)); do s+=$1; done; printf '%s' "$s"; }
tilde() { printf '%s' "${1/#$HOME/\~}"; }

glitch() { # glitch <text> <percent>
  local t=$1 p=$2 out="" i ch
  for ((i = 0; i < ${#t}; i++)); do
    ch=${t:i:1}
    if [[ $ch != ' ' ]] && ((RANDOM % 100 < p)); then out+=${GLY[RANDOM % ${#GLY[@]}]}; else out+=$ch; fi
  done
  printf '%s' "$out"
}

banner() {
  local rows=('╔═╗╔╦╗╔═╗╔═╗╦═╗╦ ╦╔╗╔╔╗╔╔═╗╦═╗' '║╣  ║║║ ╦║╣ ╠╦╝║ ║║║║║║║║╣ ╠╦╝' '╚═╝═╩╝╚═╝╚═╝╩╚═╚═╝╝╚╝╝╚╝╚═╝╩╚═') r f
  echo
  if ((ANIM)); then
    hide_cursor
    for f in 70 45 20; do
      for r in 0 1 2; do printf '\e[K  %s\n' "$(c "1;$C_R" "$(glitch "${rows[r]}" "$f")")"; done
      printf '\e[3A'; sleep 0.06
    done
    show_cursor
  fi
  for r in 0 1 2; do printf '%s  %s\n' "$CR" "$(c "1;$C_R" "${rows[r]}")"; done
  echo "  $(c "$C_Y" '✚') $(c "1;$C_T" 'DOTFILES BREACH PROTOCOL') $(c "$C_D" '// hyprland · quickshell · settings app · greetd')"
  echo
  info "operator  ${USER:-$(id -un)}@${HOSTNAME:-node}"
  info "payload   $(tilde "$REPO")"
  echo
}

section() {
  local t=${1^^} p
  echo
  if ((ANIM)); then
    for p in 80 50 20; do printf '\r\e[K  %s %s' "$(c "$C_R" '▌▌')" "$(c "1;$C_W" "$(glitch "$t" "$p")")"; sleep 0.03; done
  fi
  printf '%s  %s %s %s\n' "$CR" "$(c "$C_R" '▌▌')" "$(c "1;$C_W" "$t")" "$(c "$C_D" "$(rep '─' $((W - 6 - ${#t})))")"
}

panel() { # panel "Title" line...
  local title=$1 line inner=$((W - 4)); shift
  printf '  %s%s%s\n' "$(c "$C_R2" '┏━[ ')" "$(c "1;$C_R" "$title")" "$(c "$C_R2" " ]$(rep '━' $((W - 7 - ${#title})))┓")"
  for line in "$@"; do
    ((${#line} > inner)) && line="${line:0:$((inner - 1))}…"
    printf '  %s %s %s\n' "$(c "$C_R2" '┃')" "$(c "$C_T" "$(printf '%-*s' "$inner" "$line")")" "$(c "$C_R2" '┃')"
  done
  printf '  %s\n' "$(c "$C_R2" "┗$(rep '━' $((W - 2)))┛")"
}

bar() { # bar current total label
  local cur=$1 tot=$2 label=${3:-} wd=30 f i full="" empty=""
  ((FANCY)) || return 0
  ((tot > 0)) || tot=1
  f=$((cur * wd / tot))
  for ((i = 0; i < wd; i++)); do if ((i < f)); then full+='▰'; else empty+='▱'; fi; done
  ((${#label} > 26)) && label="…${label: -25}"
  printf '\r\e[K  %s%s%s%s %3d%%  %s' "$(c "$C_R2" '▐')" "$(c "$C_R" "$full")" "$(c "$C_D" "$empty")" "$(c "$C_R2" '▌')" \
         $((cur * 100 / tot)) "$(c "$C_D" "$label")"
}
bar_done() { if ((FANCY)); then printf '\r\e[K'; fi; }

spin() { # spin "label" cmd...   (always returns 0; warns on failure)
  local label=$1; shift
  if ((!FANCY)); then
    info "$label"; "$@" || warn "$label: finished with warnings"; return 0
  fi
  local fr=('▰▱▱▱▱' '▱▰▱▱▱' '▱▱▰▱▱' '▱▱▱▰▱' '▱▱▱▱▰' '▱▱▱▰▱' '▱▱▰▱▱' '▱▰▱▱▱') i=0 pid rc=0
  hide_cursor
  "$@" & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    printf '\r\e[K  %s %s' "$(c "$C_R" "${fr[i % 8]}")" "$label"; i=$((i + 1)); sleep 0.08
  done
  wait "$pid" || rc=$?
  printf '\r\e[K'; show_cursor
  if ((rc == 0)); then ok "$label"; else warn "$label  $(c "$C_D" '(some files skipped, continuing)')"; fi
  return 0
}

confirm() {
  if ((YES)); then return 0; fi
  local a
  read -rp "  $(c "$C_D" '[') $(c "1;$C_Y" 'AUTHORIZE') $(c "$C_D" ']') $1 $(c "$C_D" '[y/N]') " a || return 1
  [[ $a =~ ^[Yy]$ ]]
}

need_sudo() {
  [[ -n $SUDO_KEEPALIVE ]] && return 0
  command -v sudo >/dev/null || die "sudo is not installed (install it as root: pacman -S sudo)"
  info "elevating privileges (sudo)"
  sudo -v || die "sudo failed"
  ( while true; do sudo -n true 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
  SUDO_KEEPALIVE=$!
}
cleanup() {
  show_cursor
  if [[ -n $SUDO_KEEPALIVE ]]; then kill "$SUDO_KEEPALIVE" 2>/dev/null || true; fi
  if [[ -n $SYNC_LIST ]]; then rm -f "$SYNC_LIST"; fi
}
trap cleanup EXIT
trap 'echo; exit 130' INT
trap 'show_cursor; echo "  [FAIL] unexpected error at line $LINENO: $BASH_COMMAND" >&2' ERR

# ================================================================ helpers ===
# shellcheck disable=SC2053   # glob match is intended
matches() { local p=$1 e; shift; for e in "$@"; do [[ $p == $e ]] && return 0; done; return 1; }
excluded() { matches "$1" "${EXCLUDES[@]}"; }
is_installed() { [[ -f $MANIFEST ]]; }
have() { command -v "$1" >/dev/null 2>&1; }
is_text() { grep -Iq . "$1" 2>/dev/null; }

run_as() { local kind=$1; shift; if [[ $kind == root ]]; then sudo "$@"; else "$@"; fi; }

needs_rehome() { ((REHOME)) && is_text "$1" && grep -qF "$OLD_HOME" "$1"; }

put_file() { # put_file <home|root> <src> <dest>
  local kind=$1 src=$2 dest=$3
  run_as "$kind" mkdir -p "$(dirname "$dest")"
  run_as "$kind" cp -a --remove-destination "$src" "$dest"
  if needs_rehome "$src"; then run_as "$kind" sed -i "s|$OLD_HOME|$HOME|g" "$dest"; fi
}

same_file() { # same_file <src> <dest>   (compares the way put_file would write it)
  if needs_rehome "$1"; then cmp -s <(sed "s|$OLD_HOME|$HOME|g" "$1") "$2"; else cmp -s "$1" "$2"; fi
}

prune_dirs() { # remove now-empty parent dirs after deleting a file
  local kind=$1 d; d=$(dirname "$2")
  if [[ $kind == home ]]; then
    while [[ $d != "$HOME" && $d != / ]] && rmdir "$d" 2>/dev/null; do d=$(dirname "$d"); done
  else
    while [[ $d != / && $d != /etc && $d != /usr ]] && sudo rmdir "$d" 2>/dev/null; do d=$(dirname "$d"); done
  fi
}

read_list() { # read_list <file>  -> entries without comments / blank lines
  [[ -f $1 ]] || return 0
  sed -E 's/#.*//; s/^[[:space:]]+//; s/[[:space:]]+$//' "$1" | grep -v '^$' || true
}

font_present() { local out pat; out=$(fc-list 2>/dev/null || true); out=${out// /}; pat=${1// /}; grep -qiF -- "$pat" <<< "$out"; }   # ignores spaces: "JetBrains Mono" matches "JetBrainsMono Nerd Font"

ensure_filesdb() { # pacman -F needs the files database; refreshing it needs sudo (skipped in read-only doctor)
  ((FILESDB)) && return 0
  ((READONLY)) && return 1
  spin "Refreshing pacman file database" sudo pacman -Fy
  FILESDB=1
}

wrap_rows() { fold -s -w $((W - 8)) <<< "$1"; }

repo_mentions() { grep -rIqw --exclude-dir=.git -- "$1" "$REPO/home" "$REPO/etc" 2>/dev/null; }
repo_mentions_fixed() { grep -rIqiF --exclude-dir=.git -- "$1" "$REPO/home" "$REPO/etc" 2>/dev/null; }

# ================================================================ preflight =
preflight() {
  [[ -f /etc/arch-release ]] || die "this installer is for Arch Linux (no /etc/arch-release)"
  have pacman || die "pacman not found"
  if ! ping -c1 -W3 archlinux.org >/dev/null 2>&1 && ! curl -fsI --max-time 5 https://archlinux.org >/dev/null 2>&1; then
    warn "no internet connection detected - package installs will fail"
  fi
}

check_repo() { # the new settings app + the hyprland wiring must be in the repo
  local f miss=() hl="$REPO/home/.config/hypr/hyprland.lua" an="$REPO/home/.config/hypr/animations.lua"
  for f in "${SETTINGS_FILES[@]}"; do [[ -f $REPO/$SETTINGS_DIR/$f ]] || miss+=("$f"); done
  if ((${#miss[@]})); then
    warn "settings app incomplete in the repo - missing: ${miss[*]}"
    warn "fix: extract the latest settings.tar.gz into ~/.config/quickshell, then run dotsync && dotpush"
  else
    ok "settings app is in the repo (${#SETTINGS_FILES[@]} files)"
  fi
  if [[ -f $hl ]]; then
    grep -q 'qs -c settings' "$hl" || warn "hyprland.lua has no 'qs -c settings' autostart / keybind (SUPER+I) for the settings app"
  else
    warn "home/.config/hypr/hyprland.lua is not in the repo - run dotsync first"
  fi
  if [[ -f $an ]] && ! grep -q 'namespace *= *"settings"' "$an"; then
    warn "animations.lua has no layer rule for namespace \"settings\" (the panel will double-animate)"
  fi
  return 0
}

# ============================================================== packages ====
load_sync_list() {
  [[ -n $SYNC_LIST ]] && rm -f "$SYNC_LIST"
  SYNC_LIST=$(mktemp); pacman -Slq 2>/dev/null | sort -u > "$SYNC_LIST"
}
in_repos()  { grep -qxF -- "$1" "$SYNC_LIST"; }
satisfied() { pacman -T "$1" >/dev/null 2>&1; }          # installed, or provided by something installed

queue_entry() { # queue_entry "a|b" or "aur:x"  -> NATIVE / AUR (skips what is already installed)
  local entry=$1 alt; local -a alts
  if [[ $entry == aur:* ]]; then
    entry=${entry#aur:}
    satisfied "$entry" || AUR+=("$entry")
    return 0
  fi
  IFS='|' read -ra alts <<< "$entry"
  for alt in "${alts[@]}"; do satisfied "$alt" && return 0; done
  for alt in "${alts[@]}"; do if in_repos "$alt"; then NATIVE+=("$alt"); return 0; fi; done
  AUR+=("${alts[0]}")                                       # not in the official repos -> try the AUR
}

scan_deps() { # add packages for tools / fonts the configs use but this machine lacks
  local row bin pkg name found=() have_fc=0
  for row in "${DEP_MAP[@]}"; do
    bin=${row%%|*}; pkg=${row#*|}
    have "$bin" && continue
    repo_mentions "$bin" || continue
    found+=("$bin"); queue_entry "$pkg"
  done
  if have fc-list; then have_fc=1; fi
  if ((have_fc)); then
    for row in "${FONT_MAP[@]}"; do
      name=${row%%|*}; pkg=${row#*|}
      [[ $pkg == bundled ]] && continue
      font_present "$name" && continue
      repo_mentions_fixed "$name" || continue
      found+=("font:$name"); queue_entry "$pkg"
    done
  fi
  if ((${#found[@]})); then info "configs also use: ${found[*]}"; fi
}

scan_zsh_paths() { # files under /usr that .zshrc loads but are missing -> owning package via pacman -F
  local rc="$REPO/home/.zshrc" p pkg
  [[ -f $rc ]] || return 0
  while IFS= read -r p; do
    [[ -e $p ]] && continue
    if ensure_filesdb; then
      pkg=$(pacman -Fq "$p" 2>/dev/null | sed -n 1p || true)
      if [[ -n $pkg ]]; then queue_entry "${pkg##*/}"; info ".zshrc loads $p -> ${pkg##*/}"
      else warn ".zshrc loads $p but no package provides it"; fi
    else
      warn ".zshrc loads $p which is missing (run install to resolve the package)"
    fi
  done < <(grep -oE '/usr/share/[A-Za-z0-9._/+-]+\.(zsh|sh)' "$rc" | sort -u || true)
  return 0
}

build_queue() {
  NATIVE=(); AUR=()
  local e
  while IFS= read -r e; do [[ -n $e ]] && queue_entry "$e"; done < <(read_list "$REPO/packages.txt")
  while IFS= read -r e; do [[ -n $e ]] && queue_entry "aur:$e"; done < <(read_list "$REPO/packages-aur.txt")
  scan_deps
  scan_zsh_paths
  greeter_check
  if ((${#NATIVE[@]})); then mapfile -t NATIVE < <(printf '%s\n' "${NATIVE[@]}" | awk '!s[$0]++'); fi
  if ((${#AUR[@]}));    then mapfile -t AUR    < <(printf '%s\n' "${AUR[@]}"    | awk '!s[$0]++'); fi
}

ensure_aur_helper() {
  AUR_HELPER=$(command -v paru || command -v yay || true)
  [[ -n $AUR_HELPER ]] && return 0
  info "no AUR helper found - building yay-bin"
  local tmp; tmp=$(mktemp -d)
  if git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin" \
     && ( cd "$tmp/yay-bin" && makepkg -si --noconfirm ); then
    AUR_HELPER=$(command -v yay || true)
  fi
  rm -rf "$tmp"
  [[ -n $AUR_HELPER ]] || warn "could not set up an AUR helper - AUR packages will be skipped"
}

install_packages() { # install_packages [ask]
  section "Toolchain // packages"
  if [[ ${1:-} == ask ]]; then
    confirm "Run a full system upgrade (pacman -Syu) and install missing packages?" || { warn "skipped packages"; return 0; }
  fi
  need_sudo
  info "full system upgrade first (the only supported way to install on Arch)"
  sudo pacman -Syu --noconfirm || die "pacman -Syu failed - fix that and re-run"
  load_sync_list
  build_queue

  if ((${#NATIVE[@]} == 0 && ${#AUR[@]} == 0)); then ok "all packages already installed"; return 0; fi
  local rows=() arows=() p
  mapfile -t rows  < <(wrap_rows "official (${#NATIVE[@]}): ${NATIVE[*]:-none}")
  mapfile -t arows < <(wrap_rows "AUR (${#AUR[@]}): ${AUR[*]:-none}")
  rows+=("" "${arows[@]}")
  panel "PACKAGE QUEUE" "${rows[@]}"
  echo

  if ((${#NATIVE[@]})); then
    if sudo pacman -S --needed --noconfirm "${NATIVE[@]}"; then ok "official packages installed"
    else
      warn "bulk install failed - retrying one package at a time"
      for p in "${NATIVE[@]}"; do sudo pacman -S --needed --noconfirm "$p" || FAILED+=("$p"); done
    fi
  fi
  if ((${#AUR[@]})); then
    ensure_aur_helper
    if [[ -n $AUR_HELPER ]]; then
      local flags=(-S --needed --noconfirm)
      case ${AUR_HELPER##*/} in
        paru) flags+=(--skipreview) ;;
        *)    flags+=(--answerdiff None --answerclean None --removemake) ;;
      esac
      for p in "${AUR[@]}"; do "$AUR_HELPER" "${flags[@]}" "$p" || FAILED+=("aur:$p"); done
    else
      for p in "${AUR[@]}"; do FAILED+=("aur:$p"); done
    fi
  fi
  return 0
}

# ================================================================== fonts ===
fetch_rajdhani() { # fallback when the repo does not bundle the font
  local dir="$HOME/.local/share/fonts/Rajdhani" w base=https://raw.githubusercontent.com/google/fonts/main/ofl/rajdhani
  mkdir -p "$dir"
  for w in Light Regular Medium SemiBold Bold; do curl -fsSL -o "$dir/Rajdhani-$w.ttf" "$base/Rajdhani-$w.ttf" || return 1; done
}

ensure_fonts() {
  have fc-cache || return 0
  fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
  if repo_mentions_fixed Rajdhani && ! font_present Rajdhani; then
    info "Rajdhani is not bundled in the repo - downloading it"
    if fetch_rajdhani; then fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true; ok "Rajdhani installed"
    else warn "could not download Rajdhani - the settings app and launcher will fall back to another font"; FAILED+=("font:Rajdhani"); fi
  fi
}

# ================================================================== backup ==
backup_one() { # backup_one <dest> <home|root>
  local dest=$1 kind=$2 t
  [[ -e $dest || -L $dest ]] || return 0
  if [[ $kind == home ]]; then t="$BACKUP_DIR/home/${dest#"$HOME"/}"; else t="$BACKUP_DIR/root/${dest#/}"; fi
  [[ -e $t || -L $t ]] && return 0
  run_as "$kind" mkdir -p "$(dirname "$t")"
  run_as "$kind" cp -a "$dest" "$t"
}

snap_user() {
  tar -czf "$BACKUP_DIR/user-snapshot.tar.gz" -C "$HOME" --ignore-failed-read --warning=no-file-changed \
      --exclude='.config/*/Cache' --exclude='.config/*/cache' --exclude='.config/*/Code Cache' \
      --exclude='.config/*/GPUCache' --exclude='.config/*/Service Worker' \
      --exclude='.config/google-chrome' --exclude='.config/chromium' --exclude='.config/discord' \
      "$@" 2>/dev/null
}
snap_system() { sudo tar -czf "$BACKUP_DIR/system-snapshot.tar.gz" -C / --ignore-failed-read "$@" 2>/dev/null; }
snap_meta() {
  pacman -Qqen > "$BACKUP_DIR/pacman-explicit.txt" 2>/dev/null || true
  pacman -Qqem > "$BACKUP_DIR/pacman-aur.txt" 2>/dev/null || true
  systemctl list-unit-files --state=enabled --no-legend > "$BACKUP_DIR/systemd-system-enabled.txt" 2>/dev/null || true
  systemctl --user list-unit-files --state=enabled --no-legend > "$BACKUP_DIR/systemd-user-enabled.txt" 2>/dev/null || true
  if have dconf; then dconf dump / > "$BACKUP_DIR/dconf.ini" 2>/dev/null || true; fi
  return 0
}

full_snapshot() {
  section "Trace buffer // backup"
  info "-> $(tilde "$BACKUP_DIR")"
  mkdir -p "$BACKUP_DIR"
  local paths=() rpaths=() p
  for p in .config .local/bin .local/share/fonts .local/share/icons .local/share/themes .local/share/applications \
           commands .icons .themes .zshrc .zprofile .zshenv .bashrc .bash_profile .profile .gtkrc-2.0 .gitconfig; do
    [[ -e $HOME/$p || -L $HOME/$p ]] && paths+=("$p")
  done
  spin "Archiving user files (~/.config, shell rc, fonts...)" snap_user "${paths[@]}"
  for p in /etc/greetd /etc/environment /etc/xdg /etc/systemd/system /etc/udev/rules.d /etc/iwd /usr/local/bin; do
    [[ -e $p ]] && rpaths+=("${p#/}")
  done
  if ((${#rpaths[@]})); then spin "Archiving system files (greetd, systemd units...)" snap_system "${rpaths[@]}"; fi
  spin "Recording packages, services and dconf state" snap_meta
}

# ================================================================== install =
collect() { # prints  kind <TAB> src <TAB> dest
  local f rel
  if [[ -d $REPO/home ]]; then
    while IFS= read -r -d '' f; do
      rel=${f#"$REPO"/home/}
      excluded "home/$rel" && continue
      printf 'home\t%s\t%s\n' "$f" "$HOME/$rel"
    done < <(find "$REPO/home" \( -type f -o -type l \) -print0)
  fi
  if [[ -d $REPO/etc ]]; then
    while IFS= read -r -d '' f; do
      rel=${f#"$REPO"/}
      excluded "$rel" && continue
      printf 'root\t%s\t/%s\n' "$f" "$rel"
    done < <(find "$REPO/etc" \( -type f -o -type l \) -print0)
  fi
}

greeter_check() { # make sure the program greetd launches is installed
  local cfg="$REPO/etc/greetd/config.toml" cmd tok pkg prev="" toks=()
  [[ -f $cfg ]] || return 0
  cmd=$(sed -nE 's/^[[:space:]]*command[[:space:]]*=[[:space:]]*"(.*)"[[:space:]]*$/\1/p' "$cfg" | sed -n 1p || true)
  [[ -n $cmd ]] || return 0
  for tok in $cmd; do
    if [[ -z $prev || $prev == -- || $prev == --cmd ]] && [[ $tok != -* ]]; then toks+=("$tok"); fi
    prev=$tok
  done
  for tok in "${toks[@]}"; do
    tok=${tok##*/}
    have "$tok" && continue
    [[ " ${NATIVE[*]} " == *" ${tok,,} "* ]] && continue      # already queued (e.g. Hyprland -> hyprland)
    info "greetd launches '$tok' but it is not installed"
    if ensure_filesdb; then
      pkg=$(pacman -Fq "/usr/bin/$tok" 2>/dev/null | sed -n 1p || true)
      if [[ -n $pkg ]]; then queue_entry "${pkg##*/}"; else warn "no package found for '$tok' - install your greeter by hand"; fi
    fi
  done
  return 0
}

enable_services() {
  section "Services"
  if [[ -d /etc/greetd ]] && have greetd; then
    if confirm "Enable greetd as the login screen (replaces any other display manager)?"; then
      sudo systemctl enable -f greetd.service && ok "greetd enabled (takes effect on next boot)" || warn "could not enable greetd"
    fi
  fi
  if have nmcli; then
    if sudo systemctl enable NetworkManager.service; then
      ok "NetworkManager enabled (takes over Wi-Fi after a reboot)"
      # only one thing should manage the network; no --now, so this session stays online
      sudo systemctl disable iwd.service systemd-networkd.service 2>/dev/null || true
      if grep -qs 'wifi.backend=iwd' /etc/NetworkManager/conf.d/wifi_backend.conf; then
        sudo rm /etc/NetworkManager/conf.d/wifi_backend.conf && ok "removed the iwd backend setting"
      fi
      info "after rebooting, join Wi-Fi with:  nmcli device wifi connect \"NAME\" --ask"
    else warn "could not enable NetworkManager"; fi
  else warn "NetworkManager is not installed - run:  sudo pacman -S networkmanager"; fi
  if [[ -f $HOME/.config/systemd/user/watchcmds.service ]]; then
    systemctl --user daemon-reload 2>/dev/null || true
    if systemctl --user enable --now watchcmds.service 2>/dev/null; then ok "watchcmds user service enabled"
    else warn "run after login:  systemctl --user enable --now watchcmds.service"; fi
  fi
  local groups; groups=$(id -nG)
  if ! grep -qw video <<< "$groups"; then
    sudo usermod -aG video "$USER" && ok "added $USER to the video group (brightness control; log out/in)" || true
  fi
  local shell; shell=$(getent passwd "$USER" | cut -d: -f7)
  if [[ -f $HOME/.zshrc ]] && have zsh && [[ $shell != */zsh ]] && confirm "Make zsh your login shell?"; then
    sudo chsh -s "$(command -v zsh)" "$USER" && ok "login shell -> zsh" || warn "chsh failed"
  fi
  return 0
}

check_sources() { # files the installed .zshrc sources that do not exist
  local rc="$HOME/.zshrc" line f
  [[ -f $rc ]] || return 0
  while IFS= read -r line; do
    f=$(sed -E 's/^[[:space:]]*(source|\.)[[:space:]]+//; s/[[:space:]]*(#.*)?$//; s/^["'\'']//; s/["'\'']$//' <<< "$line")
    f=${f/#\~/$HOME}; f=${f//\$HOME/$HOME}; f=${f//\$\{HOME\}/$HOME}
    [[ $f == /* && ! -e $f ]] && warn ".zshrc sources $f, which does not exist on this machine"
  done < <(grep -E '^[[:space:]]*(source|\.)[[:space:]]+' "$rc" || true)
  return 0
}

final_check() {
  section "Verification"
  local b missing=() f
  for b in "${REQUIRED[@]}"; do have "$b" || missing+=("$b"); done
  have Hyprland || have hyprland || missing+=("hyprland")
  if ((${#missing[@]})); then warn "missing programs: ${missing[*]}"; else ok "all required programs are on PATH"; fi
  local s="$HOME/.config/quickshell/settings" q miss=()
  for f in "${SETTINGS_FILES[@]}"; do [[ -f $s/$f ]] || miss+=("$f"); done
  if ((${#miss[@]})); then warn "settings app is missing files: ${miss[*]}"; else ok "settings app installed  (SUPER+I, or: qs -c settings ipc call settings toggle)"; fi
  for q in launcher notifs sparks; do
    [[ -f $HOME/.config/quickshell/$q/shell.qml ]] || warn "quickshell config '$q' has no shell.qml (hyprland.lua may start it)"
  done
  if have fc-list; then
    if font_present Rajdhani; then ok "Rajdhani font found"; else warn "Rajdhani font not found"; fi
  fi
  check_sources
  return 0
}

do_doctor() {
  section "Doctor // read-only check"
  READONLY=1
  preflight
  check_repo
  load_sync_list
  if [[ ! -s $SYNC_LIST ]]; then warn "pacman's package database is empty - run: sudo pacman -Sy   (results below are incomplete)"; fi
  build_queue
  if ((${#NATIVE[@]} + ${#AUR[@]})); then
    warn "not installed:  official: ${NATIVE[*]:-none}   AUR: ${AUR[*]:-none}"
  else
    ok "all packages from the lists and configs are present"
  fi
  final_check
}

do_install() {
  section "Breach protocol // install"
  preflight
  check_repo
  local plan=() line kind src dest rows=() shown=0 max=16
  mapfile -t plan < <(collect)
  ((${#plan[@]})) || die "nothing to install - run this from the repo root"
  for line in "${plan[@]}"; do
    IFS=$'\t' read -r kind src dest <<< "$line"
    if ((shown < max)); then rows+=("$([[ $kind == root ]] && echo 'sys ' || echo 'home')  $(tilde "$dest")"); fi
    shown=$((shown + 1))
  done
  if ((${#plan[@]} > max)); then rows+=("... and $((${#plan[@]} - max)) more files"); fi
  if ((REHOME)); then rows+=("" "paths: $OLD_HOME -> $HOME inside installed configs"); fi
  ((DEPS)) && rows+=("" "packages: packages.txt, packages-aur.txt + config scan")
  panel "PAYLOAD // ${#plan[@]} files" "${rows[@]}"
  echo
  confirm "Install? Your current setup is backed up first." || die "aborted"

  need_sudo
  BACKUP_DIR="$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S)"
  full_snapshot
  mkdir -p "$STATE_DIR"; : > "$MANIFEST"
  echo "BACKUP_DIR=$BACKUP_DIR" > "$META"

  if ((DEPS)); then install_packages; fi

  section "Uploading daemons"
  local i=0 total=${#plan[@]}
  for line in "${plan[@]}"; do
    IFS=$'\t' read -r kind src dest <<< "$line"
    backup_one "$dest" "$kind"
    put_file "$kind" "$src" "$dest"
    printf '%s\t%s\n' "$kind" "$dest" >> "$MANIFEST"
    i=$((i + 1)); bar "$i" "$total" "$(basename "$dest")"
  done
  bar_done
  ok "Copied $total files"
  if [[ -d $HOME/commands ]]; then chmod +x "$HOME"/commands/* 2>/dev/null || true; fi

  if ((DEPS)); then ensure_fonts; fi

  if [[ -f $REPO/extras/dconf.ini ]] && have dconf && confirm "Load extras/dconf.ini (GTK / theme settings)?"; then
    if dconf load / < "$REPO/extras/dconf.ini"; then echo "dconf" >> "$MANIFEST"; ok "dconf settings loaded"; else warn "dconf load failed"; fi
  fi

  if ((DEPS)); then enable_services; fi
  final_check

  echo
  local fail_rows=()
  if ((${#FAILED[@]})); then fail_rows=("Failed (install by hand): ${FAILED[*]}" ""); fi
  panel "BREACH SUCCESSFUL" \
    "Files:   $total" "Backup:  $(tilde "$BACKUP_DIR")" "" "${fail_rows[@]}" \
    "Reboot (or log out/in) so greetd, groups and shell apply." \
    "Settings app: SUPER+I    Re-run ./install.sh to uninstall."
}

# ================================================================= update ===
do_update() {
  section "Patch protocol // update"
  is_installed || die "not installed yet - run './install.sh install' first"
  # shellcheck disable=SC1090
  source "$META"
  [[ -d ${BACKUP_DIR:-} ]] || die "backup dir ${BACKUP_DIR:-?} is gone - uninstall, then install again"

  if [[ $SKIP_PULL != 1 && -d $REPO/.git ]] && have git && confirm "Fetch the latest version from git first?"; then
    git -C "$REPO" pull --rebase --autostash || die "git pull failed (conflicts in the repo?)"
    local args=(update --skip-pull); ((YES)) && args+=(--yes); ((DEPS)) || args+=(--no-deps)
    exec bash "$REPO/install.sh" "${args[@]}"
  fi
  check_repo

  local plan=() line kind src dest add=() chg=() rem=() rows=()
  mapfile -t plan < <(collect)
  declare -A want=()
  for line in "${plan[@]}"; do
    IFS=$'\t' read -r kind src dest <<< "$line"
    want[$dest]=$kind
    if [[ ! -e $dest && ! -L $dest ]]; then add+=("$line"); elif ! same_file "$src" "$dest"; then chg+=("$line"); fi
  done
  while IFS=$'\t' read -r kind dest; do
    [[ $kind == home || $kind == root ]] || continue
    [[ -n ${want[$dest]:-} ]] || rem+=("$kind"$'\t'"$dest")
  done < "$MANIFEST"

  local n=$((${#add[@]} + ${#chg[@]} + ${#rem[@]}))
  if ((n == 0)); then
    panel "NO FILE DELTA" "Installed files already match the repo."
  else
    for line in "${add[@]}"; do IFS=$'\t' read -r kind src dest <<< "$line"; rows+=("+ new      $(tilde "$dest")"); done
    for line in "${chg[@]}"; do IFS=$'\t' read -r kind src dest <<< "$line"; rows+=("~ changed  $(tilde "$dest")"); done
    for line in "${rem[@]}"; do IFS=$'\t' read -r kind dest <<< "$line"; rows+=("- removed  $(tilde "$dest")"); done
    if ((${#rows[@]} > 20)); then local more=$((${#rows[@]} - 20)); rows=("${rows[@]:0:20}" "... and $more more"); fi
    panel "DELTA // ${#add[@]} new ${#chg[@]} changed ${#rem[@]} removed" "${rows[@]}"
    echo
    confirm "Apply? (overwritten files are saved to the backup first)" || die "aborted"
    need_sudo
    local UPD="$BACKUP_DIR/updates/$(date +%Y%m%d-%H%M%S)" t orig i=0
    save_old() {
      [[ -e $1 || -L $1 ]] || return 0
      if [[ $2 == home ]]; then t="$UPD/home/${1#"$HOME"/}"; else t="$UPD/root/${1#/}"; fi
      run_as "$2" mkdir -p "$(dirname "$t")"; run_as "$2" cp -a "$1" "$t"
    }
    section "Patching daemons"
    for line in "${add[@]}"; do
      IFS=$'\t' read -r kind src dest <<< "$line"
      backup_one "$dest" "$kind"; put_file "$kind" "$src" "$dest"
      i=$((i + 1)); bar "$i" "$n" "$(basename "$dest")"
    done
    for line in "${chg[@]}"; do
      IFS=$'\t' read -r kind src dest <<< "$line"
      save_old "$dest" "$kind"; put_file "$kind" "$src" "$dest"
      i=$((i + 1)); bar "$i" "$n" "$(basename "$dest")"
    done
    for line in "${rem[@]}"; do
      IFS=$'\t' read -r kind dest <<< "$line"
      save_old "$dest" "$kind"
      run_as "$kind" rm -f -- "$dest"; prune_dirs "$kind" "$dest"
      if [[ $kind == home ]]; then orig="$BACKUP_DIR/home/${dest#"$HOME"/}"; else orig="$BACKUP_DIR/root/${dest#/}"; fi
      if [[ -e $orig || -L $orig ]]; then run_as "$kind" cp -a "$orig" "$dest"; fi
      i=$((i + 1)); bar "$i" "$n" "$(basename "$dest")"
    done
    bar_done
    ok "Synced $n files"
    { for line in "${plan[@]}"; do IFS=$'\t' read -r kind src dest <<< "$line"; printf '%s\t%s\n' "$kind" "$dest"; done
      if grep -qx dconf "$MANIFEST"; then echo dconf; fi; true; } > "$MANIFEST.new" && mv "$MANIFEST.new" "$MANIFEST"
    if [[ -d $HOME/commands ]]; then chmod +x "$HOME"/commands/* 2>/dev/null || true; fi
  fi

  if ((DEPS)); then
    install_packages ask
    ensure_fonts
  fi
  final_check
  echo
  panel "DAEMONS PATCHED" "+${#add[@]} new   ~${#chg[@]} changed   -${#rem[@]} removed" "" "Reload:  hyprctl reload   (quickshell reloads itself)"
}

# ============================================================== uninstall ===
do_uninstall() {
  section "Purge protocol // uninstall"
  is_installed || die "not installed (no manifest at $MANIFEST)"
  # shellcheck disable=SC1090
  source "$META"
  [[ -d ${BACKUP_DIR:-} ]] || warn "backup dir ${BACKUP_DIR:-?} is gone - files will be removed but can't be restored"
  panel "RESTORE POINT" "Backup:   $(tilde "${BACKUP_DIR:-?}")" "Entries:  $(grep -c . "$MANIFEST")"
  echo
  confirm "Uninstall Edgerunner-dotfiles and restore your old setup?" || die "aborted"
  need_sudo

  section "Purging daemons"
  local kind path i=0 total
  total=$(grep -c . "$MANIFEST" || true)
  while IFS=$'\t' read -r kind path; do
    case $kind in
      home|root) run_as "$kind" rm -f -- "$path"; prune_dirs "$kind" "$path" ;;
      dconf) if [[ -f ${BACKUP_DIR:-}/dconf.ini ]]; then dconf load / < "$BACKUP_DIR/dconf.ini" || true
             else warn "no dconf backup to restore"; fi ;;
    esac
    i=$((i + 1)); bar "$i" "$total" "$(basename "${path:-$kind}")"
  done < "$MANIFEST"
  bar_done
  ok "Removed $total entries"
  if [[ -d ${BACKUP_DIR:-} ]]; then
    if [[ -d $BACKUP_DIR/home ]]; then cp -a "$BACKUP_DIR/home/." "$HOME/" && ok "Restored your user files"; fi
    if [[ -d $BACKUP_DIR/root ]]; then sudo cp -a "$BACKUP_DIR/root/." / && ok "Restored your system files"; fi
  fi
  rm -rf "$STATE_DIR"
  echo
  panel "TRACES WIPED" "Backup kept at: $(tilde "${BACKUP_DIR:-?}")" "Installed packages and enabled services were left alone."
}

do_status() {
  section "Node status"
  if is_installed; then
    # shellcheck disable=SC1090
    source "$META"
    panel "DAEMON ACTIVE // installed" "Entries:  $(grep -c . "$MANIFEST")" "Backup:   $(tilde "$BACKUP_DIR")"
  else
    local olds=() b
    for b in "$BACKUP_ROOT"/*; do olds+=("$(tilde "$b")"); done
    panel "NODE CLEAN // not installed" "${olds[@]:-No old backups found}"
  fi
}

# =================================================================== menu ===
MENU_CHOICE=""
menu() {
  local items labels sel=0 key k2 i n
  if is_installed; then
    items=(update doctor uninstall status quit)
    labels=("UPDATE      pull latest, sync files + packages" "DOCTOR      check dependencies (read-only)" "UNINSTALL   purge daemons, restore old setup" "STATUS      node + backup info" "QUIT        jack out")
  else
    items=(install deps doctor status quit)
    labels=("INSTALL     back up build, install packages + dotfiles" "DEPS        install / verify packages and fonts only" "DOCTOR      check dependencies (read-only)" "STATUS      node + backup info" "QUIT        jack out")
  fi
  n=${#items[@]}
  echo "  $(c "$C_D" '[') $(c "1;$C_R" 'SELECT PROTOCOL') $(c "$C_D" ']')  $(c "$C_D" '↑/↓ or j/k · enter · q')"; echo
  hide_cursor
  while true; do
    for i in "${!items[@]}"; do
      if ((i == sel)); then printf '\e[K  %s %s\n' "$(c "$C_R" '▶')" "$(c "1;38;5;16;48;5;196" " 0x0$((i + 1))  ${labels[i]} ")"
      else printf '\e[K     %s  %s\n' "$(c "$C_D" "0x0$((i + 1))")" "$(c "$C_T" "${labels[i]}")"; fi
    done
    IFS= read -rsn1 key || key=q
    if [[ $key == $'\e' ]]; then k2=""; read -rsn2 -t 0.05 k2 || true; key=$k2; fi
    case $key in
      '[A'|k) sel=$(((sel + n - 1) % n)) ;;
      '[B'|j) sel=$(((sel + 1) % n)) ;;
      q|Q) MENU_CHOICE=quit; break ;;
      '') MENU_CHOICE=${items[sel]}; break ;;
    esac
    printf '\e[%dA' "$n"
  done
  show_cursor
}

do_deps() {
  section "Dependencies"
  preflight
  check_repo
  install_packages ask
  ensure_fonts
  final_check
  if ((${#FAILED[@]})); then warn "failed: ${FAILED[*]}"; fi
}

# ==================================================================== main ===
usage() { sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

main() {
  local cmd="" a
  for a in "$@"; do
    case $a in
      -y|--yes) YES=1 ;;
      --fast) ANIM=0 ;;
      --no-deps) DEPS=0 ;;
      --skip-pull) SKIP_PULL=1 ;;
      install|uninstall|status|update|deps|doctor) cmd=$a ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown argument: $a   (try --help)" ;;
    esac
  done
  [[ $EUID -eq 0 ]] && die "run as your normal user (sudo is used only where needed)"
  if [[ -z $cmd ]]; then
    if [[ -t 0 && -t 1 ]]; then cmd=menu; elif is_installed; then cmd=update; else cmd=install; fi
  fi
  banner
  if [[ $cmd == menu ]]; then menu; cmd=$MENU_CHOICE; fi
  case $cmd in
    install)   if is_installed; then die "already installed - use update, or uninstall first"; fi; do_install ;;
    uninstall) do_uninstall ;;
    update)    do_update ;;
    deps)      do_deps ;;
    doctor)    do_doctor ;;
    status)    do_status ;;
    *)         echo "  $(c "$C_D" '>> jacked out.')" ;;
  esac
  echo
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
