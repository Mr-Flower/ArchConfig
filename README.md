# 🚀 CachyOS Setup — ThinkPad L14 Gen 5 AMD

Guida completa post-installazione per ThinkPad L14 Gen 5 AMD con CachyOS / sistemi Arch Linux based.

La guida copre:

- ottimizzazione energetica con TLP;
- configurazione fingerprint con fallback password in modalità docked/clamshell;
- installazione software personale;
- ambiente KDE Plasma coerente;
- uso con dock, monitor esterno e coperchio chiuso;
- networking con Tailscale;
- backup/snapshot;
- sviluppo, container e gaming;
- codec, firmware, driver e ottimizzazioni Wayland;
- bootstrap automatico tramite script.

---

## ⚡ Avvio rapido automatico (TL;DR)

Questa repo ora **non è solo una guida**: contiene gli script per ripristinare tutto
da sola dopo una formattazione. La guida manuale qui sotto resta come riferimento.

### Dopo aver formattato e reinstallato CachyOS

```bash
git clone https://github.com/Mr-Flower/ArchConfig.git ~/git/ArchConfig
cd ~/git/ArchConfig
./install.sh
```

`install.sh` esegue, chiedendo conferma sui passi delicati:

| Passo | Cosa fa |
|---|---|
| `packages` | reinstalla i pacchetti repo (`packages/pacman.txt`) e AUR (`packages/aur.txt`), togliendo `power-profiles-daemon` che va in conflitto con `tlp-pd` |
| `flatpak`  | aggiunge Flathub e installa le app Flatpak (`packages/flatpak.txt`: Bambu Studio, Gear Lever, emulatori, ecc.) |
| `system`   | ripristina `/etc/plasmalogin.conf`, `check_lid.sh`, `tlp.d/10-flower.conf` (`/etc/tlp.conf` resta quello del pacchetto) |
| `pam`      | impronta+coperchio solo in `/etc/pam.d/sudo` e `polkit-1` (toglie la riga di `chwd` e i blocchi vecchi da `system-auth`; idempotente, con backup) |
| `theming`  | ripristina look KDE/GTK, applica il tema Klassy (`tema.sh`), **layout del pannello e applet**, **icona custom del launcher**, cursore WhiteSur, profilo Konsole, widget Fokus, profili energetici KDE |
| `services` | abilita `tlp`, `tlp-pd`, `bluetooth`, `tailscaled` |

Puoi anche eseguire singoli passi:

```bash
./install.sh theming          # solo il tema
./install.sh packages system  # solo pacchetti + file di sistema
ASSUME_YES=1 ./install.sh      # senza conferme (sconsigliato per PAM)
```

### Solo il tema, su un altro PC

```bash
git clone https://github.com/Mr-Flower/ArchConfig.git ~/git/ArchConfig
~/git/ArchConfig/tema.sh
```

Funziona su qualsiasi PC con KDE Plasma 6.6+ e non tocca pannelli, scorciatoie o hardware.
Su Arch/CachyOS installa anche Klassy da AUR; sulle altre distro va installato prima
([istruzioni](https://github.com/paulmcauley/klassy#installation)).

### Salvare lo stato attuale nella repo

Quando cambi qualcosa che vuoi conservare (tema, file in `/etc`, nuovi pacchetti):

```bash
cd ~/git/ArchConfig
./backup.sh            # ricopia le config attuali dentro la repo
./backup.sh --commit   # ... e crea anche il commit git
git push               # invia su GitHub
```

### Struttura

```
install.sh        bootstrap post-formattazione
tema.sh           applica solo il tema (Klassy), anche su altri PC
backup.sh         cattura lo stato attuale nella repo
scripts/lib.sh    helper + MANIFEST dei file tracciati (unico punto da aggiornare)
packages/         liste pacchetti pacman + AUR + flatpak (rigenerate da backup.sh)
system/           mirror di /etc e /usr/local/bin
home/             mirror dei dotfile in ~ (look KDE, pannello/applet, icona launcher)
```

> ⚠️ **Sicurezza**: PAM viene modificato con patch idempotente e backup automatico,
> mai sovrascritto alla cieca. I segreti (chiavi, stato Tailscale) sono esclusi via `.gitignore`.
> Per aggiungere un nuovo file al backup, basta aggiungerlo agli array in `scripts/lib.sh`.

---

## ✅ Hardware e sistemi target

Testato / pensato per:

| Voce | Valore |
|---|---|
| Laptop | ThinkPad L14 Gen 5 AMD |
| Distribuzione | CachyOS |
| Base | Arch Linux |
| Desktop | KDE Plasma |
| Display server | Wayland consigliato |
| Modalità d’uso | laptop + dock/clamshell |

Compatibile anche con altri ThinkPad AMD recenti, con eventuali adattamenti per fingerprint, gestione lid e profili energetici.

---

## 📌 Obiettivi della configurazione

Questa configurazione permette di:

- ottimizzare autonomia e consumi;
- usare TLP al posto di `power-profiles-daemon`;
- gestire meglio batteria e soglie di carica;
- eliminare il delay di `fprintd` quando il laptop è chiuso;
- mantenere login, `sudo` e lock screen rapidi anche in modalità docked;
- installare utility essenziali per lavoro, comunicazione, sviluppo e gaming;
- configurare KDE con tema uniforme Qt/GTK;
- integrare Tailscale nel sistema;
- predisporre backup/snapshot;
- preparare Docker/Podman;
- configurare codec, firmware e hardware acceleration;
- avere uno script di bootstrap riutilizzabile.

---

## ⚠️ Avvertenze importanti

Prima di modificare PAM, TLP, logind o boot/snapshot:

1. tieni aperta una sessione terminale già autenticata;
2. fai backup dei file PAM;
3. verifica di poter accedere da TTY con `Ctrl + Alt + F3`;
4. non riavviare finché `sudo` e login non sono stati testati;
5. usa Timeshift o Snapper prima delle modifiche invasive.

Modificare PAM in modo errato può bloccare `sudo`, login grafico o lock screen.

---

# 1. Gestione energetica con TLP

> 🤖 **Automatizzato**: `./install.sh packages services` installa TLP e abilita i servizi; `./install.sh system` installa `/etc/tlp.d/10-flower.conf`, `./install.sh theming` i profili KDE (`powerdevilrc`).

TLP consente di ottimizzare automaticamente i consumi energetici del ThinkPad.

Le impostazioni personali stanno **solo** nel drop-in `/etc/tlp.d/10-flower.conf`: tre profili (`_ON_PRF` Prestazioni a mano, `_ON_BAL` Bilanciato a corrente, `_ON_SAV` Risparmio a batteria) e soglie di carica 80–85%. `/etc/tlp.conf` va lasciato quello del pacchetto: TLP lo legge dopo i drop-in e ne sovrascriverebbe i valori. KDE (`powerdevilrc`: AC → balanced, batteria → power-saver) e TLP (`TLP_PROFILE_AC/BAT`) devono scegliere gli stessi profili.

## 1.1 Pacchetti necessari

| Pacchetto | Descrizione |
|---|---|
| `tlp` | risparmio energetico core |
| `tlp-pd` | integrazione profili energetici |
| `tlp-rdw` | Radio Device Wizard |
| `tlpui` | interfaccia grafica per TLP, opzionale |

Installazione:

```bash
sudo pacman -S --needed tlp tlp-pd tlp-rdw
```

Nota: l’installazione di TLP rimuove `power-profiles-daemon`.

Se in futuro disinstalli TLP:

```bash
sudo pacman -S power-profiles-daemon
sudo systemctl enable --now power-profiles-daemon.service
```

## 1.2 Abilitare i servizi

```bash
sudo systemctl enable --now tlp.service
sudo systemctl enable --now tlp-pd.service
sudo systemctl enable NetworkManager-dispatcher.service
```

Mascherare i servizi rfkill in conflitto:

```bash
sudo systemctl mask systemd-rfkill.service systemd-rfkill.socket
```

## 1.3 Verifica TLP

```bash
sudo tlp-stat -s
sudo tlp-stat -b
sudo tlp-stat -p
```

# 2. Modalità docked / clamshell

La modalità clamshell prevede laptop chiuso, dock o alimentatore collegato, monitor esterno, tastiera e mouse esterni.

## 2.1 Comportamento del coperchio

> ℹ️ **Nessuna configurazione necessaria.** Su Plasma 6 / systemd recenti il
> comportamento desiderato è già il default: il sistema **non sospende** quando
> è docked o rileva un monitor esterno (`HandleLidSwitchDocked=ignore` è il
> default), e sospende normalmente quando il laptop è usato da solo. Per questo
> il repo **non** gestisce più alcun override `logind`.

## 2.2 Impostazioni KDE

In KDE Plasma:

```text
Impostazioni di sistema → Alimentazione → Risparmio energetico
```

Configurare:

| Scenario | Azione consigliata |
|---|---|
| batteria | sospensione alla chiusura coperchio |
| alimentatore | sospensione o blocco, secondo preferenza |
| docked / monitor esterno | non sospendere alla chiusura |

Verificare anche:

```text
Impostazioni di sistema → Schermo e monitor
```

Impostare il monitor esterno come primario, se necessario.

---

# 3. Fingerprint con fprintd

## 3.1 Installazione

```bash
sudo pacman -S --needed fprintd
```

Verificare il lettore:

```bash
fprintd-list "$USER"
```

Registrare impronta:

```bash
fprintd-enroll
```

Verificare:

```bash
fprintd-verify
```

Eliminare impronte, se necessario:

```bash
fprintd-delete "$USER"
```

---

# 4. Fix delay fprintd in modalità docked

> 🤖 **Automatizzato**: `check_lid.sh` è ripristinato da `./install.sh system`; la logica PAM da `./install.sh pam` (patch idempotente con backup).

## 4.1 Problema

Quando il laptop è chiuso, PAM può tentare comunque l’autenticazione tramite lettore impronte.

Risultato:

- timeout da 10–30 secondi;
- `sudo` lento;
- lock screen lento;
- login lento;
- uso docked poco fluido.

## 4.2 Soluzione

Creare uno script che verifica lo stato del lid:

- lid aperto → usa fingerprint;
- lid chiuso → salta fingerprint e passa subito alla password.

---

## 4.3 Creare lo script `check_lid.sh`

```bash
sudo nano /usr/local/bin/check_lid.sh
```

Contenuto:

```bash
#!/usr/bin/env bash

# Exit code:
# 0 = lid aperto/non rilevato -> consenti fingerprint
# 1 = lid chiuso -> salta fingerprint

if grep -qi "closed" /proc/acpi/button/lid/*/state 2>/dev/null; then
    exit 1
fi

exit 0
```

Rendere eseguibile:

```bash
sudo chmod 755 /usr/local/bin/check_lid.sh
```

Test:

```bash
/usr/local/bin/check_lid.sh
echo $?
```

Interpretazione:

| Stato | Exit code |
|---|---|
| coperchio aperto | `0` |
| coperchio chiuso | `1` |
| stato non rilevato | `0` |

Verificare ACPI manualmente:

```bash
cat /proc/acpi/button/lid/*/state
```

---

# 5. Configurazione PAM per fingerprint

> 🤖 **Automatizzato**: `./install.sh pam` fa tutto da solo, con backup automatico e sanity check. Si può rilanciare: se è già tutto a posto non tocca nulla. Le istruzioni qui sotto servono come riferimento e per il recovery.

## Strategia

Il blocco "coperchio + impronta" va **solo** in `/etc/pam.d/sudo` e `/etc/pam.d/polkit-1` (le finestre di amministrazione), subito prima di `auth include system-auth`.

- **Non** va in `system-auth`. Quel file lo usa anche il login grafico: il login aspetterebbe il dito prima di controllare la password, e se entri con l'impronta KWallet resta chiuso. Login e blocco schermo usano già lo stack KDE `kde-fingerprint`.
- CachyOS (`chwd`) aggiunge in cima a `sudo` la riga `auth sufficient pam_fprintd.so # chwd-fprintd`. Quella riga va **tolta**: viene prima del controllo del coperchio, quindi a coperchio chiuso sudo aspetterebbe il dito fino al timeout.
- `polkit-1` esiste solo in `/usr/lib/pam.d/`: lo script lo copia in `/etc/pam.d/`, che ha la precedenza.

Risultato atteso per `sudo` (`polkit-1` è uguale, con in più la riga `password`):

```pam
#%PAM-1.0
# --- INIZIO LOGICA IMPRONTA (ArchConfig): coperchio chiuso -> salta impronta ---
auth       [success=ignore default=1]  pam_exec.so quiet /usr/local/bin/check_lid.sh
auth       sufficient                  pam_fprintd.so
# --- FINE LOGICA IMPRONTA (ArchConfig) ---
auth            include         system-auth
account         include         system-auth
session         include         system-auth
```

Se `check_lid.sh` fallisce (coperchio chiuso), `default=1` salta la riga dell'impronta e si passa subito alla password.

---

## 5.1 Test

Con il laptop aperto, deve chiedere l'impronta (e la password se l'impronta non va):

```bash
sudo -k && sudo true
```

Con il laptop chiuso o in dock, lo stesso comando deve chiedere subito la password, senza aspettare.

Le impronte non sono nella repo: dopo una formattazione registrale con `fprintd-enroll`.

---

## 5.2 Recovery in caso di errore PAM

Ogni modifica lascia un backup accanto al file (`*.archconfig.bak.DATA`). Da una TTY con root o da una live USB:

```bash
sudo cp /etc/pam.d/sudo.archconfig.bak.DATA /etc/pam.d/sudo
sudo cp /etc/pam.d/polkit-1.archconfig.bak.DATA /etc/pam.d/polkit-1
```

Se `sudo` non funziona ma hai una shell root aperta, usa direttamente `cp`.

---

# 6. Installazione AUR helper `yay`

CachyOS include spesso `paru`. Verificare:

```bash
command -v paru
command -v yay
```

Se `paru` è già presente, puoi usarlo al posto di `yay`.

## 6.1 Installare dipendenze

```bash
sudo pacman -S --needed base-devel git
```

## 6.2 Installare `yay`

```bash
git clone https://aur.archlinux.org/yay.git
cd yay
makepkg -si
cd ..
rm -rf yay
```

## 6.3 Buone pratiche AUR

Prima di installare pacchetti AUR:

```bash
yay -Syu
```

Durante l’installazione:

- leggere il `PKGBUILD`;
- non usare `--skipinteg`;
- evitare pacchetti AUR non mantenuti;
- preferire pacchetti dai repository ufficiali quando disponibili.

---

# 7. Installazione applicazioni personali

> 🤖 **Automatizzato**: `./install.sh packages` installa tutto da `packages/pacman.txt` (repo) e `packages/aur.txt` (AUR), rigenerati da `./backup.sh`. Le liste sotto sono il riferimento "minimo".

## 7.1 Pacchetti da repository ufficiali

```bash
sudo pacman -S --needed \
  tailscale \
  telegram-desktop \
  vlc \
  fwupd \
  bluez \
  bluez-utils \
  flatpak \
  fprintd \
  git \
  base-devel \
  stow
```

## 7.2 Pacchetti AUR / installabili con helper

```bash
yay -S --needed \
  ktailctl \
  visual-studio-code-bin \
  tlpui \
  zapzap \
  protonplus \
  klassy-bin
```

## 7.3 Descrizione pacchetti

| Pacchetto | Descrizione |
|---|---|
| `tailscale` | VPN mesh basata su WireGuard |
| `ktailctl` | GUI per Tailscale |
| `visual-studio-code-bin` | VS Code ufficiale Microsoft |
| `tlpui` | GUI per TLP |
| `klassy-bin` | tema KDE Klassy (bordi, stile app, icone) |
| `vlc` | media player |
| `zapzap` | client WhatsApp desktop |
| `telegram-desktop` | client Telegram |
| `protonplus` | gestione Proton/Wine |
| `fwupd` | aggiornamenti firmware |
| `flatpak` | runtime applicazioni sandboxed |
| `stow` | gestione dotfiles |

---

# 8. Configurazione Tailscale

## 8.1 Abilitare servizio

```bash
sudo systemctl enable --now tailscaled.service
```

## 8.2 Login

```bash
sudo tailscale up
```

Il terminale mostrerà un link per autenticare il dispositivo.

## 8.3 Verifica

```bash
tailscale status
tailscale ip
```

## 8.4 Opzioni utili

Forzare nuova autenticazione:

```bash
sudo tailscale up --force-reauth
```

Abilitare Tailscale SSH:

```bash
sudo tailscale set --ssh
```

Se Tailscale crea conflitti DNS:

```bash
sudo tailscale up --accept-dns=false
```

## 8.5 KTailctl

Avviare:

```bash
ktailctl
```

Per avvio automatico:

```text
Impostazioni di sistema → Avvio e spegnimento → Avvio automatico
```

Aggiungere `ktailctl`.

---

# 9. KDE Plasma: tema, coerenza grafica e Wayland

> 🤖 **Automatizzato**: `./install.sh theming` ripristina il look (kdeglobals, kwinrc, GTK) e applica il tema Klassy con `tema.sh`, il **layout del pannello/applet** (`plasma-org.kde.plasma.desktop-appletsrc`, `plasmashellrc`), l'**icona custom del launcher** (`~/Immagini/img/start-here-cachyos-min.svg`), l'**immagine dell'account utente** (`pig.jpg`, impostata via AccountsService), il cursore `WhiteSur-cursors`, il profilo Konsole `Flower`, il widget Fokus e le scorciatoie. Gli sfondi usati vengono dal pacchetto `cachyos-wallpapers`. Dopo, fai logout/login.
>
> 🟢 **App Flatpak** (Bambu Studio, Gear Lever, calibre, RustDesk, Dolphin, RetroArch, PPSSPP): `./install.sh flatpak`. Steam e OnlyOffice sono nativi e arrivano col passo `packages`.

## 9.1 Tema Klassy

`./tema.sh` applica tutto. Impostazioni usate:

| Area | Valore |
|---|---|
| Tema globale, stile applicazioni, decorazioni | Klassy (scuro, pannello in basso) |
| Colori | `MateriaDarkFlower` |
| Stile di Plasma (pannello) | Breeze: segue lo schema colori, Klassy Dark no |
| Icone | Klassy Dark basate su Papirus Dark |
| Cursori | WhiteSur |
| GTK (anche Flatpak) | Breeze |

Pulsanti e bordi si cambiano da **Klassy Settings**. Per salvare le modifiche nella repo: `./backup.sh`.

Se dopo un aggiornamento di Plasma spariscono i bordi, selezionare Breeze in
*Impostazioni di sistema → Colori e temi → Decorazioni delle finestre* finché `klassy-bin` non viene aggiornato.

## 9.2 Verificare sessione Wayland

```bash
echo "$XDG_SESSION_TYPE"
```

Output atteso:

```text
wayland
```

Se sei in X11, selezionare sessione Plasma Wayland da SDDM prima del login.

# 10. Firmware Lenovo

Installazione:

```bash
sudo pacman -S --needed fwupd
```

Abilitare servizio, se non già attivo:

```bash
sudo systemctl enable --now fwupd.service
```

Aggiornare firmware:

```bash
sudo fwupdmgr refresh
sudo fwupdmgr get-updates
sudo fwupdmgr update
```

Dopo update firmware, riavviare.

---

# 11. Bluetooth

Installazione:

```bash
sudo pacman -S --needed bluez bluez-utils
```

Abilitare:

```bash
sudo systemctl enable --now bluetooth.service
```

Verifica:

```bash
bluetoothctl
```

Comandi base in `bluetoothctl`:

```text
power on
agent on
default-agent
scan on
pair XX:XX:XX:XX:XX:XX
trust XX:XX:XX:XX:XX:XX
connect XX:XX:XX:XX:XX:XX
```

---

# 12. Flatpak e Flathub

Installazione:

```bash
sudo pacman -S --needed flatpak
```

---

# 13. Manutenzione della repo

Questa sezione è la parte "automatica" descritta nell'[Avvio rapido](#-avvio-rapido-automatico-tldr).

## 13.1 Aggiungere un nuovo file al backup

Tutti i file tracciati sono elencati negli array dentro `scripts/lib.sh`:

- `SYSTEM_FILES` → file in `/etc`, `/usr/local/bin` (ripristinati per copia)
- `HOME_FILES` → dotfile e cartelle in `~` (look KDE/GTK, cursore, profilo Konsole, widget)

Per tracciare un nuovo file basta aggiungerlo all'array giusto e rilanciare `./backup.sh`.

I pacchetti installati ma da non reinstallare dopo una formattazione vanno in `packages/exclude.txt`: `backup.sh` li toglie dalle liste.

## 13.2 Aggiornare lo stato dopo una modifica

```bash
./backup.sh --commit && git push
```

## 13.3 Gesti touchpad (InputActions)

Gesti personalizzati a **3 dita** su Plasma 6 Wayland, tramite il pacchetto AUR
[`inputactions-kwin`](https://github.com/taj-ny/InputActions):

| Gesto | Azione |
|---|---|
| Swipe **su** (3 dita) | Overview (`Meta+W`) |
| Swipe **giù** (3 dita) | Vista a griglia (`Meta+G`) |

I gesti **nativi a 4 dita** di KWin restano invariati (e interattivi).

- Config versionata: `home/.config/inputactions/config.yaml` (ripristinata da
  `./install.sh theming`); l'effetto è abilitato via `kwinrc` (`kwin_gesturesEnabled=true`).
- La `device_rules` alza la tolleranza d'angolo a 45° per un riconoscimento più
  affidabile delle 3 dita.
- ⚠️ `inputactions-kwin` è compilato contro l'ABI di KWin: dopo un aggiornamento
  di Plasma va **ricompilato** (`yay -S inputactions-kwin`).

## Licenza

Distribuito sotto licenza **GNU General Public License v3.0** — vedi il file [`LICENSE`](LICENSE).

## Sviluppo

Gli script bash sono lintati con [ShellCheck](https://www.shellcheck.net/):

```bash
shellcheck -x install.sh backup.sh scripts/lib.sh
```
