#!/usr/bin/env bash
#
# install.sh — Bootstrap post-formattazione per CachyOS / ThinkPad L14 Gen5 AMD.
# Ripristina pacchetti, config di sistema, fingerprint (PAM) e theming KDE.
#
# USO:
#   ./install.sh                 esegue tutti i passi (con conferma per quelli delicati)
#   ./install.sh packages        installa solo i pacchetti
#   ./install.sh system theming  esegue solo i passi elencati
#   ASSUME_YES=1 ./install.sh     non chiede conferme (modalità non interattiva)
#
# PASSI disponibili: packages  flatpak  system  pam  theming  services
#
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib.sh"

[[ $EUID -eq 0 ]] && { err "NON eseguire come root. Lancialo da utente normale; userà sudo dove serve."; exit 1; }

# ---------------------------------------------------------------------------
# PASSO: pacchetti
# ---------------------------------------------------------------------------
step_packages() {
    info "Installazione pacchetti dai repository ufficiali"
    # tlp-pd è in conflitto con power-profiles-daemon (spesso preinstallato): con
    # --noconfirm pacman non rimuove i conflitti e TLP non verrebbe installato.
    # -Qq risponde "tlp-pd" se c'è già tlp-pd (lo "fornisce"): conta solo il nome esatto.
    if [[ $(pacman -Qq power-profiles-daemon 2>/dev/null) == power-profiles-daemon ]]; then
        sudo pacman -Rdd --noconfirm power-profiles-daemon && ok "rimosso power-profiles-daemon (lo sostituisce tlp-pd)"
    fi
    # Database e sistema aggiornati: i mirror tengono solo l'ultima versione.
    sudo pacman -Syu --noconfirm || warn "aggiornamento sistema fallito, proseguo"
    install_pkglist "pacchetti repo" "$REPO/packages/pacman.txt" \
        sudo pacman -S --needed --noconfirm

    info "Installazione pacchetti AUR"
    local helper=""
    for h in paru yay; do command -v "$h" >/dev/null 2>&1 && { helper="$h"; break; }; done
    [[ -z "$helper" ]] && warn "Nessun helper AUR (paru/yay): sono in pacman.txt, controlla il passo sopra."
    if [[ -n "$helper" ]]; then
        install_pkglist "pacchetti AUR" "$REPO/packages/aur.txt" \
            "$helper" -S --needed --noconfirm
    fi
}

# ---------------------------------------------------------------------------
# PASSO: flatpak (remote Flathub + app)
# ---------------------------------------------------------------------------
step_flatpak() {
    info "Installazione applicazioni Flatpak"
    if ! command -v flatpak >/dev/null 2>&1; then
        warn "flatpak non installato: esegui prima il passo 'packages'."
        return 1
    fi
    sudo flatpak remote-add --if-not-exists flathub \
        https://flathub.org/repo/flathub.flatpakrepo && ok "remote Flathub pronto"
    if [[ -s "$REPO/packages/flatpak.txt" ]]; then
        local apps=()
        mapfile -t apps < <(grep -vE '^\s*#|^\s*$' "$REPO/packages/flatpak.txt")
        if (( ${#apps[@]} )); then
            # Installa in blocco; gli ID già presenti vengono semplicemente saltati.
            if flatpak install -y --noninteractive flathub "${apps[@]}"; then
                ok "app Flatpak installate (${#apps[@]})"
            else
                warn "alcune app Flatpak potrebbero non essere state installate"
            fi
        else
            warn "packages/flatpak.txt non contiene app"
        fi
    else
        warn "packages/flatpak.txt vuoto o assente"
    fi
}

# ---------------------------------------------------------------------------
# PASSO: file di sistema (copia sicura in /etc, /usr/local/bin)
# ---------------------------------------------------------------------------
step_system() {
    info "Ripristino file di sistema"
    for rel in "${SYSTEM_FILES[@]}"; do
        local src="$REPO/system/$rel" dst="/$rel"
        [[ -e "$src" ]] || { skip "non nel repo: $rel"; continue; }
        sudo mkdir -p "$(dirname "$dst")"
        backup_existing "$dst" "$src" sudo
        sudo install -m "${SYSTEM_MODES[$rel]:-644}" -o root -g root "$src" "$dst" \
            || { err "copia fallita: $dst"; return 1; }
        ok "$dst"
    done
}

# ---------------------------------------------------------------------------
# PASSO: PAM fingerprint (impronta solo per sudo e finestre admin, mai a coperchio chiuso)
# ---------------------------------------------------------------------------
# Riscrive <file> togliendo OGNI riga impronta/coperchio già presente (nostre,
# di chwd "# chwd-fprintd", o messe a mano) e, se c'è un'àncora, inserisce il
# blocco una volta sola prima della prima riga che la soddisfa. Idempotente:
# se il risultato è identico non tocca nulla. Backup e sanity check prima di sostituire.
#   pam_fprint <file> [regex_àncora]
pam_fprint() {
    local target="$1" anchor="${2:-}"
    sudo test -e "$target" || { warn "PAM: $target assente, salto."; return 0; }

    sudo awk -v anchor="$anchor" '
        /check_lid[.]sh|pam_fprintd[.]so/ { next }
        /^#.*(IMPRONTA|ArchConfig|lid è chiuso|coperchio chiuso)/ { next }
        anchor != "" && $0 ~ anchor && !done {
            print "# --- INIZIO LOGICA IMPRONTA (ArchConfig): coperchio chiuso -> salta impronta ---"
            print "auth       [success=ignore default=1]  pam_exec.so quiet /usr/local/bin/check_lid.sh"
            print "auth       sufficient                  pam_fprintd.so"
            print "# --- FINE LOGICA IMPRONTA (ArchConfig) ---"
            done=1
        }
        { print }
    ' "$target" | sudo tee "$target.new" >/dev/null

    if sudo cmp -s "$target" "$target.new"; then
        sudo rm -f "$target.new"; ok "PAM già a posto: $target"; return 0
    fi
    # Sanity check: deve restare almeno una riga auth; con àncora, blocco presente e àncora preservata.
    if ! sudo grep -q '^auth' "$target.new" \
       || { [[ -n "$anchor" ]] && ! { sudo grep -q 'pam_fprintd[.]so' "$target.new" && sudo grep -qE "$anchor" "$target.new"; }; }; then
        sudo rm -f "$target.new"; err "Sanity check fallito su $target: file INVARIATO."; return 1
    fi
    sudo cp -a "$target" "$target.archconfig.bak.$(date +%F-%H%M%S)"
    sudo mv "$target.new" "$target"
    ok "PAM aggiornato: $target (backup .archconfig.bak.*)"
}

step_pam() {
    info "Configurazione fingerprint + coperchio (PAM)"
    if [[ ! -x /usr/local/bin/check_lid.sh ]]; then
        warn "/usr/local/bin/check_lid.sh non presente: esegui prima il passo 'system'."
        return 1
    fi
    pacman -Qq fprintd >/dev/null 2>&1 || warn "'fprintd' non installato: esegui prima il passo 'packages'."

    echo
    warn "Sto per modificare file PAM. Una config errata può bloccare sudo."
    warn "Tieni aperta un'altra shell già autenticata e un TTY (Ctrl+Alt+F3) di sicurezza."
    confirm "Procedo con /etc/pam.d/{sudo,polkit-1,system-auth} ?" \
        || { skip "PAM saltato su tua richiesta."; return 0; }

    # polkit-1 esiste solo in /usr/lib/pam.d: la copia in /etc ha la precedenza.
    if [[ ! -e /etc/pam.d/polkit-1 && -e /usr/lib/pam.d/polkit-1 ]]; then
        sudo cp /usr/lib/pam.d/polkit-1 /etc/pam.d/polkit-1
    fi
    # Impronta solo in sudo e polkit (finestre admin), prima di 'include system-auth'.
    # NON in system-auth: lo usa anche il login grafico (attesa del dito e KWallet chiuso);
    # login e blocco schermo usano già lo stack KDE 'kde-fingerprint'.
    pam_fprint /etc/pam.d/sudo     '^auth.*include.*system-auth' || return 1
    pam_fprint /etc/pam.d/polkit-1 '^auth.*include.*system-auth' || return 1
    pam_fprint /etc/pam.d/system-auth || return 1   # solo pulizia: toglie blocchi vecchi

    ok "PAM aggiornato. TESTA SUBITO in un'altra shell: 'sudo -k && sudo true'"
}

# ---------------------------------------------------------------------------
# PASSO: theming (dotfiles utente)
# ---------------------------------------------------------------------------
step_theming() {
    info "Ripristino theming KDE/GTK (dotfiles utente)"
    for rel in "${HOME_FILES[@]}"; do
        local src="$REPO/home/$rel" dst="$HOME/$rel"
        [[ -e "$src" ]] || { skip "non nel repo: $rel"; continue; }
        mkdir -p "$(dirname "$dst")"
        backup_existing "$dst" "$src"
        cp -aT "$src" "$dst"
        ok "$rel"
    done

    # Il tema va applicato, non solo copiato: parte sta in ~/.config/kdedefaults.
    "$REPO/tema.sh" || warn "tema non applicato: rilancia ./tema.sh dentro Plasma"

    # Avatar utente (immagine account) via AccountsService.
    set_avatar

    warn "Per vedere il tema applicato: esci e rientra dalla sessione (logout/login)."
}

# Imposta l'immagine dell'account utente (pig.jpg) tramite AccountsService.
# Idempotente: aggiorna/inserisce la voce Icon= nel file utente.
set_avatar() {
    local src="$REPO/home/$AVATAR_SRC_REL"
    [[ -f "$src" ]] || { skip "avatar non nel repo: $AVATAR_SRC_REL"; return; }
    info "Imposto avatar utente (potrebbe chiedere sudo)"
    local icon="/var/lib/AccountsService/icons/$USER"
    local uf="/var/lib/AccountsService/users/$USER"

    sudo install -D -m 644 "$src" "$icon" || { warn "avatar: copia in $icon fallita"; return; }
    cp -a "$src" "$HOME/.face" 2>/dev/null || true   # fallback per alcuni greeter

    if sudo test -f "$uf" && sudo grep -q '^\[User\]' "$uf"; then
        if sudo grep -q '^Icon=' "$uf"; then
            sudo sed -i "s|^Icon=.*|Icon=$icon|" "$uf"
        else
            sudo sed -i "/^\[User\]/a Icon=$icon" "$uf"
        fi
    else
        printf '[User]\nIcon=%s\nSystemAccount=false\n' "$icon" | sudo tee "$uf" >/dev/null
    fi
    ok "avatar impostato"
}

# ---------------------------------------------------------------------------
# PASSO: servizi
# ---------------------------------------------------------------------------
step_services() {
    info "Abilitazione servizi"
    local svcs=(tlp.service tlp-pd.service bluetooth.service tailscaled.service)
    for s in "${svcs[@]}"; do
        if systemctl list-unit-files "$s" >/dev/null 2>&1; then
            if sudo systemctl enable --now "$s" 2>/dev/null; then
                ok "$s"
            else
                warn "non abilitato: $s"
            fi
        else
            skip "non installato: $s"
        fi
    done
    sudo systemctl mask systemd-rfkill.service systemd-rfkill.socket 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Dispatcher
# ---------------------------------------------------------------------------
ALL_STEPS=(packages flatpak system pam theming services)
steps=("$@")
[[ ${#steps[@]} -eq 0 ]] && steps=("${ALL_STEPS[@]}")

info "ArchConfig bootstrap — passi: ${steps[*]}"
echo
for s in "${steps[@]}"; do
    # '|| warn' evita che un return!=0 di uno step (es. flatpak/pam non pronti)
    # abortisca l'intero script per via di 'set -e': si prosegue col prossimo.
    case "$s" in
        packages) step_packages ;;
        flatpak)  step_flatpak ;;
        system)   step_system ;;
        pam)      step_pam ;;
        theming)  step_theming ;;
        services) step_services ;;
        *) err "passo sconosciuto: $s (validi: ${ALL_STEPS[*]})"; exit 1 ;;
    esac || warn "passo '$s' terminato con errori — proseguo."
    echo
done
ok "Fatto. Riavvia o esegui logout/login per applicare tutto."
