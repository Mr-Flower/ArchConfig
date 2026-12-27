#!/usr/bin/env bash
#
# tema.sh — Applica SOLO il tema (Klassy + Breeze GTK + cursori) su qualsiasi PC
# con KDE Plasma 6.6+. Non tocca pannelli, scorciatoie né impostazioni hardware.
# Le scelte (icone, accento, pulsanti) si leggono da home/, aggiornata da backup.sh.
#
#   ./tema.sh
#
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"

CFG="$REPO/home/.config"

# Legge una chiave INI dal repo. Non uso kreadconfig6: se la chiave manca
# restituirebbe il valore di QUESTO PC.   ini <file> <gruppo> <chiave>
ini() {
    awk -F= -v g="[$2]" -v k="$3" '/^\[/ { in_g = ($0 == g) } in_g && $1 == k { print substr($0, length(k) + 2) }' "$1"
}

[[ $EUID -eq 0 ]] && { err "NON eseguire come root."; exit 1; }
[[ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]] || { err "Va lanciato dentro una sessione Plasma."; exit 1; }
command -v plasma-apply-lookandfeel >/dev/null || { err "KDE Plasma 6 non trovato."; exit 1; }

LNF="$(ini "$CFG/kdeglobals" KDE LookAndFeelPackage)"
ICONS="$(ini "$CFG/kdeglobals" Icons Theme)"
SCHEME="$(ini "$CFG/kdeglobals" General ColorScheme)"
PLASMA="$(ini "$CFG/plasmarc" Theme name)"
ICONS_BASE="$(ini "$CFG/klassy/klassyrc" SystemIconGeneration KlassyDarkIconThemeInherits)"
ACCENT="$(ini "$CFG/kdeglobals" General AccentColor)"
CURSOR="$(ini "$CFG/kcminputrc" Mouse cursorTheme)"

has_klassy() { [[ "$(plasma-apply-lookandfeel --list)" == *"$LNF"* ]]; }

info "Pacchetti"
helper="$(command -v paru || command -v yay || true)"
if [[ -n "$helper" ]]; then
    has_klassy || "$helper" -S --needed klassy-bin || true
    [[ "$ICONS $ICONS_BASE" != *Papirus* ]] || "$helper" -S --needed papirus-icon-theme || true
fi
has_klassy || {
    err "Klassy non è installato. Istruzioni per la tua distro: https://github.com/paulmcauley/klassy#installation"
    exit 1
}
ok "Klassy presente"

info "Backup delle impostazioni attuali"
for f in kdeglobals kwinrc plasmarc kcminputrc ksplashrc klassy/klassyrc gtk-3.0/settings.ini gtk-4.0/settings.ini; do
    backup_existing "$HOME/.config/$f" /dev/null
done

info "Applico il tema"
mkdir -p "$HOME/.icons" "$HOME/.config/klassy"
cp -aT "$REPO/home/.icons/$CURSOR" "$HOME/.icons/$CURSOR"
# Senza --resetLayout i pannelli restano come sono.
plasma-apply-lookandfeel --apply "$LNF"
sleep 3   # Klassy reagisce al cambio di tema scrivendo le sue impostazioni
# Dopo, non prima: il tema globale sovrascrive cursore, splash e pulsanti.
cp -a "$CFG/klassy/klassyrc" "$HOME/.config/klassy/klassyrc"
cp -a "$CFG/ksplashrc" "$HOME/.config/ksplashrc"
for key in ButtonsOnLeft ButtonsOnRight BorderSize BorderSizeAuto; do
    # Anche se vuoto: vuol dire "nessun pulsante da questo lato".
    kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key "$key" "$(ini "$CFG/kwinrc" org.kde.kdecoration2 "$key")"
done
busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null || warn "KWin non ricaricato: serve logout/login"
plasma-apply-cursortheme "$CURSOR" || warn "cursore non applicato"
# Schema colori: solo se nel repo è diverso da quello di Klassy. Prima dell'accento.
if [[ -n "$SCHEME" ]]; then
    src="$REPO/home/.local/share/color-schemes/$SCHEME.colors"
    [[ -f "$src" ]] && install -Dm644 "$src" "$HOME/.local/share/color-schemes/$SCHEME.colors"
    plasma-apply-colorscheme "$SCHEME" || warn "schema colori non applicato: $SCHEME"
fi
if [[ -n "$ACCENT" ]]; then
    IFS=, read -r r g b <<< "$ACCENT"
    plasma-apply-colorscheme --accent-color "$(printf '#%02x%02x%02x' "$r" "$g" "$b")" || warn "accento non applicato"
fi
ok "$LNF"

# Stile di Plasma (pannello): solo se nel repo è diverso da quello di Klassy.
if [[ -n "$PLASMA" ]]; then
    plasma-apply-desktoptheme "$PLASMA" || warn "stile di Plasma non applicato: $PLASMA"
fi

# Rigenera i simboli Klassy sulle icone di base scelte in klassyrc (es. Papirus).
klassy-settings --generate-system-icons || warn "icone Klassy non rigenerate"
# Tema icone: solo se nel repo è diverso da quello predefinito di Klassy.
if [[ -n "$ICONS" ]]; then
    for changer in /usr/lib/plasma-changeicons /usr/libexec/plasma-changeicons; do
        [[ -x "$changer" ]] && { "$changer" "$ICONS" || warn "icone non applicate: $ICONS è installato?"; }
    done
fi

info "App GTK"
if busctl --user call org.kde.GtkConfig /GtkConfig org.kde.GtkConfig setGtkTheme s Breeze; then
    ok "tema GTK Breeze"
else
    warn "tema GTK non impostato: servono kde-gtk-config e breeze-gtk"
fi
if command -v flatpak >/dev/null; then
    # Flathub può essere configurato di sistema, per l'utente o entrambi.
    for scope in --system --user; do
        [[ "$(flatpak remotes "$scope" --columns=name)" == *flathub* ]] || continue
        if flatpak install "$scope" -y --noninteractive flathub org.gtk.Gtk3theme.Breeze; then
            ok "Breeze per Flatpak ($scope)"
        else
            warn "Breeze per Flatpak non installato ($scope)"
        fi
    done
fi

ok "Fatto. Esci e rientra dalla sessione per vedere il tema ovunque."
