# Fases del proyecto

Plan y estado de cada fase. El trabajo avanza fase a fase; las decisiones que
salen de cada una están en [decisiones.md](decisiones.md).

## Fase 0: preparación — hecha

Base `master`, rama de trabajo `pixmatic_iso`, remote `upstream`, directorio
propio `pixmatic_autoinstall/`.

## Fase 1: ISO de consola mínima

Construida desde `pixmatic_autoinstall/` (ver [build.md](build.md)).

- [x] `build.sh` como envoltorio de `buildiso.sh` con `prepare_profile` propio.
- [x] `packages.x86_64` propio (~50 paquetes): sin Plasma, Calamares,
      herramientas de VM ni de rescate. Quitados también `cachyos-hooks` y
      `cachyos-settings` (verificar en la prueba que no hacían falta).
- [x] `default.target` → `multi-user.target`; motd propio.
- [x] `settings.jsonc` completo y comentado; generación y validación en el build.
- [x] Perfiles y componentes propios (`build.sh -P`, 2026-12-14): perfil
      `cli` (esta ISO) y componente `installer`. Comprobado con un
      `buildiso.sh` simulado: un perfil vacío da el mismo árbol que upstream
      y `cli`, el mismo que antes del cambio.
- [x] Build en un contenedor de Podman sin root (2026-12-30, decisiones §36). Probado: build completa sin
      firma, con los mismos paquetes, permisos y propietarios que la ISO anterior; firma con un `sudo`
      simulado y una clave de prueba; interrupción y fallo de la firma.
- [x] Atajo `build-iso` en `/usr/local/bin`, que pone el instalador (2026-12-30). Sin probar en una instalación.
- [x] Build real con la llave y `-d` (el usuario, 2026-12-30), aún con la firma al final: firma válida con la
      `db` real y la partición interna con esa ISO.
- [ ] Probar (el usuario) la llave al principio de la build, y arrancar la ISO; después, desinstalar `archiso` y
      `systemd-ukify` del anfitrión.
- [ ] **Construir y arrancar en VM** (`build.sh -P cli`): build, arranque, `settings.jsonc`
      presente. (`cachyos-installer` ya no va en la ISO: la prueba de
      instalación es la de `pixmatic-install`, Fase 4.)

## Fase 2: auditoría de la instalación base (Calamares vs New-Cli-Installer)

- [x] Código de referencia clonado en `pixmatic_autoinstall/upstream-src/`
      ([codigo-referencia.md](codigo-referencia.md)).
- [x] Secuencia de Calamares (`cachyos-staging`):
      [auditoria-calamares-base.md](auditoria-calamares-base.md). Quedan
      puntos a verificar en VM.
- [x] Secuencia de New-Cli-Installer `0.13.0`:
      [auditoria-new-cli-installer-base.md](auditoria-new-cli-installer-base.md).
      Quedan puntos a verificar en VM.
- [x] Comparación del sistema resultante y decisión de referencia:
      [comparacion-base-resultante.md](comparacion-base-resultante.md).
- [x] Auditorías rehechas para lo que se empaqueta desde CachyOS 26.11
      (2026-11-16, [impacto-upstream-26.11.md](impacto-upstream-26.11.md)).
- [x] Calamares revisado tras reunificarse `cachyos-staging` con
      `cachyos-dev` (2026-12-25, `cachyos-calamares` 3.4.2-10,
      [impacto-calamares-3.4.2-10.md](impacto-calamares-3.4.2-10.md)): ninguna
      decisión contradicha.
- [ ] Revisar NCI `0.13.1` (publicado; auditado `0.13.0`).
- [x] Puntos de decisión de la comparación cerrados (2026-11-16).
- [ ] Opcional: validar empíricamente instalando con ambos en VM y
      comparando los sistemas resultantes (paquetes, `/etc`, servicios).

## Fase 3: Hyprland

Instaladores oficiales (Calamares con Hyprland, `cachyos-installer` con
`desktop: hyprland`) frente a Omarchy 4.x.

- [x] Anexos de los oficiales:
      [anexo-hyprland-calamares.md](anexo-hyprland-calamares.md) y
      [anexo-hyprland-new-cli-installer.md](anexo-hyprland-new-cli-installer.md).
      Son dos escritorios distintos aunque ambos usan SDDM (Calamares:
      `cachyos-hypr-noctalia` con Noctalia y dotfiles; NCI: wofi, sin
      dotfiles).
- [x] Auditoría de Omarchy `v4.5.0`: [auditoria-omarchy.md](auditoria-omarchy.md).
- [x] Sistema resultante sin y con Omarchy:
      [sistema-resultante-hyprland.md](sistema-resultante-hyprland.md).
- [x] Decidido: **no aplicar Omarchy**; escenario A + aplicaciones y tema
      visual de Omarchy (2026-11-16).
- [x] Aplicaciones básicas (2026-12-27, decisiones §8): Firefox, Chromium,
      Dolphin, COSMIC Files, Insync, utilidades de consola y
      `gaming_packages`.
- [x] Utilidades del ecosistema de Hyprland, en su propio grupo (2026-12-27,
      decisiones §8).
- [x] Luz nocturna: `hyprsunset`, controlado por Quickshell (2026-12-31, decisiones §38). En los
      dotfiles. Probado en el sistema instalado (el usuario); con juegos, no.
- [ ] Luz nocturna solo en algunas ventanas de un mosaico, con un shader: comparar antes el tono con
      `hyprsunset` en HDR (decisiones §38).
- [x] Pantalla (4K a 120 Hz, HDR, VRR, escala), tema oscuro y diálogos de archivos
      (2026-12-28, decisiones §27). Instalación limpia: 2026-12-30.
- [x] Ventanas: escritorio nuevo para cada una, `SUPER+TAB`, mosaico sin huecos y bordes
      para OLED (2026-12-28, decisiones §28).
- [ ] Ventana deformada (vista en Dolphin) al llevarla a otro escritorio arrastrándola con `SUPER`
      y la rueda: fallo de Hyprland 0.57.2, que la deja como suspendida y no se redibuja.
      Corregido en su rama principal (commit `1e251f28`, 2026-12-13): repetir la prueba con la
      versión que siga a la 0.57.2. Hasta entonces, cambiar de escritorio y volver, o moverla
      con `SUPER+SHIFT+número`.
- [x] Con `quickshell`: lanzador en lugar del fondo, reloj, bandeja, notificaciones y vista
      de escritorios (2026-12-28, decisiones §29).
- [x] Alacritty: colores, fuente, historial, copiar y pegar; y en fish, `Ctrl+X` y sin texto
      de bienvenida (2026-12-28, decisiones §30). Instalación limpia: 2026-12-30.
- [x] Ventana de polkit propia, con `quickshell`: pestañas para el PIN y la llave (2026-12-30,
      decisiones §17), y `pam_pixmatic` 0.1.6. En los dotfiles. Probada en una
      instalación, con los navegadores y con virt-manager (el usuario, 2026-12-30).
- [x] Apagar, reiniciar y salir desde Quickshell, sin `hyprshutdown` (2026-12-30, decisiones
      §29). En los dotfiles. Probado en el sistema instalado (el usuario).
- [x] Mezclador con Quickshell, sin `hyprpwcenter` (2026-12-31, decisiones §29). En los
      dotfiles. Probado en el sistema instalado (el usuario).
- [ ] Estado de la red con Quickshell, sin NetworkManager (2026-12-31, decisiones §29). En los
      dotfiles. Falta que lo pruebe el usuario.
- [ ] Historial de notificaciones, «no molestar», Bluetooth y botón de ajustes en el lanzador
      (2027-01-01, decisiones §29). En los dotfiles. Falta que lo pruebe el usuario, y emparejar un
      dispositivo.
- [ ] Ventana de estado del sistema en el lanzador: temperaturas, uso, memoria, discos y
      ventiladores (más adelante, el usuario).
- [x] Capturas con Quickshell, sin `hyprshot` (2026-12-31, decisiones §29). En los dotfiles.
- [ ] Portapapeles: sonido y ventana con lo copiado (2027-01-01, decisiones §29). En los dotfiles.
      Falta que lo pruebe el usuario, también al cortar ficheros en Dolphin.
- [ ] Capturas: repetir la prueba de HDR con la versión de Hyprland que siga a la 0.57.2
      (decisiones §29).
- [x] Bloqueo de pantalla con Quickshell, sin `hyprlock` (2026-12-31, decisiones §37). En los
      dotfiles. Probado en el sistema instalado (el usuario).
- [ ] Inicio de sesión automático una sola vez por arranque: probarlo en una instalación, también
      `SUPER+M` (decisiones §37).
- [ ] Señal HDMI perdida al reanudar, una vez: repetir con el cable certificado (decisiones §37).
- [ ] Salvapantallas `waysaver`, compilado en la build e instalado con sus temas (2027-01-02, decisiones §48).
  - [x] Compilación en el contenedor, dependencias, instalación y servicio, probados por separado.
  - [x] `override.conf` en los dotfiles (2027-01-02).
  - [ ] Probar en una build completa y en una instalación, también el bloqueo con él en marcha.
  - [ ] Visible con la pantalla bloqueada (decisiones §37): probarlo en el sistema instalado (el usuario).
  - [x] Versión de waysaver con `clock`, `pipes` y `bonsai` propios: `1.0.0-beta.3` (el usuario, 2027-01-02).
  - [ ] Configurarlo desde `desktop.conf` (más adelante, el usuario).
- [x] Ajustes en `~/.config/desktop.conf`, también las aplicaciones predeterminadas (2026-12-31,
      decisiones §39). En los dotfiles.
- [ ] Probar en la tele a cambiar de modo y a quitar el HDR desde `desktop.conf`.
- [ ] Almacén de claves (`org.freedesktop.secrets`) para VS Code y `github-cli`
      (Chromium, sin él: decisiones §40): elegir entre `kwallet` (ya llega como dependencia) y
      `gnome-keyring`, comprobar que las aplicaciones lo detectan en Hyprland
      y decidir cómo se desbloquea: con autologin y sin contraseña (decisiones
      §17), PAM no puede abrirlo al iniciar sesión.
- [ ] Portapapeles: arrancar `copyq` con la sesión, atajo para el historial y
      excluir al gestor de contraseñas: hecho con Bitwarden en Chromium, solo en el sistema instalado; en
      Firefox no se puede distinguir (decisiones §29).
- [ ] Virtualización: activar libvirt, permisos del usuario (grupo `libvirt`) y
      red por defecto de las VM; comprobar Podman sin root y Distrobox.
- [ ] Ollama: activar o no su servicio, contexto (`OLLAMA_CONTEXT_LENGTH`) y
      subvolumen propio para `/var/lib/ollama` (está en `@`: los modelos
      entrarían en los snapshots).
- [x] Elegir gestor de archivos: Dolphin (2026-12-31; fuera COSMIC Files).
- [x] `aur_packages` en una instalación (2026-12-30): `keyguard-bin` y `lmstudio-bin`.
- [ ] Gestor de contraseñas (el usuario, 2026-12-30; Keyguard, descartado, decisiones §21): probar la
      extensión de Bitwarden en Chromium, con las llaves como passkey.
- [ ] Elegir visor de imágenes: `qimgv-git` o `cosmic-viewer` (el usuario); si
      ninguno convence, empaquetar XnView MP.
- [x] Elegir terminal: `alacritty` (2026-12-28, decisiones §30).
- [ ] Elegir reproductor de vídeo: `mpv` con `mpv-uosc` o `mpc-qt` (el
      usuario), y configurarlo para calidad de imagen. `mpv-uosc` no se
      carga solo: instala en `/usr/share/mpv`, y mpv solo mira `/etc/mpv` y
      `~/.config/mpv`; hay que enlazar ahí el script y sus fuentes.
- [ ] Lista de aplicaciones de Omarchy a añadir.
- [ ] Auditar el tema visual (Tokyo Night, `default/themed/*.tpl`,
      `config/hypr/looknfeel.lua`, Quickshell) y decidir cómo aplicarlo sin
      depender de los paquetes de Omarchy (`/etc/skel` o chezmoi).
- [x] Teclado de Hyprland: `kb_layout` = `xkbmap` (decisiones §7).
- [x] Sistema mínimo (2026-11-22, decisiones §7-8): Hyprland sin Noctalia,
      sin display manager ni greeter (autologin en tty1 que lanza
      `start-hyprland`) y con alacritty; en `additional_packages`, a `true`
      solo lo imprescindible.
- [ ] Probar en VM el sistema mínimo (el usuario): entra solo en Hyprland
      con teclado `es`, `SUPER+Q` abre alacritty, al salir de Hyprland queda
      la consola en tty1.
- [ ] Pendientes: shell (fish o bash); protección del autologin con LUKS2
      (Fase 5).

## Fase 4: instalador propio automático y desatendido

- [x] Primera versión de pruebas (2026-11-16):
      `archiso/airootfs/usr/local/bin/pixmatic-install`, ejecución manual
      (`sudo pixmatic-install [settings.jsonc]`; desde §10, desde el menú). Sistema base sin escritorio,
      LUKS2 con contraseña vacía, con `[chaotic-aur]`, ufw sin activar y sin
      borrado seguro NVMe (añadido el 2026-11-26 con `nvme sanitize` + `nvme format`); configuración desde `settings.jsonc`. Decisiones de esta versión en
      [decisiones.md §9](decisiones.md#9-primera-versión-del-instalador-2026-11-16).
- [x] Primera prueba en VM (2026-11-17, VirtualBox): arranca sin pedir
      clave, montajes y una sola entrada correctos, sin `.pacnew`,
      `[chaotic-aur]` presente, Hyprland con teclado `es`. Fallos
      corregidos: la entrada de `sdboot-manage` 21 ignoraba
      `/etc/kernel/cmdline` (sin compresión ni rollback) y
      `crypttab.initramfs` obsoleto en mkinitcpio 42.
- [ ] Probar en VM y depurar (el usuario): arranque sin pedir clave, montajes
      por gpt-auto y unidades `.mount`, initramfs generado una vez con el tema
      de Plymouth, `[chaotic-aur]` en el `pacman.conf` instalado, sin
      `.pacnew`.
- [x] Arranque directo con UKI, sin systemd-boot (2026-11-22,
      decisiones §9): preset de mkinitcpio con `default_uki`, cmdline
      completa en `/etc/kernel/cmdline` y entrada UEFI con `efibootmgr`.
- [x] Primera instalación en nativo (2026-12-14, 970 EVO Plus del equipo de
      destino): instala bien y arranca. Corregidos dos fallos con `pipefail`
      (liberar el disco y buscar entradas UEFI viejas). La entrada UEFI
      desapareció en el primer reinicio: UKI movida a
      `EFI/BOOT/BOOTX64.EFI` y entrada `CachyOS Prueba`, arrancable desde
      Limine (decisiones §9).
- [x] Instalación con la UKI en `EFI/BOOT/BOOTX64.EFI` (2026-12-19): una
      sola entrada `CachyOS Prueba`, la anterior borrada, y arranca desde
      Limine (`efi_boot_entry`: fija `BootNext` y reinicia; arrancar sin
      reiniciar con `efi_chainload` necesitaría una etiqueta fija en la ESP
      o conservar su PARTUUID, sin decidir).
- [ ] Probar el arranque por la ruta por defecto sin entrada UEFI (menú de
      arranque del firmware).
- [x] Disco preparado aparte (2026-12-22, decisiones §12): disco por id
      en `PIXMATIC_DISK` de `pixmatic_autoinstall/.env` (no versionado); el
      instalador comprueba el disco, desbloquea el LUKS2 con el PIN del TPM (o FIDO2, o clave de
      recuperación), hace discard y formatea la ESP y el btrfs del LUKS;
      sin particionar ni borrado NVMe; entrada UEFI justo detrás de rEFInd;
      sin `crypttab` propio; rescate y menú sobre el mismo disco.
- [x] Sin tocar la NVRAM y disco de destino T710 (2026-12-25, decisiones
      §15): las entradas UEFI son del proyecto `refind_boot`.
- [x] Disco por el GUID de su GPT y partición del instalador por PARTUUID,
      fijos en los scripts; sin `.env` (2026-12-25, decisiones §16).
- [x] Instalación en el T710 y arranque desde rEFInd (el usuario,
      2026-12-25).
- [ ] Comprobar en el T710 lo que no se confirmó en esa prueba: NVRAM sin
      cambios (`efibootmgr` antes y después), `/proc/cmdline` igual que
      `/etc/kernel/cmdline` y rescate con el PIN.
- [x] Instalador en una partición interna (2026-12-25, decisiones §14):
      `build.sh -d` y `write-partition.sh`.
- [x] Volcado real con `-d` (2026-12-25): contenido, GPT y NVRAM
      comprobados.
- [x] Arranque con la entrada *Instalador CachyOS* de rEFInd (el usuario,
      2026-12-25).
- [x] Rescate desde el live (2026-11-22, decisiones §11):
      `pixmatic-rescue` y opciones del menú *Regenerar arranque* y *Consola
      en el sistema instalado*.
- [ ] Probar en VM el rescate (el usuario): la consola monta los
      subvolúmenes y la ESP y desmonta al salir. (*Regenerar arranque* ya
      no existe: lo sustituye *Restablecer PIN del TPM*, Fase 5.)
- [ ] Probar en VM el arranque con UKI (el usuario): arranca sin menú, la
      cmdline (`/proc/cmdline`) es la de `/etc/kernel/cmdline`, gpt-auto
      monta la ESP en `/boot` y la raíz, y tras reinstalar `linux-cachyos`
      se regenera la UKI.
- [x] Grupo "Hyprland" de `additional_packages`: si `sddm` queda instalado,
      `systemctl enable sddm` (como `dmcheck` de Calamares) y `kb_layout` de
      `xkbmap` al final del `hyprland.lua` del usuario. Desde 2026-11-22:
      autologin en tty1 (`getty@tty1` con `--autologin`) y, con Hyprland,
      `start-hyprland` desde el login de fish; config de ejemplo de Hyprland
      al usuario.
- [ ] Decidir: disco real, hostname/usuario. Shell: fish fija (hecho).
- [x] `settings.jsonc` con esquema propio (sin `cachyos-installer`, que sale
      de la ISO): claves actuales y futuras comentadas
      ([decisiones.md §8](decisiones.md#8-configuración-del-instalador-settingsjsonc)).
- [x] Programas adicionales (`extra_packages`), grupos y paquetes de
      netinstall de Calamares (`additional_packages`; Firefox e Hyprland
      activos), `console_keymap`, `user_fullname`. `firewall` y
      `ssh_server` se quitaron el 2026-11-22: deciden las casillas `ufw` y
      `openssh` (esta, además, activa sshd; desviación).
- [ ] Claves de la personalización «omarchy» (activar/desactivar;
      aplicaciones y temas, todos comentados), tras cerrar la Fase 3.
- [x] Instalador sin preguntas (2026-11-17): sin confirmación y con las
      contraseñas tal cual de `settings.jsonc`.
- [x] Inyección de contraseñas sin publicarlas: ya no hace falta, el sistema
      no tiene contraseñas (Fase 5b).
- [x] Menú al entrar en el live, en tty1 y por SSH (2026-11-17,
      `pixmatic-menu`,
      [decisiones.md §10](decisiones.md#10-menú-del-live-2026-11-17)):
      instalar (elegir disco de la lista con nombre y tamaño + confirmar
      borrado; al terminar, reiniciar, apagar o consola; si falla, a la
      consola), editar `settings.jsonc` con nano, modo consola, apagar.
      Sustituye al servicio de instalación automática con salvaguarda. Fuera
      `device` y `on_finish` de `settings.jsonc`.
- [x] Menú probado en VM por el usuario (2026-11-18): tty1 y SSH, lista
      de discos, confirmación con particiones, instalación, diálogo final y
      salida a consola al fallar. Arreglos de la prueba: flechas por SSH
      (`xterm-noapp`), motivo visible cuando la lista de paquetes no se
      resuelve, y `geo-mirror` + `cdn-mirror` para `[chaotic-aur]` en el
      `pacstrap` (decisiones §9 y §10).
- [x] Reinicio automático si la instalación termina bien; si falla, Intro y menú (2027-01-02,
      decisiones §10). Probado con comandos simulados; falta en una instalación.
- [ ] Red: el menú no configura wifi; hoy, *Consola del live* → `nmtui` →
      `sudo pixmatic-menu`.
- [x] Teclado de consola: español en el live (`vconsole.conf` del overlay);
      el del sistema instalado, configurable (`console_keymap`).
- [x] SSH al live como `root`/`liveuser` sin contraseña ni claves (para
      depurar).

## Fase 5: TPM2 para el LUKS2 de la base

**Sustituida el 2026-12-22** ([decisiones.md §12](decisiones.md#12-disco-preparado-aparte-2026-12-22)):
el LUKS2 (con TPM2 + PIN sin PCRs, llaves FIDO2 y clave de recuperación,
que solo se muestra) lo crea una sola vez un script externo que prepara el
disco; el instalador lo desbloquea con el PIN y solo formatea su contenido.
El plan anterior (clave vacía e inscripción del TPM en el primer arranque)
queda descartado. Pendiente, en la primera instalación de prueba:

- [ ] Al arrancar se pide el PIN del TPM2 y se abre la raíz; con dos PIN
      erróneos, solo vale una llave (decisiones §19).
- [x] *Restablecer PIN del TPM* en el menú del live (2026-12-22,
      decisiones §13): `pixmatic-rescue tpm` desbloquea con una llave
      FIDO2, inscribe el TPM2 con un PIN nuevo y borra el slot TPM2
      anterior (sustituye a *Regenerar arranque*). Quitado el 2026-12-26: lo
      sustituye `setup-pin` (decisiones §20).
- [x] TRIM en todas las capas (`dmsetup table root` con `allow_discards`,
      `discard=async` en `findmnt -no OPTIONS /`; el usuario, 2026-12-26).

## Fase 5b: autenticación sin contraseña

Usuario y root sin contraseña; `sudo`, polkit, hyprlock y consola validan el
PIN del TPM o una llave FIDO2 contra la cabecera LUKS2
([decisiones.md §17](decisiones.md#17-autenticación-sin-contraseña-con-las-credenciales-del-luks2-2026-12-25)).
En este orden, para no quedarse sin `sudo` por un fallo del módulo:

- [x] Diseño (2026-12-25).
- [x] Paquete `pixmatic-auth` (2026-12-25, `packages/pixmatic-auth/`):
      servicio, módulo PAM y `pixmatic-auth-check`, que prueba el módulo sin
      tocar `sudo`. `test.sh` pasa con un LUKS2 en un fichero y un TPM
      emulado; no cubre las llaves ni el sandbox de la unidad.
- [x] Decidido (2026-12-25, decisiones §17): PIN y llave en la sesión, pese
      al límite de fallos del TPM (6); Argon2id del PIN a 256 MiB y 500 ms.
- [x] Ese coste en `pixmatic-rescue tpm` y en `cachyos-disk-setup.sh`
      (proyecto `refind_boot`, revisado el 2026-12-26).
- [x] Disco rehecho con ese coste (el usuario, 2026-12-26); cabecera
      comprobada: TPM2 + PIN y tres llaves, sin clave de recuperación.
- [x] Probado con el TPM, el LUKS2 del T710 y las tres llaves (el usuario,
      2026-12-26): PIN bueno, malo y vacío; cada llave con un solo toque; PIN
      de llave malo; sin llave.
- [x] Rechazo con dos llaves conectadas, probado (el usuario, 2026-12-26).
      Después se adelantó a antes de pedir el PIN de la llave (0.1.2).
- [x] Build e instalador (2026-12-26): `packages.local`, `pacman -U`,
      `system-auth`, cuentas bloqueadas y sin `user_pass` ni `root_pass`.
- [x] ISO construida con el paquete y volcada en la partición interna
      (2026-12-26).
- [x] Instalación en el T710 (el usuario, 2026-12-26), sin inscribir nada:
      `sudo` con el PIN y con llave, `sudo -i`, rechazo con dos llaves,
      cuentas bloqueadas y `su` denegado. Ningún fallo nuevo en el TPM.
- [x] Login de consola en tty2 con el PIN y con llave, entrando con
      `sudo chvt 2` (el usuario, 2026-12-26).
- [ ] Probar `Ctrl+Alt+F2` con `polkit` instalado (el usuario): faltaba, y sin
      él logind deniega el cambio de consola a Hyprland (decisiones §7).
- [ ] Probar polkit y hyprlock, cuando se instalen (Fase 3).
- [ ] Más adelante: evitar que un malware que corra como el usuario capture
      el PIN (p. ej. con un `sudo` falso en el `PATH`, un alias de fish o un
      hyprlock o agente de polkit suplantado). Idea del usuario, por estudiar:
      que algunos ficheros clave sean de root (configuración de fish y de
      Hyprland, `PATH`). Ojo: en un directorio del usuario, un fichero de
      root se puede renombrar y sustituir; haría falta proteger también el
      directorio o usar `chattr +i`. Hay que ver el choque con chezmoi
      (Fase 6). Alternativa ya disponible: `methods=fido2` en `sudo` y polkit.
      Incluye la ventana gráfica (el usuario, 2026-12-30): `Polkit.qml` y el resto de
      `~/.config/quickshell` los puede cambiar cualquier programa del usuario, y
      Quickshell los recarga solo. Posible arreglo: instalarlos en un directorio de
      root y lanzar `quickshell` desde ahí. Solo sirve si se protege también lo que lo
      lanza (`hyprland.lua`) y que otro programa no ocupe su sitio como agente de
      polkit o dibuje una ventana igual.

## Fase 5c: Secure Boot con claves propias — terminada

[decisiones.md §18](decisiones.md#18-secure-boot-con-claves-propias-2026-12-26), §19 y §20.
Dada por terminada por el usuario (2026-12-27). Las pruebas sin marcar no constan aquí
como hechas una a una.

- [x] Entrega 1, sistema instalado (2026-12-26): `db.luks` en el live, hook de
      firma, comprobación en el instalador y `pixmatic-rescue uki`. Probado el
      hook con `mkinitcpio` real y claves de prueba: firma válida; sin clave o
      sin ESP falla y conserva la UKI anterior.
- [x] Instalación y arranque en el equipo (el usuario, 2026-12-26), también con
      Secure Boot activo.
- [ ] Por probar: `mkinitcpio -P` en el sistema instalado y *Regenerar y firmar
      la UKI* desde el live.
- [x] Entrega 2, ISO (2026-12-26): componente `secureboot` y
      `test-keys.sh`. Probado sin root con `mkarchiso` real y claves de prueba
      (algunos pasos, sustituidos): ISO con la UKI firmada; el código del
      initramfs acepta el squashfs bueno y se apaga si está modificado, sin
      firma, firmado con otra clave o ausente.
- [x] ISO sin firmar, arrancada en el equipo (el usuario, 2026-12-26).
- [x] Entrega 3, autenticación en el live (2026-12-26): `pixmatic-gate`, demás
      consolas cerradas y SSH desactivado. Probado con LUKS2 en ficheros y un TPM
      emulado: PIN bueno y malo (un intento cada vez), disco ajeno con el mismo
      GUID, digest copiado, sin disco y tres fallos. En un contenedor con el live,
      las consolas y sshd esperan, y un fallo o el modo de emergencia apagan. Sin
      probar: tty1 real y llaves FIDO2.
- [ ] Probarla (el usuario): en una VM con `build.sh -k` y claves de prueba
      (también se rechazan la UKI sin firmar o modificada y el squashfs
      modificado) y en el equipo, sin firmar: PIN, llave, instalar y rescatar.
- [x] Entrega 4 (2026-12-26): ISO firmada por defecto (`-u`, sin firma),
      `write-partition.sh` comprueba la firma, y PCR del TPM2 en *Restablecer PIN
      del TPM*. Probado: build completa firmada con claves de prueba, rechazos, y
      detección de Secure Boot en el equipo en *Maximum Security*.
- [ ] Probarla (el usuario), **después de probar la autenticación**: build con las
      claves reales y arranque en *Maximum Security*.
- [x] El live y CachyOS no dan los mismos PCR (comprobado en el equipo,
      2026-12-26): con el PIN ligado, el live pide directamente una llave.
- [ ] Probarlo (el usuario): ligar el TPM2 **desde CachyOS** en *Maximum Security*
      (`setup-pin`), arrancar con el PIN y comprobar que el live pide
      una llave sin ofrecer el PIN.
- [x] Arranque con PIN o llave FIDO2, y solo llave tras dos fallos (2026-12-26,
      decisiones §19). Probado: initramfs generado con `mkinitcpio` real y el script
      dentro de él, con las respuestas del TPM y de la llave simuladas.
- [x] Sin PIN inscrito (primer arranque), directamente la llave, también en PAM; el
      instalador y el rescate no lo exigen (2026-12-26, decisiones §19).
- [x] `setup-pin` en el sistema instalado, en lugar de *Restablecer PIN del TPM* del
      live, que se ha quitado (2026-12-26, decisiones §20). Probado con un TPM emulado.
- [x] La llave, una sola vez al iniciar el live: un PIN y dos toques abren el disco y
      la clave de firma (2026-12-26, decisiones §18). Probado con órdenes simuladas.
- [ ] Probar (el usuario) con una llave: PIN una vez, dos toques e instalación sin que
      vuelva a pedir nada.
- [ ] Probar (el usuario) el primer arranque y `sudo` sin PIN inscrito; `setup-pin` para
      ponerlo y otra vez para cambiarlo; arrancar con él.
- [ ] Probarlo (el usuario), mejor antes en una VM: PIN bueno; un fallo y PIN bueno; dos
      fallos y llave; Intro y llave; llave conectada después de Intro.

## Fase 5d: script de primer arranque

El instalador, lo mínimo; el resto, un script en el primer arranque que, si termina bien,
reinicia ([decisiones.md §22](decisiones.md#22-script-de-primer-arranque-2026-12-27)).

- [x] Diseño y reparto (2026-12-27).
- [x] Reglas para configurar aplicaciones (2026-12-27, decisiones §23).
- [x] Unidad de systemd y script (2026-12-27): se deshabilita al empezar; salida en tty1 y log; si
      falla, se detiene y deja la consola; si termina bien, reinicia.
- [x] Instalador: un fallo del AUR detiene la instalación, tras tres intentos, y el log
      queda en el disco también si falla (2026-12-27). Log en el disco, comprobado en una
      instalación (2026-12-30); los fallos, sin probar.
- [x] `setup-pin` al empezar, sin volver a pedir la llave (2026-12-27).
- [x] El instalador borra el PIN del TPM anterior: el primer arranque pide siempre una
      llave y pone un PIN nuevo (2026-12-28). Probado en una instalación (2026-12-30).
- [x] El instalador copia `settings.jsonc` al sistema y habilita la unidad (2026-12-27).
- [x] Movido al script lo acordado, incluida la activación de Hyprland (2026-12-27).
- [x] Probado (2026-12-27): script completo en un contenedor con una copia del sistema
      (hasta el reinicio, y un fallo real con su aviso), `setup-pin` con un LUKS2 de prueba
      y el TPM real, y `unlock-root` simulado. Sin probar: llave FIDO2 real, tty1 y ufw,
      sddm y CUPS, que no están instalados.
- [ ] Configurar lo que hoy solo se instala (libvirt, Ollama…).
- [x] Instalación completa en el equipo con el estado de `22e620e` (el usuario, 2026-12-30):
      funciona. Comprobado después en el sistema: todos los módulos terminan y reinicia, PIN
      nuevo ligado a los PCR, UKI firmada y arrancada con Secure Boot activo, `/proc/cmdline`
      igual que `/etc/kernel/cmdline`, dotfiles y `$HOME` restaurados, Hyprland a 4K y
      120 Hz, ninguna unidad fallida y ningún `.pacnew`.
- [x] Un módulo que falla no detiene a los demás: aviso al final, e Intro para seguir (2027-01-02,
      decisiones §22). Probado con módulos y comandos simulados.
- [ ] Probar (el usuario): un fallo provocado en un módulo (aviso en tty1, Intro, reinicio y
      Hyprland) y otro fuera de ellos (no arranca Hyprland, el error se ve en tty1 y se puede entrar
      por la consola).

## Fase 5e: pantalla de desbloqueo

[decisiones.md §24](decisiones.md#24-pantalla-de-desbloqueo-tpm-comprobado-antes-y-pin-sin-intro-2026-12-27)

- [x] Comprobación previa de la SRK y la política, PIN de 4 a 6 dígitos sin Intro y tema de
      Plymouth (2026-12-27). Probado con `plymouthd` 26 en un contenedor, con una cabecera
      y un `systemd-cryptsetup` simulados.
- [x] Comprobación contrastada con la cabecera y el TPM reales (2026-12-27): SRK y política
      coinciden con las calculadas.
- [x] Arranque real en el sistema ya instalado (el usuario, 2026-12-27): funciona.
- [x] Instalación limpia (el usuario, 2026-12-30).
- [ ] Probar los casos que falten (el usuario): PIN de 6 y de 4 dígitos, `-`, dos fallos y
      llave, Intro y llave; fondo rojo con el TPM borrado; el primer arranque en tty1 tras
      Plymouth, y el paso a Hyprland.
- [x] Logo de CachyOS en claro, en lugar del de Omarchy (2026-12-27).
- [x] `setup-pin` y `tpm-setup` en `/usr/local/lib/pixmatic/tpm/`, con enlaces en
      `/usr/local/bin` (2026-12-27, decisiones §25). Instalado así el 2026-12-30.
- [x] `sync-home`: `~/repos` en Google Drive (2026-12-29, decisiones §34). Instalado el
      2026-12-30.
- [x] `sync-home backup` y `restore`, y módulo `85-home.sh` (2026-12-29, decisiones §34).
      Probados a mano con Drive real; el módulo, en una instalación (2026-12-30): 6,5 GiB
      restaurados.
- [x] También `~/.claude`, sin el login, y `~/.claude.json` (2026-12-30).
- [ ] `sync-home`: `push`, `pull`, `backup` y `restore` sin `--`, y `--local` (RAID) o `--remote` (2027-01-01, decisiones §34).
      `push --local` y `backup --local`, probados con la RAID real (2027-01-01); falta `--remote` con Drive.
- [ ] `85-home.sh`: RAID y luego Drive, con cuatro intentos (2027-01-01, decisiones §34). Probado con directorios
      temporales; falta en una instalación.
- [ ] `save-config`: commit y push de los dotfiles (2026-12-31, decisiones §44). Probado con un `$HOME` y un
      repo temporales. Falta en una instalación.
- [x] `rclone.conf` en los dotfiles, cifrado (2026-12-30).

## Fase 6: restauración de la configuración

- [x] `secrets.luks`: contenedor único de secretos, con las tres llaves reales, las claves de Secure Boot
      y chezmoi y los certificados personales (2026-12-30, decisiones §35).
- [x] Build, `pixmatic-gate` e instalador con `secrets.luks`, probados en una instalación (el usuario,
      2026-12-30).
- [ ] Retirar `secureboot/db.luks`, `chezmoi.luks` y `chezmoi-key.sh`, que ya no se usan.
- [x] Certificados en Chromium y Firefox (decisiones §35): paquete `pixmatic-certs`, su instalación y módulo
      `87-certificates.sh` (2026-12-30).
  - [x] Prototipo con la ventana de polkit, en los dos navegadores (el usuario, 2026-12-30).
  - [x] `packages/pixmatic-certs/test.sh`: TLS 1.2 y 1.3, sin autorizar y con espera, en los dos, con una
        autorización simulada (2026-12-30).
  - [x] Con los certificados reales, en los dos navegadores del sistema instalado (el usuario, 2026-12-30).
  - [x] En una instalación (el usuario, 2026-12-30).
- [ ] Chromium por políticas: módulo `70-chromium.sh` (decisiones §40).
  - [x] Extensiones (2026-12-31). Probadas con un perfil temporal.
  - [x] Pestañas verticales, en `initial_preferences` (2026-12-31). Igual: probadas con un perfil temporal.
  - [x] Buscador, inicio, contraseñas, notificaciones, descargas, DNS y alertas de rendimiento (2026-12-31). Igual.
  - [x] Sin telemetría, IA ni autocompletado (2026-12-31). Igual.
  - [x] Sin almacén de claves, en `chromium-flags.conf` (chezmoi, 2026-12-31).
  - [ ] Probar (el usuario): en el sistema instalado, donde ya está aplicado, y en una instalación.
- [ ] Firefox: módulo `71-firefox.sh`, lo que no sincroniza la cuenta (decisiones §41).
  - [x] Botón de inicio y contenedores (2026-12-31). Probados con un perfil temporal.
  - [x] Pestañas verticales, buscador, notificaciones, DNS, telemetría, IA y traducción (2026-12-31). Igual.
  - [ ] Probar (el usuario): en el sistema instalado y en una instalación.
- [ ] Dolphin:
  - [x] Sin carpeta Escritorio: módulo `76-user-dirs.sh` (2026-12-31, decisiones §42). Aplicado en el
        sistema instalado.
  - [x] Panel Lugares con `~/repos` y sin «Escritorio»: módulo `77-dolphin.sh` (2026-12-31, decisiones §43). Igual.
  - [x] Vistas por carpeta: `$HOME`, Imágenes, Vídeos y Descargas (2026-12-31, decisiones §43). Igual.
  - [x] Lugares, sin la sección Recientes; sin Baloo (2026-12-31, decisiones §43). Igual.
  - [ ] Dispositivos, sin `cachyos-luks` ni `COS_*`, con «RAID0» y «Windows 11»: regla de udev (2026-12-31, decisiones §43). Falta aplicarla en el
        sistema instalado.
  - [x] Corregido el fallo de `77-dolphin.sh` que detuvo el primer arranque en la instalación de 2027-01-01 (decisiones §43).
        Probados los módulos 76, 77, 78 y 90 en un chroot de esa instalación. Falta repetir la instalación.
  - [x] Abrir y montar `raid0-luks` al arrancar, en `/mnt/raid`; en Dolphin, solo su contenido, como «RAID0» (2027-01-01,
        decisiones §46).
  - [x] RAID0: clave y ranura creadas (el usuario, 2027-01-01).
  - [ ] RAID0: probarlo en una instalación.
  - [ ] Windows, cuando esté cifrado con BitLocker (TPM y PIN): igual, con la opción `bitlk` y una clave de recuperación solo para
        Linux, en `secrets.luks` y fuera de etckeeper. El PIN no sirve desde Linux. Adaptar la regla de «Windows 11» y decidir si
        se monta en solo lectura.
  - [ ] Abrir discos cifrados (USB) desde Dolphin: sin Plasma, nada pide la clave.
  - [ ] Probar en una instalación.
- [ ] qimgv: módulo `78-qimgv.sh` (decisiones §45).
  - [x] Predeterminado para las imágenes, y Okular para DjVu, en `desktop.conf` (2027-01-01).
  - [x] JPEG XL animados (2027-01-01). Probado con carpetas temporales.
  - [x] Tamaño inicial, con tope del 200 %, y zoom con la rueda (2027-01-01). Igual.
  - [x] Idioma, pantalla completa, indicador de zoom, vídeos y calidad JPG (2027-01-01). Igual.
  - [x] Orden por nombre, fondo, barra de información y tira de miniaturas, los de serie (el usuario, 2027-01-01).
  - [ ] Probar (el usuario): en el sistema instalado y en una instalación.
- [ ] Rust: `rustup` y módulo `86-rustup.sh` (2027-01-01, decisiones §8). Falta probarlo en una instalación.
- [ ] Gestos del ratón en los dos navegadores: módulo `82-gestures.sh` (2027-01-01, decisiones §47). Probado con
      perfiles temporales; falta en una instalación.
- [x] Paquetes `chezmoi` y `etckeeper` instalados (2026-12-27).
- [ ] `/etc` con **etckeeper**: no restaura nada; el script de primer arranque hace
      `init` y commits en sus distintas fases, y habilita `etckeeper.timer`
      (decisiones §22). Repo creado y timer habilitado en una instalación (2026-12-30).
- [ ] `$HOME` con **chezmoi** (dotfiles):
  - [x] `chezmoi-key.sh`: crea la clave de `age` en `chezmoi.luks` (2026-12-28, decisiones
        §26). Probado con llaves simuladas.
  - [x] Clave creada con las tres llaves reales (el usuario) y versionada (2026-12-28).
  - [x] Clave SSH de solo lectura para clonar los dotfiles, en el mismo contenedor
        (2026-12-28).
  - [x] El instalador abre el contenedor y el primer arranque aplica chezmoi (2026-12-28).
        Probado el módulo contra GitHub en un `$HOME` temporal, con otra clave SSH, y la
        lectura del contenedor con un volumen simulado.
  - [x] Probado en una instalación (el usuario, 2026-12-30).
  - [x] Repo de dotfiles, privado: `pixmatic/dotfiles` (2026-12-28).
  - [ ] Añadir la configuración, una aplicación cada vez. Hecho: `.gitconfig`,
        `hyprland.lua`, `spotify-launcher.conf`, `gtk-3.0/settings.ini`,
        `hyprland-portals.conf`, `quickshell/desktop`, `~/.ssh` (la clave privada, cifrada; `known_hosts` solo se crea si
        falta).
