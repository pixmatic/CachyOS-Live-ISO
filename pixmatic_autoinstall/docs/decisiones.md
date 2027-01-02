# Decisiones del proyecto

Registro de las decisiones tomadas para la ISO y el instalador propio, con su
fecha y su motivo. Las auditorías y comparaciones de las que salen están en
este mismo directorio (ver [README.md](README.md)). El estado de cada fase
está en [fases.md](fases.md).

Regla general: el sistema instalado debe ser **lo más fiel posible al que
dejan los instaladores oficiales de CachyOS**; toda desviación es deliberada
y se anota aquí.

## 1. Generales

- **Base de la rama de trabajo**: `master` (al día con upstream; el resto de
  ramas están fusionadas, obsoletas o tienen otro objetivo). Trabajo en
  `pixmatic_iso`.
- **Instalación estrictamente online** (2026-11-15): paquetes siempre desde
  los repos, nunca copiando el squashfs del live. En auditorías se ignora
  todo lo exclusivo del modo offline de los instaladores oficiales (en
  Calamares, `settings_offline.conf` y sus módulos, como `unpackfs` o
  `shellprocess@before` con `remove-nvidia`/`removeun`).
- **Instalador propio, de bajo nivel** (2026-11-15), en vez de
  `cachyos-installer` headless. Calamares y `cachyos-installer` (paquete
  `cachyos-cli-installer-new`) son solo **referencia**. Ninguno va en la ISO
  (`cachyos-installer` se quitó el 2026-11-16, al tener instalador propio).
- **Referencia de implementación** de la integración en la ISO: rama
  `wip/quicktest-cli-intagration`.

## 2. ISO live

- **Solo `linux-cachyos`** (2026-11-16), sin `-lts` ni ZFS (`remove.list`
  quita `mkinitcpio.d/linux.preset`, que apunta al `-lts`, y
  `modules-load.d/zfs.conf`). Solo herramientas de disco del instalador
  propio (btrfs, vfat, LUKS2, gptfdisk; sin lvm2/xfsprogs/f2fs-tools/parted/zfs)
  + `nvme-cli` para el borrado seguro del disco (§9). Editor: solo `nano`.
- **Paquetes compilados para x86-64-v3** (2026-11-16): el `archiso/pacman.conf`
  del overlay añade `[cachyos-v3]`, `[cachyos-extra-v3]`, `[cachyos-core-v3]`
  (`mirror.cachyos.org/repo/$arch_v3`) delante de `[cachyos]`. La ISO no
  arranca en CPUs sin -v3; `build.sh` aborta si la CPU no soporta -v3
  (mkarchiso ejecuta los scriptlets durante la build). El `pacman.conf` del propio
  live (`airootfs/etc/pacman.conf`) sigue siendo el genérico de upstream.
- **Exclusivamente UEFI con systemd-boot** (2026-11-16; desde el 2026-12-26, con
  una UKI en lugar de systemd-boot, §18), sin GRUB ni syslinux:
  `bootmodes=('uefi.systemd-boot')` en `profiledef.append.sh`; `remove.list`
  quita `grub/`, `syslinux/` y `efiboot/loader/entries`; el overlay trae
  `efiboot/loader/loader.conf` (`timeout 0`, sin auto-entries ni firmware) y
  una única entrada (`linux-cachyos`, mismos parámetros que la entrada por
  defecto de GRUB). Arranca directo; manteniendo pulsado espacio aparece el
  menú. `prepare_profile.sh` no llama a `change_grub_version`; `grub` y
  `syslinux` fuera del live. `mkarchiso` genera la ESP como partición GPT
  (sirve para `dd` a USB). **Sin el hook `memdisk`** en el initramfs del
  live (2026-12-14): solo sirve para arrancar la ISO cargada en RAM por
  memdisk, que es solo BIOS, y su binario `memdiskfind` es de `syslinux`
  (sin él, mkinitcpio daba `ERROR: binary not found: 'memdiskfind'`). Lo
  quita el drop-in `mkinitcpio.conf.d/pixmatic-no-memdisk.conf` del overlay,
  que filtra `HOOKS` tras el `archiso.conf` de upstream (mkinitcpio los
  concatena por orden alfabético y los carga con bash), en vez de sustituir
  `archiso.conf`: así se heredan los demás cambios de upstream en `HOOKS`.
- **Teclado español en la consola del live** (2026-11-16): `vconsole.conf`
  con `KEYMAP=es` en el overlay (upstream no trae ninguno: era `us`). El
  initramfs de archiso no lleva hook de teclado; lo aplica
  `systemd-vconsole-setup` al arrancar el sistema.
- **SSH al live sin contraseña ni claves**, como `root` y `liveuser`
  (2026-11-16), para depurar instalaciones en VM:
  `airootfs/etc/ssh/sshd_config.d/20-pixmatic.conf` con `PermitRootLogin
  yes`, `PasswordAuthentication yes` (ya en `10-archiso.conf` de upstream) y
  `PermitEmptyPasswords yes`. Las dos cuentas ya tienen la contraseña vacía en
  el `shadow` de upstream; sshd usa `UsePAM no`, así que entra sin preguntar
  (comprobado con `sshd -T`). **Riesgo**: cualquiera en la red del live entra
  como root. Solo afecta al live, no al sistema instalado.
- `packages.x86_64` propio (~50 paquetes), sin Plasma, Calamares, herramientas
  de VM ni de rescate; sin `cachyos-hooks` ni `cachyos-settings` (verificar en
  la prueba que no hacían falta). `default.target` → `multi-user.target`.
  Con `pv` (2026-12-14), como upstream: el hook `archiso` lo usa para
  mostrar el progreso de `copytoram` (sin él, avisa y copia con `cp`).
- **Perfiles y componentes propios** (2026-12-14): `build.sh -P <perfil>`
  (obligatorio) aplica como capas sobre el `archiso/` de upstream los
  componentes que lista el perfil (`components/<nombre>/`, reutilizables) y
  el propio perfil (`profiles/<nombre>/`). **Un perfil vacío produce la misma
  ISO que `./buildiso.sh`** (escritorio de upstream): toda personalización
  (overlay, `remove.list`, paquetes, `profiledef.append.sh`,
  `settings.jsonc`, `prepare_profile.sh`) va en capas. Lo que había hasta
  ahora pasa al perfil **`cli`** y al componente **`installer`** (el
  instalador propio, aparte porque puede usarse en otros perfiles). Las
  menciones de este documento a `remove.list`, `profiledef.append.sh`,
  `prepare_profile.sh`, el overlay o `packages.x86_64` anteriores a esta
  fecha se refieren hoy a los de `profiles/cli/`, y las de `settings.jsonc`,
  al de `components/installer/`. Se descarta usar el mecanismo de upstream
  (`buildiso.sh -p` con una rama en `prepare_profile()`): solo cambia
  paquetes y display manager sobre un `archiso/` compartido y exigiría
  modificar `util-iso.sh`, `profiledef.sh` y `pacman.conf` de upstream, con
  conflictos en casi cada merge. También un perfil de archiso completo y
  propio: se perdería la herencia automática de los cambios de upstream. Dos
  niveles (componentes y perfil), sin componentes anidados. Detalle en
  [build.md](build.md#perfiles-y-componentes).

## 3. Referencia del sistema instalado

- **Replicar el sistema resultante de Calamares, con la forma de NCI**
  (2026-11-15, tras [comparacion-base-resultante.md](comparacion-base-resultante.md)):
  secuencia lineal de pasos con nombre, `pacstrap` + `arch-chroot`, fácil de
  pasar a bash. De Calamares, sobre todo: `pacman.conf` con repos optimizados
  y `SigLevel` global (no el `Optional TrustAll` de NCI), yescrypt (no MD5 ni
  SHA-512), `/root` 0750, Plymouth completo (hook + tema), LUKS2 y **abortar
  si falla un paso crítico** (NCI solo avisa).
- **Qué se toma de NCI** (desviaciones deliberadas respecto a Calamares):
  - cmdline limpia, sin parámetros duplicados (Calamares repite
    `nowatchdog quiet splash`);
  - ESP sin restos (nada de `/boot/<machine-id>/<kver>/`);
  - target sin restos: caché de paquetes vacía (NCI `0.13.0` ya la deja
    llena; la decisión se mantiene, pero ya no es «como NCI»), sin `.pacnew`,
    sin `remove-nvidia`, sin `/etc/default/*` ni el enlace roto
    `ly@tty2.service`;
  - `snapper`, y snapshot de instalación si está `cachyos-snapper-support`
    (grupo *Snapper*, a `true` desde 2026-11-23, §8);
    **sin `btrfs-assistant`** (2026-11-22): NCI lo instala, pero es una GUI
    Qt6 sin lanzador ni agente de polkit en este sistema, y `snapper` y
    `btrfs-progs` cubren lo mismo desde la consola (Calamares con
    systemd-boot no instala ninguno de los dos);
  - `ModemManager` **no se activa** (Calamares sí), 2026-11-16.
- **Kernel único**: `linux-cachyos` (+ headers), sin `-lts` (como NCI;
  Calamares instala los dos).
- **Shell del usuario: fish** (como Calamares). Omarchy 4.x no lo exige (su
  shell es bash). Pendiente de confirmar al cerrar la Fase 3.
- Valores provisionales (en `settings.jsonc`): ESP de 2 GiB en `/boot` sin
  cifrar, `es_ES.UTF-8`, teclado `es`, `Europe/Madrid`.

### Decisiones de detalle (2026-11-16)

Cierran los puntos de decisión de
[comparacion-base-resultante.md](comparacion-base-resultante.md#decisiones-tomadas-2026-11-16):

- `HOOKS` con `keyboard` **antes de `autodetect`** (como NCI): módulos de todos
  los teclados para escribir la frase de LUKS con cualquiera.
- Plymouth **como Calamares**: `UseSimpledrm=1` en un drop-in de
  `/etc/plymouth/plymouthd.conf.d/` (sin tocar el fichero del paquete; **no
  es posible**, ver §9) y
  `HOOKS` **sin `kms`**. Resultado previsto: `base systemd keyboard autodetect
  microcode modconf block sd-vconsole plymouth sd-encrypt filesystems` (orden
  exacto a confirmar al escribir el drop-in).
- `zswap.enabled=0` en `/etc/kernel/cmdline` (como NCI; coherente con zram).
- Mapper LUKS: `root` (lo fija gpt-auto).
- `luksFormat`: valores por defecto de `cryptsetup` para LUKS2 (argon2id).

## 4. Disco, cifrado y montajes

> Desde el 2026-12-22 el disco (GPT y LUKS2) se prepara aparte y el
> instalador solo formatea: ver §12, que prevalece sobre lo que sigue.

- **LUKS2 al particionar** (`cryptsetup luksFormat`); la raíz se desbloquea en
  el initrd por gpt-auto (`gpt-auto-root-luks` → `/dev/mapper/root`,
  initramfs con systemd y `sd-encrypt`). El TPM2 es la Fase 5.
- **TRIM a través de LUKS** (2026-11-26, desviación deliberada): la raíz se
  abre al instalar con `cryptsetup open --allow-discards --persistent`, que
  guarda el indicador `allow-discards` en la cabecera LUKS2; libcryptsetup lo
  aplica en cada apertura, también la de gpt-auto/`crypttab` en el initrd,
  sin opciones en la cmdline ni en `crypttab` (y sobrevive al cambio a TPM2
  de la Fase 5). Sin él, dm-crypt anuncia `discard_max_bytes = 0` aunque el
  disco admita TRIM: btrfs (kernel ≥ 6.2) solo activa `discard=async` por su
  cuenta si el dispositivo anuncia discard, y `fstrim` (con
  `--quiet-unsupported`) se salta la raíz sin avisar. Con él, btrfs activa
  `discard=async` solo (sin tocar `rootflags`), ya durante la instalación, y
  se mantiene `fstrim.timer` (semanal, el del paquete `util-linux`, que
  Calamares ya activa, Cal §28) como red de seguridad.
  - Los oficiales **no** lo hacen: Calamares escribe `crypttab` sin opciones y
    arranca con `rd.luks.uuid=` sin `rd.luks.options`; NCI `0.13.0` ni
    `crypttab` ni `--allow-discards`. Con LUKS, sus instalaciones no tienen
    TRIM en la raíz.
  - Coste aceptado: quien vea el disco cifrado puede saber qué bloques están
    libres (y deducir tamaño de uso o el sistema de ficheros); no revela datos.
  - Disco de destino: Crucial T710 2 TB (NVMe PCIe 5.0, SM2508), con TRIM
    (Dataset Management). Comprobar en el equipo: `lsblk --discard` con
    valores en `root` (dm), `cryptsetup luksDump` con
    `Flags: allow-discards`, `dmsetup table root` con `allow_discards` y
    `discard=async` en `findmnt -no OPTIONS /`.
- **Sin `/etc/fstab`**: montajes «a la manera moderna» de systemd
  (Discoverable Partitions Specification + `systemd-gpt-auto-generator`, que
  se habilita al exportar `LoaderDevicePartUUID`: lo hacía systemd-boot y,
  desde el arranque directo con UKI (§9), lo hace systemd-stub si no lo ha
  puesto un gestor de arranque, man `systemd-stub`). Implica:
  - tipos GPT correctos: ESP `C12A7328-F81F-11D2-BA4B-00A0C93EC93B` (se monta
    sola en `/boot` con automount) y raíz x86-64
    `4F68BCE3-E8CD-4DB1-96E7-FBCAF984B709` (no el `0FC63DAF…` genérico que
    usan los dos oficiales); con LUKS, gpt-auto también la desbloquea;
  - `/tmp` como tmpfs por `tmp.mount` de systemd;
  - **raíz**: `btrfs subvolume set-default` de `@`; la cmdline
    (`/etc/kernel/cmdline`) **no lleva `root=` ni `subvol=`**, solo
    `rootflags=noatime,compress=zstd:1` (en btrfs casi todas las opciones son
    del sistema de ficheros entero y las fija el primer montaje). Así
    `snapper rollback` (que cambia el subvolumen por defecto) funciona sin
    tocar el bootloader, y la cmdline es estable y sin UUID;
  - **resto de subvolúmenes**: layout **plano** en el nivel superior del btrfs
    (hermanos de `@`) y **una unidad `.mount` por montaje** en
    `/etc/systemd/system/` (`What=/dev/gpt-auto-root`, `Type=btrfs`,
    `Options=subvol=@x`, `WantedBy=local-fs.target`; nombre con
    `systemd-escape -p --suffix=mount <ruta>`). En el instalador, una función
    tipo `add_subvol <subvol> <ruta>` que crea el subvolumen y su unidad.
    Montajes futuros (subvolúmenes, discos de datos, `.automount`) siguen el
    mismo patrón y quedan en `/etc` (versionados con etckeeper);
  - `What=/dev/gpt-auto-root` sin UUID: comprobado en systemd 262 (man
    `systemd-gpt-auto-generator`, reglas udev `13-dm-disk.rules:46` y
    `90-image-dissect.rules:21-30`): udev crea el enlace para la raíz
    descubierta vía `LoaderDevicePartUUID`; con LUKS apunta al mapper abierto
    `/dev/mapper/root`; `rootflags=` se respeta. Confirmar en VM que existe
    tras salir del initrd.
  - Descartados: `systemd.mount-extra=` (montajes en la cmdline, que crece y
    obliga a regenerar entradas) y subvolúmenes anidados en `@` (no necesitan
    montaje, pero un rollback deja fuera `/home`, `/var/log`…).
  - Cmdline sin `root=`: `/etc/kernel/cmdline` va dentro de la UKI (§9).

## 5. Paquetes: un único `pacstrap`

- **Un único `pacstrap` principal** con todos los paquetes de repositorio:
  base, kernel, conjunto oficial, escritorio, aplicaciones de Omarchy
  elegidas y programas adicionales de la configuración. Nunca transacciones
  aparte (salvo las de `chwd`). Motivos: una sola resolución de dependencias
  (falla pronto y entero), initramfs generado una vez y ya correcto (sin
  desactivar el hook como Calamares ni regenerar como NCI), hooks de pacman
  una sola vez, y al crear el usuario **después** de los paquetes,
  `useradd -m` ya copia el skel del escritorio (sin la recopia de Calamares).
  Reintentos ante fallos de red: repetir el mismo `pacstrap` (la caché
  conserva lo descargado; Calamares reintenta hasta 6). Solo valen paquetes
  de los repos del `pacman.conf` del `pacstrap` (el AUR no cabe); validar la
  lista antes de empezar.
- **Antes del `pacstrap`**, escribir en el target solo ficheros **sin dueño**
  (si un paquete trae el fichero, pacman aborta por conflicto; de ahí los
  `.pacnew` de Calamares): `pacman.conf` (con `-C` y copiado al final),
  `/etc/vconsole.conf`, `HOOKS` en un drop-in de `/etc/mkinitcpio.conf.d/`
  (no se edita `mkinitcpio.conf`, que es del paquete; desviación deliberada
  respecto a ambos oficiales), `/etc/kernel/cmdline` y la línea de
  `/etc/crypttab` (el del paquete queda como `.pacnew` y se recupera después,
  §9).
- **Pasos aparte**, solo donde hay dependencia real: `chwd -a` (detecta el
  hardware desde el target y usa su propio pacman; puede añadir NVIDIA y
  regenerar el initramfs; con `gaming_packages`, el `pacstrap` da por
  instalados los drivers Vulkan que pone, §8; la UKI ya la deja
  el `pacstrap`, §9); tema visual de Hyprland (ficheros en el `$HOME` del
  usuario, o en chezmoi en la Fase 6).
- **Orden**: preparar configuración → llaveros de los repos extra en el live
  → `pacstrap` único → ajustes del sistema → crear usuario → ajustes del
  usuario (`kb_layout` en la config de Hyprland, tema) → `chwd` →
  instantánea de instalación
  (con `cachyos-snapper-support`).
- Verificar en VM: que el hook de `mkinitcpio` corre al final de la
  transacción (con `plymouth` ya instalado) y que el drop-in de
  `mkinitcpio.conf.d/` sustituye a los `HOOKS` de `mkinitcpio.conf`.

## 6. Repositorios y llaveros

Desviación deliberada (2026-11-16): ningún instalador oficial de CachyOS
añade estos repos.

- **Orden de prioridad** en el `pacman.conf` del `pacstrap` y del sistema
  instalado: repos de CachyOS (optimizados y `[cachyos]`) → `[core]`,
  `[extra]`, `[multilib]` → **`[omarchy]`**
  (`https://pkgs.omarchy.org/stable/$arch`, con `omarchy-keyring`) →
  **`[chaotic-aur]`** (última prioridad; `Include =
  /etc/pacman.d/chaotic-mirrorlist`, con `chaotic-keyring` y
  `chaotic-mirrorlist`).
- `[omarchy]` **solo con la personalización «omarchy» activada**;
  `[chaotic-aur]` siempre.
- `[omarchy]` va **detrás** de CachyOS para que no sustituya `quickshell`,
  `yay`, `walker`, `localsend`, `limine-*`… Su repo estable x86_64 **no
  publica** `hyprland` ni `nvidia-utils`/`nvidia-open-dkms` (comprobado en su
  base de datos real; sus PKGBUILDs no coinciden con lo publicado). De las 162
  aplicaciones de `omarchy-base.packages` sirve 32 y 27 solo existen en él;
  `nvim` no existe en ningún repo comprobado (Arch: `neovim`). Detalle en
  [auditoria-omarchy.md §5](auditoria-omarchy.md#5-repositorios-y-pacmanconf).
- `omarchy-hyprland-titlebars`: el publicado depende de `hyprland=0.56.2`
  exacto y CachyOS tiene 0.57.2 → **hoy no se puede instalar**; cada salto de
  versión de Hyprland en CachyOS lo romperá hasta que Omarchy lo siga.
  Marcarlo con ese aviso en `settings.jsonc`.
- **Llaveros: `pacman-key --recv-keys` + `--lsign-key` en el live, al
  instalar** (decidido 2026-11-16; necesita red y servidor de claves; no se
  meten en la ISO al construirla). `omarchy-keyring`, `chaotic-keyring` y
  `chaotic-mirrorlist` solo existen en sus repos, así que el live tiene que
  confiar en sus claves antes del `pacstrap`. Claves verificadas (detalle en
  [auditoria-omarchy.md](auditoria-omarchy.md#claves-de-firma-verificadas-2026-11-16)):
  - `[omarchy]`: `40DFB630FF42BCFFB047046CF0134EE680CAC571`
    (`Omarchy <pkgs@omarchy.org>`; firma con la primaria, la misma que firma
    su ISO). Su base de datos no va firmada.
  - `[chaotic-aur]`: **dos** claves,
    `EF925EA60F33D0CB85C44AD13056513887B78AEB` (firma `chaotic-keyring`) y
    `67BF8CA6DA181643C9723B4ED6C9442437365605` (su subclave firma
    `chaotic-mirrorlist` y el resto; caduca 2028-06-14). Las instrucciones
    oficiales solo firman la primera porque luego instalan `chaotic-keyring`;
    con un `pacstrap` único hacen falta las dos.
  - Servidor explícito: `pacman-key --recv-keys --keyserver
    hkps://keyserver.ubuntu.com` (probado; el `gpg.conf` de pacman no fija
    servidor). Huellas completas, no ID cortos.
- `chaotic-mirrorlist` no está en el live: para el `pacstrap` usar un
  `Server =` de Chaotic directo (o `pacman -U` del paquete desde su CDN); el
  sistema instalado queda con el `Include` al mirrorlist del paquete.
- Los tres paquetes de llavero van también en el `pacstrap`, para que el
  sistema instalado quede con sus llaveros.

## 7. Hyprland y Omarchy

- **Hyprland** (escenario A de
  [sistema-resultante-hyprland.md](sistema-resultante-hyprland.md)): el grupo
  de Calamares `cachyos-staging` (`hyprland dolphin kitty sddm
  cachyos-hypr-noctalia`) dentro del `pacstrap` único, desde los repos
  optimizados y abortando si falla. SDDM con `systemctl enable sddm`, sin el
  `/etc/sddm.conf` inútil de Calamares ni el `ly@tty2.service` roto de
  `dmcheck`. Los dotfiles llegan por `useradd -m`. Se corrige lo que tienen
  mal ambos oficiales: Hyprland sin `kb_layout` (queda en `us`); tras
  `useradd -m`, `pixmatic-install` añade al final de
  `~/.config/hypr/hyprland.lua` del usuario `hl.config({ input = { kb_layout
  = "<xkbmap>" } })` (2026-11-16; desde el 2026-12-28 lo lleva el fichero de
  chezmoi, ver abajo). Un `hl.config` posterior solo cambia las
  claves que nombra (así funcionan los overrides de usuario de Omarchy,
  `omarchy:config/hypr/input.lua`); `inputs.lua` de `cachyos-hypr-noctalia`
  `1.2.6` solo fija `accel_profile`. No se toca `/etc/skel` (es del paquete). Los ficheros
  del greeter noctalia (`allow_empty_password = true`) llegan con el paquete
  pero no se usan con SDDM.
- **Sistema mínimo: Hyprland sin Noctalia, sin display manager ni greeter,
  con inicio de sesión directo** (2026-11-22; desviación deliberada de los
  dos oficiales). Contexto: la ISO oficial publicada (`260809`) descarga al
  instalar `cachyos-calamares-next` (rama `cachyos-dev`), que pone greetd +
  `noctalia-greeter`; la de `master` (`cachyos-staging`) pone SDDM (desde
  `cachyos-calamares` 3.4.2-10, otra vez greetd + `noctalia-greeter`:
  [impacto-calamares-3.4.2-10.md](impacto-calamares-3.4.2-10.md)). Ninguno
  de los dos: se quitan `cachyos-hypr-noctalia` (y con él Noctalia, `uwsm` y
  sus dependencias), `sddm`, `dolphin` y `kitty` (a `false` en el grupo;
  `dolphin`, a `true` desde el 2026-12-27, §8).
  Terminal: `alacritty`. Primero se planteó greetd + regreet (en cage); se
  descartó el mismo día: por ahora no hay greeter.
  - `pixmatic-install` escribe
    `/etc/systemd/system/getty@tty1.service.d/autologin.conf` (`agetty
    --noreset --noclear --autologin <usuario> - ${TERM}`, la misma forma que
    el `autologin.conf` de upstream para `liveuser` en el live) y, si se
    instala `hyprland`,
    `~/.config/fish/conf.d/pixmatic-hyprland.fish`: en un login de fish en
    `/dev/tty1` sin `WAYLAND_DISPLAY`, lanza `start-hyprland` (el `Exec=` de
    `hyprland.desktop`; la sesión de `uwsm` no sirve sin `uwsm`). Desde el
    2026-12-31, solo entra solo una vez por arranque, y al salir de Hyprland
    se cierra la sesión (§37). Ningún
    `display-manager.service`; `default.target` sigue siendo
    `graphical.target`.
  - Sin autenticación hasta la Fase 5: con la raíz LUKS2 de contraseña
    vacía (§4), cualquiera que encienda el equipo entra en la sesión. La
    protección llegará con el desbloqueo de LUKS2 (Fase 5); Omarchy hace lo
    mismo a la inversa (autologin **solo** si el disco está cifrado, porque
    la frase de LUKS es la frontera de autenticación,
    [auditoria-omarchy.md](auditoria-omarchy.md)).
  - **`polkit` en `extra_packages`** (2026-12-26): sin él, `Ctrl+Alt+F2` no
    hace nada en Hyprland. Hyprland pide el cambio de consola a logind
    (`SwitchTo`, por libseat), logind consulta a polkit
    (`org.freedesktop.login1.chvt`, permitido a la sesión activa) y, si polkit
    no está, lo deniega a quien no sea root. Con los escritorios oficiales
    llega como dependencia; en el sistema mínimo no lo trae nada. Sin agente
    gráfico: las acciones que pidan autenticación siguen sin diálogo.
  - Ese fichero no entra en chezmoi (2026-12-28): lo escribe solo el script de
    primer arranque (§22). Si chezmoi lo restaurase antes, un primer arranque
    fallido lanzaría Hyprland al entrar en tty1. El resto de
    `~/.config/fish/` sí puede gestionarlo: solo toca lo que se le añade.
    Por lo mismo, su módulo es el último, `90-hyprland.sh` (2026-12-29; antes,
    `70-`): si falla otro, el fichero no llega a existir.
  - Sin dotfiles en `/etc/skel`, tras `useradd -m` el script copia la config
    de ejemplo del paquete (`/usr/share/hypr/hyprland.lua`, la que Hyprland
    generaría en el primer arranque pero sin `autogenerated = true`, que
    muestra un aviso) a `~/.config/hypr/hyprland.lua` del usuario, cambia
    `local terminal = "kitty"` por `"alacritty"` si `alacritty` está y
    `kitty` no, y añade el `kb_layout` como arriba. `SUPER+E` abre
    `dolphin` (instalado desde el 2026-12-27, §8); `SUPER+R`,
    `hyprlauncher` (ídem; retirado el 2026-12-28, §29).
  - **`hyprland.lua` pasa a ser de chezmoi** (el usuario, 2026-12-28); su primera
    versión es la que generaba el script, que ya no lo crea ni le pone el teclado.
    El `kb_layout` va ahora en ese fichero, no sale de `xkbmap`. Lo pone el
    módulo `80-chezmoi.sh` (§26), que falla si el repo no lo trae: Hyprland crearía el
    suyo, con teclado `us` y `kitty`, que no se instala.
  - Sin probar en VM todavía (el usuario).
- **Omarchy no se aplica** (2026-11-16). Solo se toman **(a) aplicaciones**
  que se elijan y **(b) el tema visual de Hyprland**. No se instalan
  `omarchy`/`omarchy-settings` ni se ejecutan sus comandos. Así no importan
  sus conflictos con CachyOS (Limine obligatorio, HOOKS busybox,
  `pacman.conf` sustituido, `os-release`, NVIDIA por DKMS, ficheros
  sobrescritos en cada actualización). Referencia: tag `v4.5.0`
  ([auditoria-omarchy.md](auditoria-omarchy.md)).
  - **Aplicaciones**: de `install/omarchy-base.packages`. No trae coreutils
    en Rust (ni `uutils-coreutils` ni `sudo-rs`); trae **sustitutos modernos
    de herramientas de terminal** con alias en `default/bash/aliases`: `eza`
    (`ls`), `bat` (`cat` y `MANPAGER`), `fd` (`find`), `ripgrep` (`grep`),
    `zoxide` (`cd`), `starship` (prompt), todos en Rust, más `fzf` y `btop`.
    Para los alias en fish, `omarchy-fish` como referencia (sin instalarlo).
  - **Tema visual**: por defecto **Tokyo Night** (`install/user/theme.sh`);
    24 temas en `themes/<nombre>/` (`colors.toml`, fondos, iconos…). Las
    configs con colores se generan con `omarchy-theme-set` desde
    `default/themed/*.tpl` (`hyprland.lua.tpl`: bordes con el `accent`;
    también kitty, btop…). La config de Hyprland está en Lua
    (`config/hypr/*.lua`, con `looknfeel.lua` para bordes, huecos,
    animaciones y desenfoque) y el escritorio (barra, lanzador,
    notificaciones) es **Quickshell** (`shell/`), no waybar/walker.

## 8. Configuración del instalador (`settings.jsonc`)

- La configuración del instalador propio va en
  **`pixmatic_autoinstall/settings.jsonc`** (hoy `components/installer/settings.jsonc`, §2) (2026-11-16), con su estilo: todas
  las opciones presentes y las no usadas comentadas con descripción, valores
  y valor por defecto. Tendrá al menos:
  - una clave para **activar/desactivar la personalización «omarchy»**
    (opcional; desactivada = Hyprland de CachyOS tal cual);
  - una clave con **qué aplicaciones y temas de Omarchy se insertan**:
    **todas** las aplicaciones de `install/omarchy-base.packages` del tag
    auditado y **todos** los temas de `themes/` (24 en `v4.5.0`),
    **comentados**; se activan descomentando;
  - una clave con **programas adicionales** (`extra_packages`, vacía).
- **Esquema propio, sin `cachyos-installer`** (2026-11-16): al quitarlo de la
  ISO, el fichero deja de seguir su formato. Se conservan sus nombres para
  `device`, `hostname`, `locale`, `xkbmap`, `timezone`, `user_name`,
  `user_pass` y `root_pass`, y se quitan las claves que no aplican porque el
  script fija esos valores según este documento (modos de instalación,
  particionado y sistema de ficheros, `hw_clock`, `user_shell`,
  `user_groups`, kernel, bootloader, `os_prober`, escritorio y `netinstall`
  con su formato, perfiles de servidor, `post_install`, `chwd`, `hostcache`,
  `carry_network`) y los alias. `device` y `on_finish` (clave nueva hasta
  entonces) se quitaron el 2026-11-17: el disco y qué hacer al terminar se
  eligen en el menú (§10).
- Claves nuevas: `console_keymap` (por defecto, `xkbmap`),
  `user_fullname` (GECOS), `extra_packages`, `additional_packages` y
  `gaming_packages` (§8, más abajo). La clave `confirm` (pedir
  escribir YES antes de borrar el disco) se quitó el 2026-11-17: el
  instalador no hace ninguna pregunta.
- **Sin claves `firewall` ni `ssh_server`** (2026-11-22): las casillas
  `ufw` y `openssh` de `additional_packages` deciden, como en Calamares. Con
  `ufw` instalado se activa como en Cal §30 (ver §9). Con `openssh`
  instalado se activa `sshd.service`: **desviación deliberada**, porque
  Calamares lo instala pero no lo activa; si se marca, es para usarlo. Con el
  `sshd_config` del paquete (`PermitRootLogin prohibit-password`,
  `PasswordAuthentication yes`): el usuario entra con contraseña, root no
  (desde el 2026-12-26, solo con claves: §17).
  Con `ufw` activo, el puerto 22 queda bloqueado. Antes, `firewall` activaba ufw y
  `ssh_server` (2026-11-17, para depurar) instalaba `openssh`, escribía
  `/etc/ssh/sshd_config.d/20-pixmatic.conf` (`PermitRootLogin yes`,
  `PasswordAuthentication yes`) y activaba `sshd.service`; ambas añadían su
  paquete aunque la casilla estuviera a `false`. Para depurar desde el
  primer arranque, marcar `openssh`.
- **`additional_packages`** (2026-11-16): árbol con los grupos de netinstall
  de Calamares (`netinstall.yaml` de `cachyos-staging`), grupo → (subgrupo →)
  paquete: `true`/`false`, como se marcan en Calamares. Se instalan los
  paquetes a `true`, dentro del `pacstrap` único; un grupo comentado no se
  instala. Las listas viven en `settings.jsonc` (el script no las repite) y
  se pueden ampliar.
  - **Grupo marcado sin ningún paquete**: en Calamares no existe; el estado
    de un grupo se deriva de sus hijos y, al desmarcar todos, el grupo se
    desmarca solo (`src/modules/netinstall/PackageTreeItem.cpp:210-238`), y
    la instalación solo recoge paquetes marcados
    (`PackageModel.cpp:344-365`), sin otro efecto. Aquí, un grupo con todos
    a `false` no instala nada: mismo resultado.
  - Valores del fichero: preseleccionados en Calamares, a `true` y enteros
    (con sus paquetes gráficos, por fidelidad): *CachyOS Packages*, *CachyOS
    shell configuration*, *Base-devel + Common packages* (por subgrupos) y
    *Plymouth*. Opcionales sin escritorio, a `false` y sin sus paquetes
    gráficos: *Printing-Support* (sin `system-config-printer`) y *Support
    for HP Printer/Scanner* (sin `python-pyqt5`, que solo usa la interfaz
    gráfica de `hplip`). De escritorio, **activos** (2026-11-17; antes comentados): *Firefox
    and language package* e *Hyprland* (paquetes, SDDM y teclado; aplicaciones
    y tema de Omarchy, Fase 3).
    Fuera el resto de escritorios y *Accessibility Tools* (`orca`,
    `mousetweaks`). *CachyOS required* sigue fijo (ya está en la lista de
    `pacstrap.conf`).
  - **Sistema mínimo** (2026-11-22; desviación deliberada): se mantienen
    todos los paquetes en el fichero, pero a `true` solo lo imprescindible:
    `wireless-regdb` (además, dependencia de `cachyos-settings`), `linux-firmware`,
    `noto-fonts` (una fuente para Hyprland y alacritty),
    `cachyos-micro-settings` (el editor `micro`, que llega como su
    dependencia, con la config de CachyOS; hasta el 2026-11-22, `nano`),
    `alacritty`, `cachyos-settings` (ya fijo en `pacstrap.conf`) y, en
    *Hyprland*, solo `hyprland`.
  - **Red sin NetworkManager** (2026-11-22, decisión del usuario;
    desviación respecto a Calamares, que usa NetworkManager): conexión por
    Ethernet con DHCP, sin Wi-Fi. `networkmanager` y `wpa_supplicant` a
    `false`. Si `networkmanager` no se instala, el script enlaza
    `/etc/systemd/network/89-ethernet.network` →
    `/usr/lib/systemd/network/89-ethernet.network.example` (el ejemplo de
    systemd: DHCPv4 y DHCPv6 en todo enlace Ethernet físico; el enlace es el
    primer método que indica su cabecera, y sigue las actualizaciones de
    systemd), activa `systemd-networkd` (con él,
    `systemd-networkd-wait-online`) y `systemd-resolved`, y enlaza
    `/etc/resolv.conf` → `../run/systemd/resolve/stub-resolv.conf` al final,
    tras el último `arch-chroot`. Sin `.network`, networkd no gestiona
    ninguna interfaz: los que trae activos son para contenedores, VM y
    túneles. Sin cable, lo que espere a `network-online.target` retrasa el
    arranque hasta 2 minutos. Con `networkmanager` a `true`, todo vuelve a
    ser como en Calamares. Wi-Fi, si hiciera falta: `iwd`.
  - **Uso multimedia y juegos** (2026-11-22, decisión del usuario): se
    activan además, sin añadir aplicaciones, las casillas necesarias para
    ese uso: audio (`pipewire-pulse`, `wireplumber`, `pipewire-alsa`,
    `alsa-utils`, `sof-firmware`, `realtime-privileges`), códecs
    (`gst-libav`, `gst-plugin-dav1d`, `gst-plugin-pipewire`,
    `gst-plugins-bad`, `gst-plugins-ugly`), Bluetooth para mandos y audio
    (`bluez`, `bluez-utils`; activa `bluetooth.service`), fuentes
    (`noto-fonts-emoji`, `noto-fonts-cjk`, `ttf-liberation`, la que esperan
    Steam y muchos juegos como sustituta de Arial) e integración
    (`xdg-utils`, `xdg-user-dirs`). Siguen a `false`, por no hacer falta para
    ese uso: `alsa-firmware`, `alsa-plugins`, `pavucontrol` (aplicación),
    `libdvdcss` (sin lector de DVD), `vlc-plugins-all` (solo sirve con VLC),
    `ffmpegthumbnailer` y el resto. Los drivers de la GPU (Mesa, Vulkan, y
    sus versiones de 32 bits) los pone `chwd`, y Steam, Proton, gamemode,
    etc. no están en ningún grupo: irán en `extra_packages` cuando se
    elijan aplicaciones. `avahi` llega como dependencia (de
    `pipewire-pulse`), y con él se activa `avahi-daemon`, como en
    Calamares. Los grupos replican las listas de
    Calamares: lo que no esté en ellas iría en `extra_packages` (hoy
    vacío), no en un grupo, salvo los grupos *Snapper* y *Hyprland
    ecosystem* (abajo). A `false` todo lo
    demás, incluidos *Plymouth* (initramfs sin su hook), `cachyos-fish-config`
    (se instala `fish` suelto; a `true` desde el 2027-01-01, §30), audio (PipeWire), Bluetooth y *Firefox*.
    También `openssh` y `ufw`: sin ellos no hay sshd ni cortafuegos.
  - **Aplicaciones básicas** (2026-12-27, decisión del usuario; amplía el
    sistema mínimo): a `true` en sus grupos, `firefox` y
    `firefox-i18n-es-es`, `dolphin`, `git`, `openssh` (activa `sshd`, solo
    con claves: §17), `unzip`, `rsync`, `btop`, `ripgrep` y `micro` (ya llegaba con
    `cachyos-micro-settings`; ahora, explícito); en
    `extra_packages`, por no estar en Calamares, `chromium`, `github-cli` e `insync`
    (solo está en `[chaotic-aur]`, §6); desde el 2026-12-29, también
    `rclone`. Gestor de archivos: solo `dolphin`; `cosmic-files`, que estaba
    a prueba, se quitó el 2026-12-31 (con él se va `gvfs`, que solo traía él).
    Los diálogos de COSMIC (§27) no lo necesitan: el portal lleva su código
    dentro. Reproductores de vídeo, a prueba:
    `mpv` con la interfaz `mpv-uosc`, y `mpc-qt`, que usa mpv por debajo
    (estos dos, de `[chaotic-aur]`). Visor de imágenes, a prueba:
    `qimgv-git` (de `[chaotic-aur]`) con `kimageformats` (más formatos en Qt
    6; HEIC y RAW, con `libheif` y `libraw`, opcionales suyas); si no convence, XnView MP, que no está en los repos y habría que
    empaquetar. Editores gráficos: `notepadnext`, `cosmic-text-editor` y
    `visual-studio-code-bin` (el de Microsoft); el primero y el último, de
    `[chaotic-aur]`. Visor de PDF: `okular`. Compresor: `ark`,
    con `unrar` a `true` en su grupo. Calculadora: `qalculate-qt`. Música:
    `spotify-launcher`, que descarga Spotify en el `$HOME` del usuario al
    abrirlo por primera vez. `chezmoi` y `etckeeper`, solo instalados hasta
    la Fase 6: sin repositorio en `/etc`, los hooks de pacman de `etckeeper`
    no hacen commits ni abortan la transacción (revisado en 1.18.23-3).
    Contraseñas: ningún programa desde el 2026-12-30 (antes, `keyguard-bin`,
    §21); se probará la extensión de Bitwarden en Chromium. `paru`, para mantener lo del AUR. IA:
    `claude-code`, `claude-desktop`, `antigravity-cli` y `antigravity`; sin
    `gemini-cli`, que Google sustituye por `antigravity-cli`. Modelos
    locales: `ollama-vulkan` (Vulkan y no ROCm: mucho menor y, según las
    comparativas públicas, más rápido en RDNA 4 salvo con contextos largos; su
    servicio no se activa) y `lmstudio-bin`, del AUR (§21). De
    COSMIC, además: `cosmic-monitor` y, a prueba, `cosmic-viewer` (frente a
    `qimgv-git`). `cosmic-terminal`, a prueba frente a `alacritty`, se
    quitó el 2026-12-28 (§30).
    `playerctl`, para las teclas de reproducción de la config de ejemplo de
    Hyprland. Portapapeles: `copyq`. Máquinas virtuales: `virt-manager`,
    `qemu-desktop`, `libvirt` y `swtpm`, con `dnsmasq` a `true` en su grupo
    (red de las VM). Contenedores: `podman`, `podman-desktop` y
    `podman-compose`; `distrobox` con `distroshelf`. Rust: `rustup` (2027-01-01), que
    sustituye al paquete `rust`; el módulo `86-rustup.sh` del primer arranque ejecuta
    `rustup default stable` como el usuario. Para los salvapantallas (2027-01-01):
    `figlet`, `cmatrix`, `asciiquarium` (`foot`, `python-pygame` y `tty-clock`, quitados el 2027-01-02),
    `cargo-hack`, `labwc` y `wtype`. Además, `gaming_packages` a `true`.
  - **Grupo *Hyprland ecosystem*** (2026-12-27, decisión del usuario): segunda
    excepción a replicar Calamares, con las utilidades del ecosistema. A
    `true`: `xdg-desktop-portal-hyprland`,
    `hyprsunset`; a `false`: `hypridle`, `hyprpicker`,
    `hyprpm` y, desde el 2026-12-28, `hyprlauncher` y
    `hyprpaper` (§29), y desde el 2026-12-30, `hyprpolkitagent` (§17), `hyprshutdown` y `hyprpwcenter` (§29), y desde el 2026-12-31, `hyprshot` (§29) y `hyprlock` (§37). Por ahora solo se instalan: falta decidir su arranque, configuración y atajos (fases.md).
  - **`gaming_packages`** (2026-11-23, decisión del usuario; sustituye al
    grupo *Gaming* del mismo día, que listaba las librerías de
    `cachyos-gaming-meta`): una sola opción que reproduce el botón *Install
    gaming packages* de `cachyos-hello` (`v0.28.1`, `efd4670`,
    `src/actions.rs:366-394` y `447-455`). Hello no da opciones ni mira
    `[multilib]`: hace `pacman -S` de los que falten de
    `cachyos-gaming-meta` (1:1.0.0-9: Wine, Proton, umu, winetricks,
    protontricks, librerías de 64 y 32 bits, `ttf-liberation`,
    `vulkan-tools`) y `cachyos-gaming-applications` (1.0.0-4: Steam,
    Lutris, Heroic, Faugus, gamescope, MangoHud, GOverlay, `wqy-zenhei`,
    `xorg-fonts-misc`), sin activar servicios ni tocar configuración. El
    instalador los mete en el **`pacstrap` único** con `--assume-installed
    vulkan-driver --assume-installed lib32-vulkan-driver` (también en la
    validación previa): Hello corre con los drivers de `chwd` ya puestos, y
    aquí `chwd` va después; sin esas opciones, pacman cumpliría esas
    dependencias de Steam y umu con `nvidia-390xx-utils` (y arrastraría
    `xorg-server`, `egl-wayland`…). Simulado contra los repos el
    2026-11-23 con nuestra lista y el perfil `amd` de `chwd 1.25.0`: con
    las opciones, `pacstrap` + `chwd` dejan exactamente los mismos paquetes
    que sistema + `chwd` + Hello (antes se probó a instalarlos tras `chwd`,
    con el mismo resultado pero un segundo pacman). Tras `chwd`, `pacman
    -Dk` comprueba que esas dependencias quedaron cumplidas; si no (un
    perfil sin Vulkan), solo avisa. Las dependencias de gaming no añaden
    ninguna unidad de las que el instalador activa (§9), así que entrar en
    la lista resuelta no cambia los servicios: como Hello, no activan nada.
    Donde pacman haría elegir, `--noconfirm` toma la opción por defecto,
    la de pulsar Intro en Hello: con nuestra lista, solo `ttf-font-nerd`
    (de `goverlay`), que sale `otf-atkinsonhyperlegiblemono-nerd` (con
    `ttf-meslo-nerd` instalado, como en Calamares, no preguntaría; desde
    el 2026-12-28 lo cumplen las fuentes de `extra_packages`, §30);
    `xdg-desktop-portal-impl` (de Lutris) lo cumple
    `xdg-desktop-portal-gtk`, que entra en la misma operación. Requiere
    `[multilib]` (activo, como en Calamares). Por defecto, `false`; en
    nuestro `settings.jsonc`, `true` desde el 2026-12-27.
  - **Grupo *Snapper*** (2026-11-23, decisión del usuario): primera
    excepción, por ser paquete del sistema:
    `cachyos-snapper-support` (1.0.2-1) a `true`. Depende de `snapper` y
    `snap-pac` (instantáneas antes y después de cada operación de pacman) y
    choca con `timeshift`. Su `post_install` activa `snapper-cleanup.timer`
    y crea la config `root` de `/` con la plantilla
    `/etc/snapper/config-templates/cachyos-root` (sin instantáneas
    periódicas: `TIMELINE_CREATE="no"`); dentro del `pacstrap` usa
    `--no-dbus`. Con él, el instalador hace al final la instantánea de
    instalación de Calamares y NCI (`btrfs-installation-snapshot`;
    `gucc/src/btrfs.cpp:123-142`): `snapper --no-dbus -c root create
    --print-number --description 'Fresh CachyOS Installation' --userdata
    'important=yes'`, y guarda el número en
    `/etc/cachyos/installation-snapshot`. Desviación de orden: va tras crear
    el enlace de `/etc/resolv.conf` (paso 11), con `arch-chroot -r`
    (arch-install-scripts ≥ 32: no monta encima el `resolv.conf` del live),
    para que la instantánea lo incluya. Snapper y no Timeshift: Timeshift
    restaura renombrando subvolúmenes, y la raíz se monta como subvolumen
    por defecto, guardado por ID (§4), así que tras restaurar arrancaría el
    `@` antiguo; `snapper rollback` cambia el subvolumen por defecto, que
    es para lo que está pensado el layout. `.snapshots` queda anidado en
    `@` (lo crea `create-config`), como en Calamares y NCI, que tampoco
    tienen subvolumen `@snapshots`; la validación del rollback la hace el
    usuario.
  - Con Firefox activo, la instalación por defecto instala `firefox` y
    `firefox-i18n-es-es`, como Calamares (grupo preseleccionado no crítico).
    Comentarlo es una desviación.
  - Dependencias de lo fijo: sin `cachyos-fish-config` se instala `fish`
    suelto (shell del usuario). Como
    Calamares mira lo instalado, el script usa la lista resuelta por
    `pacman -Sp` (con dependencias): el hook `plymouth` y `plymouthd.conf`
    solo si se instala `plymouth` (aunque llegue como dependencia de un
    tema), y `Theme=` solo si se instala el paquete del tema. Los servicios
    (incluido `cups.service`) se activan solo si su unidad está instalada; la
    copia de conexiones de NetworkManager, solo si está NetworkManager.
- La sección de claves futuras va antes de la última sección para que el
  objeto lo cierre una clave activa sin coma: descomentar una clave no
  obliga a tocar comas.
- `build.sh` copia `settings.jsonc` tal cual, con comentarios, a
  `/etc/pixmatic/settings.jsonc` (600), para que al editarlo en el live se
  vean las descripciones (2026-11-16; antes generaba un `settings.json` sin
  comentarios). `pixmatic-install` quita las líneas `//` al leerlo y lo lee
  con `jq`; `build.sh` lo valida igual para no generar una ISO con un fichero
  roto. Las claves sin valor por defecto son obligatorias.
- **Shell fija: fish** (2026-11-16).

## 9. Primera versión del instalador (2026-11-16)

> Desde el 2026-12-22 (§12) ya no hay LUKS2 con contraseña vacía, línea de
> `crypttab`, borrado del disco, particionado ni limpieza de entradas por
> PARTUUID; la entrada UEFI va detrás de rEFInd. Lo de abajo queda como
> historia de esas partes.

`archiso/airootfs/usr/local/bin/pixmatic-install`: un solo script bash que
sigue el orden de §5. Lo que concreta o cambia respecto a lo anterior:

- **Alcance**: sin escritorio, con `[chaotic-aur]` y sin `[omarchy]`,
  ejecución manual (desde el 2026-11-17 se lanza desde el menú del live,
  §10). Configuración desde `settings.jsonc` (§8).
  **Sin preguntas** (2026-11-17): no pide confirmación antes de borrar el
  disco y `user_pass`/`root_pass` (obligatorias) se usan tal cual, aunque
  sean `CHANGEME` o vacías (antes se preguntaba la del usuario y root
  reutilizaba la suya, como `doReusePassword` de Calamares). Copia su log a `/var/log/pixmatic-install.log` del target
  (resto deliberado mientras se depura).
- **LUKS2 con contraseña vacía**: `luksFormat` con un keyfile de 0 bytes
  (probado con cryptsetup 2.8.8: formatea y abre). Para que el initramfs la
  pruebe sin preguntar hace falta `try-empty-password=yes`, y
  **`systemd-gpt-auto-generator` no lee `rd.luks.options=`** (systemd `v262`,
  `src/gpt-auto-generator/gpt-auto-generator.c:79-139`: sus opciones son solo
  `read-only` y `tpm2-*`). Se usa una línea de `/etc/crypttab`,
  `root /dev/gpt-auto-root-luks none try-empty-password=yes,x-initrd.attach`
  (mkinitcpio 42 avisa de que `crypttab.initramfs` está obsoleto; su
  `sd-encrypt` copia al initramfs las líneas con `x-initrd.attach`; cambio del
  2026-11-17 tras la prueba en VM). Se escribe antes del `pacstrap` y el
  `/etc/crypttab` del paquete `filesystem` queda como `.pacnew`, que luego lo
  sustituye con la línea al final (mismo initramfs, generado una vez). Genera la misma
  unidad `systemd-cryptsetup@root.service`, y como gpt-auto escribe la suya en
  el directorio *late* de los generadores, prevalece la de `crypttab`. Sin
  UUID, y la Fase 5 añadirá ahí `tpm2-device=auto`. Responde a la pregunta
  abierta de la Fase 5.
- **Plymouth no lee drop-ins** (`plymouthd` 26 solo busca
  `/etc/plymouth/plymouthd.conf` y `plymouthd.defaults`): el drop-in de §3 no
  es posible. Se escribe `/etc/plymouth/plymouthd.conf` (`Theme=` +
  `UseSimpledrm=1`) **antes del `pacstrap`**, para que el initramfs salga con
  el tema a la primera; pacman deja el del paquete (solo comentarios, en
  `backup`) como `.pacnew`, que se borra. Tema `cachyos-bootanimation`, o
  `cachyos` si `chwd --check amd` (como `plymouthcfg`).
- **`HOOKS`** en `/etc/mkinitcpio.conf.d/90-pixmatic.conf` (orden de §3).
- **`noatime` en cada montaje**: es una opción del VFS por punto de montaje,
  no del btrfs entero, así que las unidades `.mount` llevan
  `Options=subvol=@x,noatime,compress=zstd:1` (como cada línea del `fstab` de
  Calamares). La raíz recibe lo mismo por `rootflags=`.
- **`/etc/kernel/cmdline`**: `rw rootflags=noatime,compress=zstd:1
  zswap.enabled=0` (desde el 2026-11-22, también `nowatchdog quiet` y
  `splash` si se instala `plymouth`, ver la entrada de UKI más abajo).
- **`/` monta con `nodev`** (visto en la VM, 2026-11-17) sin pedirlo: lo
  pone `systemd-gpt-auto-generator` (la cadena está en su binario, no en su
  manual; sin confirmar en el código). Solo impide usar nodos de dispositivo
  guardados en la raíz; `/dev` es devtmpfs aparte. Se acepta como
  comportamiento de gpt-auto.
- **Arranque directo con UKI, sin gestor de arranque** (2026-11-22;
  desviación deliberada de los dos oficiales, que usan systemd-boot con
  `systemd-boot-manager`). Sustituye a la entrada siguiente.
  - Se quita `systemd-boot-manager` del `pacstrap` y no se ejecuta `bootctl
    install`: en la ESP no quedan `loader/` ni `EFI/systemd/`.
  - Antes del `pacstrap` se escribe `/etc/mkinitcpio.d/linux-cachyos.preset`
    (sin dueño; el hook de mkinitcpio solo lo crea desde
    `/usr/share/mkinitcpio/hook.preset` si no existe): la plantilla de
    mkinitcpio 42 (`PRESETS=('default')`, sin fallback, la misma que reciben
    los oficiales) con `default_uki` en lugar de `default_image`: hoy
    `"/boot/EFI/BOOT/BOOTX64.EFI"` (ver abajo; hasta el 2026-12-14,
    `"/boot/EFI/Linux/cachyos-linux-cachyos.efi"`). mkinitcpio monta la UKI (systemd-stub de `systemd`,
    `objcopy` de `binutils`, que llega por `base-devel`) con el microcódigo
    (hook `microcode`) y la cmdline de `/etc/kernel/cmdline`. `ALL_kver` sigue
    en `/boot/vmlinuz-linux-cachyos`: mkinitcpio lee de ahí la versión, así
    que el hook sigue copiando el `vmlinuz` a la ESP aunque no se use.
  - `/etc/kernel/cmdline` pasa a ser la cmdline completa: lo de antes más
    los parámetros de Calamares (`bootloader.conf`: `quiet nowatchdog`;
    `splash` con plymouth), una sola vez.
  - (**Entrada UEFI eliminada el 2026-12-25, §15**: el instalador ya no toca
    la NVRAM.) Tras `chwd`, `pixmatic_boot_entry` (de
    `/usr/local/lib/pixmatic/boot.sh`, compartida con `pixmatic-rescue`, §11):
    `efibootmgr --create --disk <disco> --part 1 --label
    'CachyOS Prueba' --loader '\EFI\BOOT\BOOTX64.EFI'`, sin argumentos
    (sin Secure Boot, systemd-stub usaría los argumentos de la entrada en
    lugar de la cmdline de la UKI); `--create` la pone la primera en
    `BootOrder`. Si ya hay una activa con esa etiqueta que apunta a la
    misma ESP (PARTUUID) y a la misma UKI, se conserva tal cual (caso del
    rescate); las demás con esa etiqueta se borran, apunten donde apunten,
    porque tiene que ser única (ver abajo).
  - **Limpieza de entradas del sistema sobrescrito** (2026-12-14): una
    entrada UEFI identifica la ESP por el GUID de su partición
    (`HD(<n.º>,GPT,<PARTUUID>,…)`), no por el número de disco, así que el
    orden de enumeración de los discos no le afecta; reinstalar crea
    particiones con GUID nuevos. Antes de borrar el disco, el instalador
    guarda los PARTUUID de sus particiones y, nada más reparticionar,
    borra las entradas que apuntan a ellos, se llamen como se llamen
    (también las que crea el firmware, con ruta física `PciRoot(…)/…/HD(…)`).
    Se hace ahí y no al final porque, si la instalación falla, ya no habría
    forma de reconocerlas. No se tocan las entradas de otros discos.
  - Lo que se pierde: el menú (elegir kernel o editar la cmdline al
    arrancar; queda el menú de arranque del firmware) y el *random seed* de
    systemd-boot. Si el firmware pierde sus entradas (reset de la CMOS,
    actualización de BIOS), el disco sigue arrancando por la ruta por defecto
    (ver abajo) y la entrada se recrea desde el live (*Regenerar arranque*,
    §11). No hay UKI de reserva (fallback): si una UKI nueva no arranca, se
    regenera o se arregla desde el live (§11). Se prefirió eso a tocar el
    sistema instalado.
  - Un kernel instalado más adelante tendría el preset de la plantilla
    (initramfs, no UKI) y ninguna entrada UEFI: habría que añadir su preset
    y su entrada a mano. Secure Boot (firmar la UKI) queda para la Fase 5.
  - Sin probar en VM todavía (el usuario). La VM necesita NVRAM persistente
    (OVMF con *vars*) para conservar la entrada.
  - **UKI en la ruta por defecto `EFI/BOOT/BOOTX64.EFI`** (2026-12-14, tras
    la primera instalación en nativo, MSI MAG Z890 TOMAHAWK WIFI). La
    entrada UEFI que creó el instalador (correcta: mismo GUID, inicio y
    tamaño que la ESP) desapareció en el primer reinicio y el equipo arrancó
    el siguiente cargador; la misma entrada, creada después desde el sistema
    del equipo, arranca la UKI sin problema y se conserva. Causa no
    aclarada. Los oficiales no dependen solo de la NVRAM: `bootctl install`
    deja también `EFI/BOOT/BOOTX64.EFI`, y el firmware arranca esa ruta (y
    crea él mismo una entrada «UEFI OS» para ella) aunque pierda las
    suyas. Por eso la UKI se genera directamente ahí (un solo fichero, sin
    copias: mkinitcpio la regenera en la misma ruta con cada actualización
    que dispara su hook, `chwd` o el rescate) y se sigue creando la entrada.
    Contrapartidas: en esa ruta solo cabe un kernel (hoy solo hay
    `linux-cachyos`) y la ESP queda para este sistema (otro que instalara su
    cargador ahí la sobrescribiría; aquí la ESP es propia).
  - **Etiqueta de la entrada `CachyOS Prueba`** (2026-12-14, provisional,
    para las pruebas): en el equipo de pruebas, el gestor de arranque de su
    sistema (Limine) tiene una entrada permanente que arranca la entrada
    UEFI **por su nombre** (`protocol: efi_boot_entry`, `entry: CachyOS
    Prueba`), así que sirve para todas las instalaciones de prueba sin
    depender de UUID, que cambian en cada una. Limine
    (`common/protos/efi_boot_entry.c`, rama `trunk`) solo recorre las
    entradas de `BootOrder`, en su orden; compara el nombre completo sin
    distinguir mayúsculas (ASCII); no mira si la entrada está activa; con
    varias, arranca la primera; con ninguna, se detiene con «Failed to find
    boot entry». Al encontrarla fija `BootNext` y reinicia. Por eso el
    instalador deja una sola entrada con esa etiqueta (comparada sin
    mayúsculas) y siempre dentro de `BootOrder`.
- **Entradas de systemd-boot escritas por el instalador** (2026-11-17, tras
  la prueba en VM; **sustituida** el 2026-11-22 por el arranque con UKI). Se auditó `sdboot-manage` de PKGBUILDS `master`
  (`systemd-boot-manager` **24**, que usa `/etc/kernel/cmdline` +
  `LINUX_OPTIONS` y no añade `root=`, `sdboot-manage:298-307`), pero el repo
  `cachyos` sirve la **21** (2026-11-17), que no lee `/etc/kernel/cmdline` y
  construye `root=UUID=… rw rootflags=subvol=/@ cryptdevice=UUID=…:root` +
  `LINUX_OPTIONS` a partir de `findmnt /`. Efecto observado en la VM: `/` sin
  `noatime`, **btrfs sin compresión** (`compress` es de todo el sistema de
  ficheros y lo fija el montaje de `/`), sin `zswap.enabled=0`, y
  `subvol=/@` fijo, que anula `snapper rollback`. Los sistemas de Calamares
  tienen hoy el mismo problema (su `/etc/kernel/cmdline` también se ignora).
  Solución: el instalador escribe una entrada por `/boot/vmlinuz-*` como lo
  hace la 24 (`title`, `options` = `/etc/kernel/cmdline` + `LINUX_OPTIONS` de
  `/etc/sdboot-manage.conf`, `linux`, `initrd`) y deja
  `/etc/sdboot-manage.conf.d/90-pixmatic.conf` con `OVERWRITE_EXISTING="no"`
  para que el hook de `systemd-boot-manager` (al actualizar el kernel) no la
  sobrescriba; las rutas no cambian. Un kernel instalado después tendría
  entrada al estilo de la 21. **Quitar el apaño cuando el repo sirva la 24**
  (vigilar `pacman -Si systemd-boot-manager`).
- **ufw según su casilla** (2026-11-22; antes, clave `firewall`, a
  `false` desde el 2026-11-16): si `ufw` está instalado se activa, como en
  Calamares; en el sistema mínimo está a `false` y no se instala. Al
  activarlo: `systemctl enable ufw` + `ENABLED=yes` en
  `/etc/ufw/ufw.conf` (las políticas por defecto del paquete ya son *deny
  incoming* / *allow outgoing*), en vez de `ufw enable` en el chroot, que
  cargaría las reglas en el kernel del live y cortaría el SSH (hallazgo 8 de
  Calamares).
- **Conexiones de NetworkManager del live** copiadas al sistema instalado
  sin pisar las existentes y con `permissions=user:liveuser:;` cambiado al
  usuario, como Calamares (Cal §22). Solo con NetworkManager instalado
  (desde el 2026-11-22 no lo está: §8, red sin NetworkManager).
- **`[chaotic-aur]`** como en §6: claves `--recv-keys` + `--lsign-key` en el
  live; al final del `pacman.conf`; el `pacstrap` usa los servidores del
  `chaotic-mirrorlist` del paquete (20260428-1) en su orden, `geo-mirror`
  y `cdn-mirror` (`https://<x>.chaotic.cx/$repo/$arch`; antes solo
  `cdn-mirror`, que el 2026-11-17 dio 503 continuos y tumbó la instalación
  en la VM), y el sistema instalado `Include = /etc/pacman.d/chaotic-mirrorlist`; `chaotic-keyring` y
  `chaotic-mirrorlist` en el `pacstrap`.
- Se replica de Calamares: paquetes (sus listas sin `-lts`, con `os-prober`,
  `firefox-i18n-es-es` y el resto de grupos preseleccionados; + `snapper` de
  NCI), `/root` 0750, grupo `nopasswdlogin`,
  `vconsole.conf` y `00-keyboard.conf`, bloque de `locale.gen` con `en_US`,
  `locale.conf`, `hosts`, `sudoers.d/10-installer`, `loader.conf`, servicios.
- Se omite (NCI, o sin efecto): `/etc/timezone`, `/etc/default/{keyboard,locale}`,
  semillas de `random-seed` (las crea systemd), copia de `resolv.conf`.
- **Liberar el disco antes de borrarlo, a la fuerza** (2026-11-26, decisión
  del usuario, para no esperar): `umount -R -l` de `/mnt` (con los montajes
  de `arch-chroot`); `umount -f -l` de todos los puntos de montaje del disco,
  sus particiones y lo que haya encima (`lsblk -o MOUNTPOINTS`); `swapoff`
  de sus swaps; `dmsetup remove --force` de sus dispositivos `crypt` y `lvm`
  (de arriba abajo), y `cryptsetup close root` por si quedó suelto. Con
  `-l` el montaje se desengancha al momento aunque esté ocupado (el sistema
  de ficheros se cierra cuando lo suelte el último proceso); `--force` cambia
  la tabla del dispositivo por una que hace fallar toda su E/S y lo retira.
  Cubre restos de una ejecución fallida, el rescate del menú (§11) o un
  montaje manual. Antes solo se hacía `umount -R /mnt` y `cryptsetup close
  root`. RAID por software (md) no se contempla.
- Borrado del disco: `wipefs` + borrado + `sgdisk --zap-all`. Hasta el
  2026-11-26 el borrado era `blkdiscard` (si el disco lo admite), sin borrado
  seguro (decisión del usuario, 2026-11-16). **Desde el 2026-11-26** (decisión
  del usuario), en NVMe hay dos fases independientes (la segunda se hace
  sea cual sea el resultado de la primera), con nvme-cli 3.2 y sin
  comprobaciones previas:
  1. **Sanitize con borrado criptográfico sobre la controladora**
     (`nvme sanitize /dev/nvmeX --sanact=start-crypto-erase --ause`; la
     controladora sale de `/sys/block/nvmeXnY/device`). Borra todo el
     subsistema NVM, cachés y bloques no asignados incluidos, y deja los
     bloques desasignados (sin `--no-dealloc`). Si el SSD lo rechaza (p. ej.
     no anuncia crypto erase en `SANICAP`; nvme-cli lo comprueba antes,
     `src/nvme-cmds-sanitize.c:531-535`), aviso y no se prueba ningún otro
     tipo de sanitize. Si lo acepta, se lee el log de sanitize cada segundo
     (`nvme sanitize-log -o json`, campo `sstat.status`, `"(N) texto"`,
     `src/nvme-print-json.c:1020-1068`) hasta que deja de estar en curso
     (2): 1 y 4 = correcto, 3 = fallido. No se usa `--wait` de nvme-cli:
     consulta cada segundo, pero da por bueno el final sin mirar si falló
     (`src/nvme-cmds-sanitize.c:276-370`).
     - `--ause` (*Allow Unrestricted Sanitize Exit*) es imprescindible: un
       sanitize que termina en fallo deja la controladora en modo de fallo,
       que rechaza la E/S hasta otro sanitize correcto (fallarían el format,
       `blkdiscard` y el particionado). Con `--ause`, si falla, se envía
       `--sanact=exit-failure`, que no borra nada: solo sale de ese modo.
  2. **Format NVM del namespace forzando sectores de 4096 B**
     (`nvme format /dev/nvmeXnY --block-size=4096 --force`): borrado
     criptográfico (`--ses=2`, se borra la clave interna del controlador);
     si falla, aviso y borrado de datos de usuario (`--ses=1`; el
     controlador puede hacerlo también criptográfico si cifra siempre); si
     también falla (p. ej. sin formato LBA de 4096 B sin metadatos), aviso y
     `blkdiscard`. El instalador no aborta en ningún caso.
  Detalles:
  - **Por qué 4096 B** (decisión del usuario, 2026-11-26): es el tamaño que
    suele corresponder a cómo trabaja la flash (los SSD lo marcan
    «Relative Performance: Best»; recomendado en la Arch Wiki, *Advanced
    Format*), y cryptsetup elige el tamaño de sector de cifrado de LUKS2
    según el que anuncia el disco: con 4096 B, dm-crypt cifra bloques de
    4 KiB (ocho veces menos bloques que con 512 B). Es una propiedad del
    disco, no del sistema instalado; los oficiales no la tocan (dejan la de
    fábrica, casi siempre 512 B).
  - Excepción de nvme-cli: si el controlador aplica el formato a todos los
    namespaces (`FNA` bit 0), nvme-cli envía el comando a todos e **ignora
    `--block-size`**, aplicando el LBAF 0 (`src/nvme-cmds-sanitize.c:842-905`
    del tag `v3.2`; su man page dice que `--lbaf` «Defaults to 0», cierto
    solo en ese caso: si no, conserva el formato en uso). Pasar la
    controladora en vez del namespace no lo evita (con `FNA` bit 0 hace lo
    mismo; sin él, falla por no saber qué namespace formatear). Por eso el
    instalador muestra en el log el tamaño de sector resultante
    (`blockdev --getss`). Forzar 4096 B en ese caso exigiría calcular el
    `--lbaf` con `nvme id-ns`; no se hace por simplicidad.
  - `--force`: sin la espera de 10 s ni el aviso de namespace ocupado. El
    timeout por defecto de `nvme format` es de 10 min (`:797`). El bucle del
    sanitize no tiene límite de tiempo (un crypto erase tarda segundos).
  - En discos que no son NVMe (SATA, virtio) se mantiene `blkdiscard`: no es
    un ajuste para VM, sino el comportamiento genérico anterior.
  - Disco de destino (Crucial T710, SM2508): no está comprobado si admite el
    sanitize criptográfico, el format criptográfico ni el formato de
    4096 B; el log muestra los avisos de lo que falle y el tamaño de sector
    final. Comprobar antes con `nvme id-ctrl /dev/nvme0 -H | grep -i -E
    'sanicap|crypto|fna'` y `nvme id-ns -H /dev/nvme0n1 | grep 'LBA Format'`.

## 10. Menú del live (2026-11-17)

> Desde el 2026-12-22 (§12) el disco no se elige: es `PIXMATIC_DISK` de
> `/etc/pixmatic/pixmatic.env`, y la confirmación es de formateo, no de
> borrado.

Sustituye al «servicio que lance la instalación al arrancar» de la Fase 4:
la ISO no instala sola, abre un menú y la salvaguarda contra borrados
accidentales es elegir el disco y confirmar el borrado.

- **`pixmatic-menu`** (`archiso/airootfs/usr/local/bin/`, bash + `dialog`,
  paquete añadido al live). Opciones: *Iniciar instalación*, *Editar
  configuración*, *Restablecer PIN del TPM* (§13; antes, *Regenerar
  arranque*) y *Consola en el sistema instalado* (§11), *Modo consola*,
  *Reiniciar equipo* (desde el 2026-12-25), *Apagar equipo*. Esc no sale del menú.
- **Arranque**: `/etc/profile.d/pixmatic-menu.sh` lo ejecuta (con `sudo` si
  no es root) una vez por sesión (`PIXMATIC_MENU_SHOWN`) en el login
  automático de `liveuser` en tty1 (el autologin de upstream, sin tocar) y en
  las sesiones SSH interactivas (`SSH_TTY`, como `root` o `liveuser`; en el
  live ambos usan bash, que lee `/etc/profile`). No en otras consolas ni en
  `ssh host comando`, `scp` o `sftp`. *Modo consola* sale al prompt; en tty1,
  `exit` cierra la sesión y getty vuelve a abrir el menú; a mano, `sudo
  pixmatic-menu`. Un cerrojo (`flock` sobre `/run/pixmatic-install.lock`)
  impide dos instalaciones a la vez desde sesiones distintas. Alternativa
  descartada: un servicio propio en tty1 en lugar de getty (habría que
  reabrir getty para el modo consola).
- **Instalación**: el disco **solo se elige de la lista**: discos
  `TYPE=disk`, escribibles, de tamaño no nulo, sin `zram` y sin el medio de
  arranque (el disco que contiene el sistema de ficheros con el UUID de
  `archisosearchuuid=`, que se encuentra también con `copytoram`, cuando el
  medio ya está desmontado). Cada entrada: ruta, tamaño y modelo. Después,
  confirmación con «Cancelar» por defecto, que muestra el disco (tamaño
  y modelo) y sus particiones (tamaño, sistema de ficheros, etiqueta y tipo
  GPT), y `pixmatic-install <disco>`.
- **`pixmatic-install <disco>`**: único argumento, el disco que pasa el menú;
  la configuración es siempre `/etc/pixmatic/settings.jsonc`. Sin opciones
  (ni `-d` ni otra ruta de configuración). Se quitan de `settings.jsonc`
  `device` y `on_finish`. El instalador no pregunta nada (§9).
- **Al terminar bien**, reinicia solo (el usuario, 2027-01-02; antes, un menú).
  Los `WARNING` no cuentan como fallo: quedan en el log, también en el sistema
  instalado. **Si falla**: el error queda en pantalla (y en
  `/var/log/pixmatic-install.log`), se indica la ruta del log y se espera a
  Intro; después, un menú: consola del live, volver al menú del instalador,
  reiniciar o apagar. Lo montado en `/mnt` se queda, para depurar.
- **Editar configuración**: `nano` sobre `/etc/pixmatic/settings.jsonc`; al
  cerrar se valida como lo lee el instalador (objeto JSON sin las líneas
  `//`) y, si no vale, se ofrece volver a editar o deshacer los cambios.
- Ctrl+C durante la instalación corta `pixmatic-install`, no el menú.
- **Flechas por SSH** (visto en VM, 2026-11-17): con `TERM=xterm*`, `dialog`
  activa el modo «cursor de aplicación» (`smkx`, `\E[?1h`) y espera las
  flechas como `\EOA`; el cliente SSH del usuario lo ignora y envía `\E[A`,
  que `dialog` toma como Esc (el menú se redibuja sin moverse). El menú lanza
  `dialog` con `TERM=xterm-noapp` (terminfo de ncurses: no activa ese modo y
  espera `\E[A`, 8 colores) cuando `TERM` empieza por `xterm`; en tty1
  (`linux`) no cambia. Comprobado en el live enviando ambas secuencias.
- Textos del menú en español; los del instalador siguen en inglés.

## 11. Rescate desde el live (2026-11-22)

> Desde el 2026-12-22 (§12) el rescate usa el disco de `PIXMATIC_DISK` (sin `list`)
> y desbloquea con TPM2 + PIN, FIDO2 o clave de recuperación. Desde el
> 2026-12-22 (§13) ya no hay `boot` (*Regenerar arranque*): lo sustituye
> `tpm` (*Restablecer PIN del TPM*).

Con el arranque directo con UKI (§9) no hay menú ni UKI de reserva en el
sistema instalado. En lugar de añadirlos, la ISO hace de medio de rescate.

- **`pixmatic-rescue`** (`archiso/airootfs/usr/local/bin/`), con tres
  órdenes: `list` (discos con ESP y raíz x86-64 por tipo GPT, en el formato
  de la lista de discos del menú), `boot <disco>` y `shell <disco>`.
- **Montaje** (`boot` y `shell`), igual que arranca el sistema: abre la raíz
  LUKS2 como `/dev/mapper/pixmatic-rescue` (distinto del `root` del
  instalador) probando la contraseña vacía y, si no vale, pidiéndola (frase
  o clave de recuperación de la Fase 5); monta su **subvolumen por defecto**
  en `/mnt` (`@`, o el que deje un `snapper rollback`), los subvolúmenes de
  sus unidades `.mount` con `What=/dev/gpt-auto-root` (con sus `Options=`;
  así sigue valiendo si se añaden montajes) y la ESP en `/mnt/boot` con
  `fmask/dmask=0077`. Al terminar, bien o mal, desmonta y cierra solo lo que
  ha abierto. Se niega si `/mnt` está en uso (una instalación fallida deja
  ahí lo montado).
- **`boot`**: comprueba que el preset de `linux-cachyos` tiene
  `default_uki`, ejecuta `mkinitcpio -P` en el chroot y recrea la entrada
  UEFI con `pixmatic_boot_entry` (la ESP por su `PARTN`). La función vive en
  `/usr/local/lib/pixmatic/boot.sh`, que también usa `pixmatic-install`: la
  entrada sale siempre igual: conserva la que ya apunta a la misma ESP y
  UKI y borra las demás con su etiqueta (§9). La UKI se toma del `default_uki` del preset
  del sistema, así que también sirve para instalaciones anteriores al
  2026-12-14 (UKI en `EFI/Linux/`).
- **`shell`**: `arch-chroot /mnt /bin/bash`. Para lo que `boot` no arregla:
  un kernel nuevo que no arranca (downgrade desde la caché de pacman, en
  `@cache`), editar `/etc/kernel/cmdline` o los `HOOKS` y luego
  `mkinitcpio -P`, arreglar `/etc`…
- **Menú**: opciones *Regenerar arranque* y *Consola en el sistema
  instalado* (§10): elegir el disco de la lista de `pixmatic-rescue list`,
  ejecutarlo a pantalla completa y volver al menú (con aviso si falla). Usa
  el mismo cerrojo que la instalación (las dos usan `/mnt`).
- Textos de `pixmatic-rescue` en inglés, como el instalador.
- **Cuelgue al salir de la consola, corregido** (2026-12-26, visto por el usuario):
  `arch-chroot` usa otro espacio de PID, y su bash no puede devolver el terminal al
  menú. `pixmatic-rescue` lo recupera con `set -m`. Las opciones se llaman ahora
  *Consola en CachyOS instalado (chroot)* y *Consola del live (salir del menú)*
  (antes, *Modo consola*), porque se confundían.
- Sin probar en VM todavía (el usuario).

## 12. Disco preparado aparte (2026-12-22)

Decisión del usuario: **el particionado y el volumen LUKS2 se separan de la
instalación**. Sustituye lo que digan §4, §9, §10 y §11 sobre particionar,
borrar el disco, LUKS2 con contraseña vacía, elegir el disco en el menú y
la limpieza de entradas UEFI por PARTUUID, y deja sin objeto la Fase 5 tal
como estaba planteada.

- **Preparación, una sola vez y fuera de este repo**: un script externo
  (proyecto `refind_boot` del usuario, `cachyos-disk-setup.sh`) hace el
  borrado criptográfico del SSD, la GPT (p1 ESP de 1 GiB, tipo `EF00`;
  p2 el resto, tipo `8304` «Linux root (x86-64)», alineada a 1 MiB) y el
  LUKS2 de p2: sector de 4096 B, etiqueta `cachyos-luks`, en la cabecera
  `allow-discards` y sin workqueues de dm-crypt (persistentes), y como
  métodos de desbloqueo **TPM2 + PIN sin PCRs**, llaves **FIDO2**
  (YubiKeys) y **clave de recuperación** (solo se muestra; ninguna frase).
  Ese script se trabaja en su propio proyecto, no aquí.
- **Reinstalar solo formatea**: el instalador no particiona y, de la cabecera
  LUKS, solo borra el PIN del TPM (desde el 2026-12-28, §22). Se conservan los
  PARTUUID (ESP y raíz) y el UUID del LUKS, así que la entrada de rEFInd y la entrada UEFI siguen valiendo entre
  reinstalaciones.
- **Disco de destino** (sustituido por §16: se busca por GUID, sin `.env`):
  `PIXMATIC_DISK` de `pixmatic_autoinstall/.env`,
  una ruta `/dev/disk/by-id/…` del disco entero (nunca `/dev/nvmeXnY`). El
  fichero no se versiona (el repo es público y la ruta lleva el número de
  serie; formato en `.env.example`); `build.sh` lo copia a la ISO como
  `/etc/pixmatic/pixmatic.env`, que el instalador, el rescate y el menú
  leen sin ejecutarlo (`pixmatic_config_disk`). No va en `settings.jsonc`
  para no tener que mantener una copia privada entera de ese fichero. El
  menú ya no ofrece una lista de discos. Destino: Crucial T710 2 TB (desde
  el 2026-12-25; antes, para pruebas, un 970 EVO Plus).
- **Comprobación antes de tocar nada** (`pixmatic_disk_check`, en
  `/usr/local/lib/pixmatic/disk.sh`, compartida por instalador, rescate y
  menú): ruta by-id; `-part1` con el tipo de ESP y `-part2` con el de raíz
  x86-64 (leídos con `blkid -p`, no de la caché de udev); LUKS2 con la
  etiqueta `cachyos-luks`, un token `systemd-tpm2` y el indicador
  `allow-discards`. Si algo falla, se detiene y remite al script de
  preparación.
- **Desbloqueo con intervención del usuario** (`pixmatic_luks_open`), al
  principio, antes de preparar el live y validar paquetes, para que el
  resto vaya desatendido (abrir no escribe nada): `cryptsetup open
  --token-only --token-type systemd-tpm2` (pide el PIN); si falla, lo mismo
  con `systemd-fido2` (PIN y toque; una llave conectada); si falla,
  `cryptsetup open` sin preferencia de token, que pide la frase: la clave
  de recuperación. Cada tipo de token se prueba aparte para que el PIN del
  TPM no se envíe a una YubiKey (gastaría sus intentos). Después se
  comprueba que `/dev/mapper/root` anuncia discard.
- **Discard antes de cada formateo** (pedido por el usuario): `wipefs -a` +
  `blkdiscard -f` de la ESP y luego `mkfs.fat -F32`; `wipefs -a` +
  `blkdiscard -f` de `/dev/mapper/root` (llega al SSD por
  `allow-discards`) y luego `mkfs.btrfs` (que además hace su propio
  discard). Si un discard falla, el instalador se detiene.
- **Sin `/etc/crypttab` propio** (desde 2027-01-01 lo hay, solo para la RAID, §46): la línea con `try-empty-password` solo
  existía por la contraseña vacía. `systemd-gpt-auto-generator` desbloquea
  la raíz con `tpm2-device=auto` (cadena comprobada en su binario, systemd
  262): pide el PIN del TPM2 y, si falla, la frase (clave de
  recuperación). gpt-auto **no** prueba las YubiKeys al arrancar (desde §19 las
  prueba un paso propio):
  `systemd-cryptsetup` trata `fido2-device=` y `tpm2-device=` como
  alternativas, y una línea sin opciones (todos los tokens con un único PIN)
  enviaría el PIN del TPM a las llaves. Las opciones persistentes de la
  cabecera se aplican solas. Pendiente de probar en la primera instalación.
- **Paquetes `tpm2-tss` y `libfido2`** en el `pacstrap` y en el live
  (`packages.add`): systemd, sd-encrypt y los plugins de token de
  cryptsetup los cargan con `dlopen` y no son dependencias de `systemd` ni
  de `cryptsetup`. Sin `tpm2-tss` en el sistema, el initramfs no podría
  usar el TPM2.
- **Arranque** (lo de la entrada UEFI y `BootOrder`, sustituido por §15):
  sigue igual (UKI en `EFI/BOOT/BOOTX64.EFI` y entrada UEFI
  sin argumentos, §9), pero el arranque normal lo hace **rEFInd**,
  independiente de este sistema, con su propia entrada para él (en
  `refind_boot`, por el PARTUUID de la ESP, que no cambia). La entrada UEFI
  de la UKI es la **de emergencia**: `pixmatic_boot_order` la deja **justo
  detrás de la entrada `rEFInd`** de `BootOrder` (etiqueta comparada sin
  mayúsculas); si no hay ninguna, la pone la primera para que el equipo
  arranque, y avisa. Vale también al conservar una entrada existente
  (reinstalación o rescate). La etiqueta sigue siendo `CachyOS Prueba`
  (provisional, decisión del usuario). Con `scanfor manual,firmware`,
  rEFInd la mostraría como entrada de firmware duplicada si no la oculta
  con `dont_scan_firmware`; eso lo lleva el proyecto `refind_boot`, no este
  repo.
  Se elimina `pixmatic_boot_remove_partuuids` (las particiones ya no
  cambian). Riesgo por comprobar: si rEFInd pasara argumentos a la UKI,
  systemd-stub (sin Secure Boot) sustituiría con ellos la cmdline
  embebida; verificar `/proc/cmdline` arrancando desde rEFInd.
- **Rescate** (§11): `pixmatic-rescue boot|shell` (desde §13, `tpm|shell`) sin disco (el de
  `PIXMATIC_DISK`), con la misma comprobación y el mismo desbloqueo; se quita
  `pixmatic-rescue list`. El menú ejecuta el rescate sin elegir disco.
- **Menú** (§10): *Iniciar instalación* comprueba el disco, muestra su
  ruta by-id, el dispositivo real, tamaño, modelo y particiones, y pide
  **una confirmación** («Formatear e instalar», «Cancelar» por defecto)
  antes de `pixmatic-install` (sin argumentos).
- Se eliminan del instalador el borrado seguro NVMe (sanitize + format,
  §9), `sgdisk`, `luksFormat` y el keyfile vacío. `nvme-cli` y `gptfdisk`
  se quedan en el live por si el script de preparación se ejecuta desde él.

## 13. Restablecer el PIN del TPM desde el live (2026-12-22)

> **Obsoleta desde el 2026-12-26**: se han quitado la opción del menú y
> `pixmatic-rescue tpm`. El PIN se pone y se cambia con `setup-pin`, en CachyOS ya
> arrancado (§20).

Decisión del usuario: la opción *Regenerar arranque* del menú (§11), ya
obsoleta (el arranque normal lo hace rEFInd y reinstalar conserva o recrea
la entrada UEFI, §12), se sustituye por **volver a inscribir el TPM2**
cuando el PIN deja de abrir el LUKS2.

- **Motivo**: el slot TPM2 guarda un secreto aleatorio sellado con la clave
  raíz de almacenamiento del TPM. Un *TPM clear* (desde la BIOS o el
  sistema, algunas actualizaciones de firmware de Intel PTT, pasar de PTT a
  TPM discreto o cambiar de placa) cambia la semilla de esa clave: el slot
  queda inservible **para siempre**, aunque su token siga en la cabecera.
  Al arrancar, gpt-auto solo prueba el TPM2 y luego pide la frase (§12),
  así que hasta volver a inscribirlo solo arranca con la clave de
  recuperación. No confundir con el bloqueo por PIN erróneo
  (*dictionary attack lockout*), que es temporal.
- **`pixmatic-rescue tpm`** (sustituye a `boot`; se elimina
  `regenerate_boot` y `pixmatic-rescue` deja de cargar `boot.sh`, que solo
  usa ya `pixmatic-install`): comprueba el disco de `PIXMATIC_DISK` **sin
  exigir token TPM2** (desde §19 no se exige nunca; para
  que sirva aunque ya no quede ninguno), que haya un token
  `systemd-fido2` y que el TPM2 se pueda usar (`systemd-analyze
  has-tpm2`); muestra los slots y ejecuta, en una sola orden:

  ```
  systemd-cryptenroll --unlock-fido2-device=auto \
      --tpm2-device=auto --tpm2-with-pin=yes --tpm2-pcrs= \
      --tpm2-public-key= --tpm2-pcrlock= \
      --wipe-slot=tpm2 <partición LUKS2>
  ```

  Desbloquea con **una** llave FIDO2 conectada (PIN y toque), pide el PIN
  nuevo dos veces e inscribe el TPM2; **solo si lo consigue** borra los
  slots TPM2 anteriores, nunca el nuevo (`systemd-cryptenroll(1)`,
  `--wipe-slot=`). Si algo falla, la cabecera queda como estaba. Después
  comprueba el slot nuevo (`cryptsetup open --test-passphrase --token-only
  --token-type systemd-tpm2`, pide el PIN nuevo) y vuelve a listar los
  slots. No abre ni monta nada.
- **Mismos parámetros que el script de preparación** (TPM2 + PIN sin
  PCRs). `--tpm2-public-key=` y `--tpm2-pcrlock=` vacíos son una
  precaución propia: si el live tuviera `tpm2-pcr-public-key.pem` o
  `pcrlock.json`, `systemd-cryptenroll` ataría el slot a esa política sin
  pedirlo.
- **Solo con llave FIDO2**, como pidió el usuario: la clave de
  recuperación no se ofrece para esto (con ella sí se arranca y se puede
  hacer a mano).
- **Menú**: *Restablecer PIN del TPM* (en lugar de *Regenerar
  arranque*), con una confirmación («Restablecer», «Cancelar» por
  defecto) que avisa de que el PIN actual dejará de valer; usa el mismo
  cerrojo que la instalación y el rescate.
- Sin probar todavía (el usuario).

## 14. Instalador en una partición interna (2026-12-25)

- **Qué**: `build.sh -d` (o `write-partition.sh` con una ISO ya hecha)
  escribe el instalador en una partición de un disco interno. La reserva y
  la arranca el proyecto `refind_boot`: DISK_B p2, 2 GiB, tipo 8300,
  PARTUUID fijo, con entrada propia en `refind.conf`. Aquí no se crean
  particiones ni ESP, ni se tocan la GPT, la NVRAM o rEFInd. Una sola copia:
  en DISK_A esa partición es la ESP de rEFInd.
- **Solo la partición 1 de la ISO, no la ISO entera**: con la ISO completa
  quedaría una GPT anidada en la partición, que el firmware podría
  interpretar. `mkarchiso` usa `-partition_offset 16`, así que la partición
  1 es un iso9660 autónomo; extraída de una ISO real, no tiene tabla de
  particiones ni El Torito, conserva el UUID (`archisosearchuuid` sigue
  valiendo) y su árbol es idéntico. La ESP de la ISO sobra: el iso9660 lleva
  también `EFI/BOOT/BOOTx64.EFI`, `loader/`, kernel e initramfs.
- **Arranque**: rEFInd (driver iso9660) → `/EFI/BOOT/BOOTx64.EFI`
  (systemd-boot) → kernel. rEFInd busca por PARTUUID, que está en la GPT del
  disco y no cambia al volcar; el UUID del iso9660 sí cambia con cada build.
- **Salvaguardas**: el destino solo se admite por PARTUUID
  (fijo en `write-partition.sh`, §16), comprobado contra la GPT; tiene que
  ser de tipo 8300, no estar en uso y estar vacío o contener ya un iso9660.
  Después de `blkdiscard` y `dd`, se compara con la ISO. Sin confirmación desde el
  2026-12-26 (decisión del usuario): desaparece `-y`.
- **Sin cifrar**: lo que lleve `settings.jsonc` (contraseñas) queda legible
  para cualquier sistema que arranque en el equipo. Resolverlo antes de
  usar contraseñas reales.
- Volcado probado en el equipo (2026-12-25, `build.sh -P cli -d -y`):
  contenido idéntico a la ISO, GPT y NVRAM sin cambios. Arranque
  desde rEFInd confirmado por el usuario: systemd-boot lee el kernel con el
  driver iso9660 de rEFInd.

## 15. El instalador no toca la NVRAM (2026-12-25)

Decisión del usuario: las entradas UEFI y `BootOrder` quedan delegadas en el
proyecto `refind_boot`. Sustituye lo que digan §5, §9 y §12 sobre crear,
conservar u ordenar la entrada UEFI.

- El instalador solo deja la UKI en `EFI/BOOT/BOOTX64.EFI` de la ESP y
  comprueba que existe. rEFInd la carga por el PARTUUID de la ESP, que no
  cambia al reinstalar.
- Se eliminan `/usr/local/lib/pixmatic/boot.sh` (`pixmatic_boot_entry`,
  `pixmatic_boot_order`) y la etiqueta `CachyOS Prueba`. `efibootmgr` sigue en
  el sistema instalado porque lo ponen los oficiales; el instalador no lo
  ejecuta.
- Desviación: los oficiales sí crean su entrada (`bootctl install`). Sin
  rEFInd ni entrada UEFI, queda la ruta por defecto, si el firmware la ofrece.
- **Intentos del PIN del TPM2**: se mantienen los que da `cryptsetup` por
  defecto (`--tries`, 3), por decisión del usuario.

## 16. Disco por el GUID de su GPT, sin `.env` (2026-12-25)

Decisión del usuario. Sustituye lo que digan §10-§14 sobre `PIXMATIC_DISK`,
`PIXMATIC_INSTALLER_PART`, `.env` y `/etc/pixmatic/pixmatic.env`.

- El script de preparación (`cachyos-disk-setup.sh`) fija el GUID de la GPT,
  así que identifica el disco sin su modelo ni su número de serie, que eran
  el motivo de tener un fichero fuera del repo público. Un GUID aleatorio no
  dice nada del equipo.
- Va como constante en `/usr/local/lib/pixmatic/disk.sh`
  (`pixmatic_disk_guid`). `pixmatic_find_disk` lo busca en todos los discos
  con `blkid -p` y devuelve su dispositivo; si no hay ninguno o hay varios
  (un disco clonado), se detiene. La comprobación del disco preparado (§12) no
  cambia.
- La partición del instalador (§14), igual: su PARTUUID, que fija
  `raid-setup.sh`, es una constante de `write-partition.sh`.
- Si se cambian esos identificadores en `refind_boot`, hay que cambiarlos aquí.

## 17. Autenticación sin contraseña, con las credenciales del LUKS2 (2026-12-25)

Decisión del usuario. **Implementado; probado el paquete con el TPM y las llaves
reales, pero no una instalación completa** (Fase 5b). Ni el usuario ni
root tienen contraseña: `sudo`, polkit, hyprlock y el login de consola piden
el PIN del TPM y, si falla, una llave FIDO2. Son las mismas credenciales que
abren el disco (§12): no hay un segundo registro.

- **Comprobación contra la cabecera LUKS2**: una credencial vale si abre su
  token (`systemd-tpm2` o `systemd-fido2`) con `crypt_activate_by_token_pin()`
  de libcryptsetup sin nombre de volumen, es decir, sin activar nada; lo mismo
  que `cryptsetup open --test-passphrase --token-only` en `pixmatic-rescue`.
  La cabecera es la del volumen `root` ya abierto (`crypt_init_by_name`), no
  un dispositivo buscado por etiqueta.
- **Servicio root activado por socket**: es el único que accede al TPM, a las
  llaves y a la cabecera. Así no hay binarios setuid (hyprlock corre como el
  usuario) ni hay que abrir dispositivos en el sandbox de
  `polkit-agent-helper@.service`. Solo atiende a root y al usuario configurado
  (`SO_PEERCRED`), y solo autentica a ese usuario.
- **Módulo PAM propio**, no `pam_exec`: hacen falta dos preguntas separadas.
  El PIN del TPM **nunca** se envía a una llave (gastaría sus intentos; §12).
  Intro en blanco pasa a la llave sin gastar un intento del TPM. hyprlock no
  muestra los mensajes informativos de PAM, así que el aviso de tocar la
  llave va en el texto de la pregunta.
- **Métodos por servicio**, como argumento del módulo. Se empieza por la
  opción cómoda: PIN o llave en todos. La estricta (llave obligatoria en
  `sudo` y polkit, frente a malware que capture el PIN) sería solo un cambio
  en PAM.
- **Solo tokens con PIN**: un token inscrito sin PIN se abre con cualquier
  texto, así que se ignoran los que no lo exijan (y, en las llaves, el toque).
- **Límite de intentos en el servicio**: los fallos del PIN cuentan para el
  bloqueo global del TPM, compartido con el arranque, y acertar no los borra.
  Desde el 2026-12-30 (0.1.6, el usuario), el servicio prueba el PIN hasta que el TPM
  llegue a su límite; antes paraba a la mitad y tras 5 fallos seguidos. 3 fallos
  seguidos de la llave la bloquean 10 minutos; una llave
  correcta desbloquea también el PIN. Un PIN del TPM erróneo se vuelve a
  preguntar, hasta 3 veces, antes de pasar a la llave.
- **Una sola llave conectada**: con varias, el PIN iría a la primera inscrita y
  podría gastar sus intentos sin que se note. El servicio no lo envía, y el
  módulo termina antes de pedirlo.
- **Sin PIN inscrito** (0.1.3, 2026-12-26), el módulo no lo pregunta y pide
  directamente la llave: antes consulta al servicio si hay un token `systemd-tpm2` con
  PIN. Si la consulta falla, pregunta igual.
- **Paquete local** (`packages/pixmatic-auth/`), no ficheros sueltos: así
  pacman no actualiza `libcryptsetup` a una versión incompatible. Se instala
  con `pacman -U` después del `pacstrap`: excepción deliberada al `pacstrap`
  único (§5), porque no está en ningún repo. Instalarlo no cambia el PAM.
- **Coste de Argon2id del PIN: 256 MiB y 500 ms** (2026-12-25). Hay dos derivaciones distintas:
  - La de la **ranura** LUKS2: PBKDF2 con 1000 iteraciones en las cinco (TPM2,
    tres FIDO2 y, entonces, recuperación). Correcto: las abren secretos de alta entropía.
  - La del **PIN**, en el token `systemd-tpm2`, antes de enviarlo al TPM:
    desde systemd 262, `--tpm2-with-pin=yes` usa Argon2id, calibrado a 2 s y
    hasta la mitad de la RAM. En la copia de la cabecera del T710:
    `tpm2_argon2id_memcost` 10552745199 (9,8 GiB), 2 iteraciones, 20 hilos.
    `luksDump` sin `--dump-json-metadata` no basta para descartarlo.

  Se paga en cada comprobación: al arrancar no importa, en cada `sudo` sí
  (medido con un coste similar: 2 s y 9,9 GiB). Se fija al inscribir, con
  `--tpm2-argon2id-memory=256M --tpm2-argon2id-iter-time=500ms`. No debilita el límite de intentos, que es del TPM; reduce la
  protección si alguien extrae el secreto del TPM. `setup-pin`
  (§20) y `cachyos-disk-setup.sh` ya lo usan. Aplicado al rehacer el
  disco (2026-12-26): 256 MiB, 34 iteraciones.
- **`refind_boot` es otro proyecto**: desde aquí no se modifican sus ficheros.
  Lo que dependa de él se anota aquí y lo traslada el usuario.
- **Límites del TPM del equipo de destino** (los fija `refind_boot`): 6 fallos
  desde el 2026-12-26 (antes, 3), cambiado por el usuario, y se recupera 1
  cada 24 h con el equipo encendido, sin contraseña para ponerlo a cero. **La sesión puede
  gastar los 6** (el usuario, 2026-12-30; antes se reservaban 3 para el arranque): bloqueado el
  TPM, el PIN no vale ni en la sesión ni al arrancar, y se entra con una llave. También puede
  provocarlo un proceso del usuario. Se mantienen los 2 intentos por arranque (§19). Descartado,
  por ahora: solo la llave (`methods=fido2`).
- **Cuentas bloqueadas (`!`), no con contraseña vacía**: el `pam_unix` de
  Arch lleva `nullok`. Desaparecen `user_pass` y `root_pass` de
  `settings.jsonc`, y con ellas el problema de no publicarlas.
- **Reinstalar no exige volver a inscribir las llaves**: el instalador no las toca.
  El PIN sí se pone de nuevo, en el primer arranque (§22). Además, hay que volver a
  inscribir: todo, si se rehace el LUKS2; el PIN, tras un *TPM clear* (`setup-pin`, §20);
  y una llave, si se restablece.

Qué cambia el instalador en el sistema: instala el paquete, pone el usuario en
`/etc/pixmatic/auth.conf`, activa `pixmatic-auth.socket`, sustituye el bloque
`auth` de `/etc/pam.d/system-auth` (único fichero de otro paquete que se edita;
si `pambase` lo cambia, saldrá un `.pacnew`) y bloquea las dos cuentas. Antes de
formatear comprueba que el paquete se puede instalar desde los repos actuales.

**Ventana propia, en lugar de `hyprpolkitagent`** (el usuario, 2026-12-30): `Polkit.qml`, en
`~/.config/quickshell/desktop` (chezmoi, §29), con el agente de polkit de Quickshell 0.3.2.
`hyprpolkitagent` ya no se instala: no envía respuestas vacías, así que no dejaba elegir la llave, y no
bloquea el campo mientras se comprueba.

- Dos pestañas, PIN del TPM y llave, con `Tab` o clic. El PIN se envía solo al sexto dígito, como al
  arrancar (§24); el de la llave, con Intro, porque su longitud no se conoce.
- Cambiar de pestaña es una respuesta vacía a PAM, en los dos sentidos. En polkit, tras un fallo del PIN
  no se pasa a la llave (`pam_pixmatic` 0.1.7). Lo
  escrito en una nunca se envía a la otra, y mientras se comprueba no se admiten teclas.
- Suena al aparecer, una vez por petición: `dialog-warning-auth`, de `ocean-sound-theme`
  (elegido por el usuario, 2026-12-30).
- Sin otro agente de reserva (el usuario): si Quickshell se cae, no hay ventana; `sudo` no depende de ella.

Consecuencias aceptadas:

- Sin `su` a root (se usa `sudo -i`) ni consola de emergencia de systemd: root
  está bloqueado. El rescate es el del live (§11).
- `chsh`, `chfn` y `vlock` usan `pam_unix` directamente y dejan de servir al
  usuario; los dos primeros, con `sudo`.
- SSH, si se instala, solo con claves.
- **Sin clave de recuperación** (decisión del usuario, 2026-12-26, en
  `refind_boot`; sustituye lo que digan §12 y §13): el LUKS2 solo se abre con
  el TPM2 + PIN o con una de las tres llaves FIDO2. Si fallan el TPM y todas
  las llaves, los datos se pierden. Al arrancar valen el PIN o una llave (§19).
- Quien capture el PIN en la sesión tiene también el del disco, aunque
  necesita el equipo.
- Hay código de autenticación propio que revisar y mantener.

Descartados: `pinpam` (AUR; PIN aparte del LUKS2, y sin PIN registrado
cualquier proceso del usuario puede crear uno), `libpamtpmpin` (AUR; su
ayudante setuid deja al usuario poner a cero el contador de fallos) y
`pam-u2f` (oficial, pero con un registro de llaves propio).

**Copia de la cabecera** (`cryptsetup luksHeaderBackup`), recomendada y fuera
del equipo: sin cabecera no sirve ninguna credencial. Hacerla solo cuando
`cachyos-disk-setup.sh` haya terminado (antes existe la ranura temporal),
y renovarla al cambiar credenciales: la copia antigua conserva las revocadas.
Tras rehacer el LUKS2, la copia anterior no vale aunque el UUID sea el mismo
(la clave maestra es otra): restaurarla haría perder los datos.

## 18. Secure Boot con claves propias (2026-12-26)

**Desde el 2026-12-30, `secrets.luks` sustituye a `db.luks`** (§35): donde aquí dice `db.luks`, léase
`secrets.luks`, en `pixmatic_autoinstall/secrets/` y sin `SHA256SUMS`.

Las claves las crea y las inscribe `refind_boot`; aquí se firman la UKI del
sistema instalado y la ISO. Una misma firma vale con Secure Boot
activado o desactivado. Cuatro entregas (Fase 5c), **implementadas**; falta probar parte (fases.md).
Sustituye lo que digan §9 y §15 sobre que `mkinitcpio` escribe la UKI en la ESP.

### Sistema instalado

- **Solo la clave `db`**, nunca PK ni KEK. Viene en `db.luks` (LUKS2 en un
  fichero, con las llaves FIDO2), que `build.sh` copia al live desde
  `pixmatic_autoinstall/secureboot/` (con `db.pem` y su `SHA256SUMS`; ignorado por
  Git). Es una copia de la de `refind_boot`, para no depender de ese proyecto en la
  build (el usuario, 2026-12-27): si allí cambia `db.luks` (llaves nuevas o
  revocadas, otra clave), hay que copiarla otra vez. Al instalar, tras
  abrir el disco y **antes de formatear**, `pixmatic-install` lo abre, comprueba
  que `db.key` corresponde a `db.pem` y deja la clave en `/run`; se borra al
  copiarla al sistema o si algo falla.
- **En el sistema, en `/var/lib/secureboot`** (700; ficheros 600): dentro del
  LUKS2 y fuera de `/etc`, que versiona etckeeper. Root la puede leer: Secure
  Boot no protege de un root ya dentro. Los snapshots de `@` también la llevan.
- **Hook de mkinitcpio** `/etc/initcpio/post/secureboot-sign`, con
  `systemd-sbsign` (paquete `systemd`). No `sbctl`: con solo la `db` falla
  (probado en `refind_boot`). Se instala antes del `pacstrap`, que ya genera la
  UKI.
- **La UKI se genera en `/var/lib/secureboot/uki.efi`, no en la ESP**
  (diferencia con las instrucciones de `refind_boot`): el hook la firma y
  después sustituye a la de la ESP. Si la firma falla, la ESP conserva la
  anterior, firmada, y `mkinitcpio` termina con error. Ojo: tras actualizar el
  kernel, esa UKI anterior ya no tiene sus módulos en disco; hay que arreglarlo
  y ejecutar `mkinitcpio -P` antes de reiniciar. No se usa `/var/tmp`: otro
  usuario podría cambiar el fichero antes de la firma.
- El hook solo firma la UKI del preset; otras imágenes se quedan sin firmar.
- El instalador comprueba la firma con `sbverify` (`sbsigntools`, solo en el
  live) y se detiene si no es válida.
- **`pixmatic-rescue uki`** (menú: *Regenerar y firmar la UKI*): `mkinitcpio -P`
  en el sistema instalado y comprobación de la firma.

### ISO

Componente `components/secureboot`. Auditado `archiso` 92-1 y
`mkinitcpio-archiso` 73-1.

- **Una sola UKI** en `EFI/BOOT/BOOTx64.EFI`, la misma en el iso9660 y en la
  imagen El Torito: kernel, microcódigo, initramfs y cmdline
  (`efiboot/cmdline` del perfil). Sin systemd-boot ni kernel e initramfs sueltos.
- **Sin parchear `mkarchiso`**: carga `profiledef.sh` después de definir sus
  funciones, así que `profiledef.append.sh` añade el modo de arranque
  `uefi.pixmatic-uki`. La UKI se monta con `ukify` y se firma en
  `_add_xorrisofs_options_*`, lo último antes de `xorriso` (desde el 2026-12-30, la
  firma el anfitrión, §36). Depende de funciones
  internas de `mkarchiso`: revisar cuando cambie.
- **Squashfs firmado con una clave de un solo uso** (CMS, `cms_verify=y`), creada
  en `/run` y borrada al acabar; su certificado va en el initramfs, dentro de la
  UKI. No sirve el squashfs de otra build. El certificado no caduca: el initramfs
  lo comprueba con el reloj del equipo, que puede estar mal.
- **Fallo cerrado**: el hook `pixmatic_failclosed`, el primero del initramfs,
  redefine `launch_interactive_shell`: mensaje y apagado a los 30 segundos. Vale
  para cualquier error, también sin firmar la UKI.
- La build se detiene si el initramfs no lleva el certificado o ese hook, si la
  firma del squashfs o de la UKI no es válida, o si hay otros `.efi` o claves
  privadas en la imagen.
- **Firmada por defecto**, con una llave FIDO2 al principio de la build (§36). `build.sh -u`
  la deja sin firmar. No se firma si el live no lleva la autenticación.
- **Cada ISO firmada con la `db` real vale en el equipo hasta revocarla en `dbx`**,
  aunque se borre, con los fallos que tenga: firmar solo las que se vayan a usar.
  Para la VM, claves de `test-keys.sh` y `build.sh -k`.
- **`write-partition.sh` solo escribe una ISO firmada con la `db` real**, y lo
  comprueba antes de borrar nada; `-u` lo permite sin firma.
- Límite aceptado: el squashfs se verifica y después se copia a RAM, leyéndolo
  otra vez. Un disco con el firmware manipulado podría devolver otros datos en la
  segunda lectura.

### Autenticación en el live

`pixmatic-gate` (componente `secureboot`), en tty1, antes del menú y de cualquier
consola. Requisito del usuario: con la ISO firmada, quien esté delante tendría
root en un arranque dado por bueno.

- **Credenciales**: el PIN del disco (TPM2) o, con Intro en blanco, una llave
  FIDO2. Abren de verdad el LUKS2, que queda abierto como `/dev/mapper/root`;
  `pixmatic-install` y `pixmatic-rescue` lo aprovechan. Si queda algo usándolo
  (p. ej. otra consola dentro de `/mnt` tras un fallo), el instalador se detiene
  antes de formatear: reiniciar el live.
- **Solo el disco de siempre** (hueco en las instrucciones de `refind_boot`, que
  validaban contra la cabecera del disco): cualquiera puede preparar otro con el
  mismo GUID y su propio PIN o llave. `build.sh` guarda en la ISO la huella
  (SHA-256) del *digest* LUKS2 de la clave maestra; copiar ese digest a otra
  cabecera no sirve, porque cryptsetup comprueba la clave contra él. Se trabaja
  sobre una copia de la cabecera en RAM. La huella no cambia al inscribir o borrar
  credenciales; **al rehacer el LUKS2 hay que reconstruir la ISO**.
- **Si el disco no vale** (no está, es otro, cabecera dañada), una llave contra el
  `db.luks` de la ISO.
- **La llave se pide una sola vez, al iniciar** (el usuario, 2026-12-26): con el mismo
  PIN se abren el disco y `db.luks`, que queda abierto (`/dev/mapper/pixmatic-db`, solo
  lectura) hasta que se instala o se apaga. Son **dos toques**: cada LUKS2 tiene su
  credencial y cada una exige el suyo. Si el segundo falla, o si se entra con el PIN
  del disco, la llave se pide al instalar. Riesgo aceptable: con el disco abierto,
  root ya puede leer la misma clave en el sistema instalado (`/var/lib/secureboot`).
- **Intentos**: uno por PIN escrito y, tras 3 fallos, solo llaves: deja intentos
  del TPM para el arranque. No se usa una llave si hay varias conectadas.
- **Fallo cerrado**: `getty@`, `serial-getty@`, `console-getty`, `container-getty@`
  y `sshd` dependen de `pixmatic-gate.service`, que apaga el equipo si falla;
  `emergency` y `rescue` avisan y apagan; `debug-shell`, enmascarado.
- **Otras entradas**: enmascarados `systemd-ssh-generator` (sshd por AF_UNIX y
  AF_VSOCK) y `systemd-imds-generator`, y `systemd.import_credentials=no` en la
  cmdline (credenciales del firmware, que podrían cambiar contraseñas).
- **SSH**: desactivado y solo con clave pública, que se añadirá más adelante
  (decisión del usuario). Sustituye al acceso sin contraseña del live.

### PCR del TPM2

- **El live y CachyOS no dan los mismos PCR** (comprobado en el equipo, 2026-12-26;
  valores en `refind_boot`): `systemd-pcrosseparator.service` extiende 0–7 en el
  initramfs de CachyOS, antes de desbloquear, y el de archiso no lo tiene; además, el
  PCR 5 mide la GPT del disco de arranque.
- **El live no liga ni inscribe el PIN**: se pone desde CachyOS con `setup-pin` (§20),
  arrancado con rEFInd en *Maximum Security*, donde los valores leídos son los mismos
  que al desbloquear.
- **Con el PIN ligado, el live pide directamente una llave** (`pixmatic_tpm2_usable`
  en `disk.sh`; lo usan `pixmatic-gate` y `pixmatic_luks_open`): probar el PIN
  fallaría siempre y podría gastar un intento del TPM. Cuenta como ligado cualquier
  token `systemd-tpm2` con PCR, política firmada o pcrlock.
- **`SecureBoot=1` no basta** (comprobado en el equipo, 2026-12-26): con el *Secure
  Boot Preset* de MSI en *Hardware/OS Compatibility* también vale 1 y arranca lo no
  firmado. En *Maximum Security* el PCR 7 cambia, porque registra las claves con las
  que validó cada binario. Lo comprueba `setup-pin` antes de ligar el PIN: exige ese
  evento con nuestra `db`, leído con `systemd-pcrlock log`.

### Pendiente

- **Un solo PIN** para el disco y `db.luks`: descartado. `db.luks` se queda solo
  con llaves (decisión del usuario, 2026-12-26); con el PIN del disco ligado a los
  PCR, el live usa siempre una llave.
- **Arrancar el sistema instalado con FIDO2**: resuelto en §19. Si cambian los PCR,
  se entra con una llave, sin pasar por el live.

## 19. Arranque con PIN o llave FIDO2 (2026-12-26)

Decisión del usuario: al arrancar, como en `sudo` (§17), el PIN del disco (TPM2) o,
con Intro en blanco, una llave FIDO2. **Tras dos PIN erróneos, solo la llave.**
Sustituye a lo que dice §12 de las llaves al arrancar. Sin probar en un arranque real.

Auditado systemd `v262.3`:

- Solo con gpt-auto se pide el PIN hasta 5 veces
  (`src/shared/cryptsetup-tpm2.c`, `acquire_tpm2_key`), de los 6 fallos del TPM.
  Después no se pide una frase: como no hay ninguna inscrita, la unidad falla
  (`src/cryptsetup/cryptsetup.c`, `check_registered_passwords`).
- Añadir `fido2-device=auto` no basta: se prueba antes el TPM, con sus 5 preguntas.
- Si el volumen ya está abierto, `systemd-cryptsetup attach` termina bien
  (`verb_attach`).

Cómo se hace:

- **`unlock-root`**, `ExecStartPre=-` de `systemd-cryptsetup@root.service` en el
  initramfs. Lo mete el hook de mkinitcpio `pixmatic-unlock`, detrás de `sd-encrypt`.
  El instalador deja el script en `/usr/local/lib/pixmatic/` y el hook en
  `/etc/initcpio/install/`, antes del `pacstrap`.
- Pregunta con `systemd-ask-password` y llama a `systemd-cryptsetup attach` con **un
  solo método cada vez**: `tpm2-device=auto,headless=true` (el PIN, en la variable
  `PIN`; un intento por PIN escrito) o `fido2-device=auto` (systemd pide el PIN de la
  llave, si es una de las inscritas, y si no hay ninguna conectada, espera).
- **El PIN del TPM no llega a una llave** (la objeción de §12): son llamadas aparte, y
  sin los plugins de tokens de cryptsetup, que los probarían todos con el mismo PIN.
- **Mismas opciones de medición que gpt-auto** (`tpm2-measure-pcr`,
  `tpm2-measure-keyslot-nvpcr`): el PCR 15 se mide también con la llave.
- **`password-cache=no`** con la llave: un PIN erróneo guardado se reenviaría solo al
  reintentar y gastaría sus intentos.
- Tras el segundo fallo el script no termina hasta abrir el disco: si terminara, la
  unidad volvería a pedir el PIN. Solo si no puede ni empezar (falta un programa)
  sigue el desbloqueo de gpt-auto.
- **Sin PIN inscrito es un estado normal**: se asocia desde CachyOS ya arrancado (§18),
  así que en el primer arranque no hay, y puede no hacerse nunca. Llaves inscritas hay
  siempre (el usuario). Sin token `systemd-tpm2`, todo pide directamente la llave: el
  arranque (lo mira en el JSON de la cabecera LUKS2), el live y PAM (§17). El
  instalador y el rescate ya no exigen ese token (sustituye a §12 y §13).
- Los dos fallos son por arranque: al reiniciar se puede volver a escribir el PIN. El
  límite total es el del TPM.

## 20. `setup-pin`: poner o cambiar el PIN del disco (2026-12-26)

Decisión del usuario; sustituye a *Restablecer PIN del TPM* del live (§13). El instalador
lo deja en `/usr/local/lib/pixmatic/tpm/`, con un enlace en `/usr/local/bin` (§25). Lo ejecuta el primer arranque (§22) y después se usa a
mano, para cambiar o restablecer el PIN.

- Inscribe el TPM2 con un PIN en la cabecera LUKS2 de la raíz, desbloqueando con una
  llave FIDO2. **Antes borra la ranura TPM2 anterior**, si hay, para que el PIN quede
  siempre en la ranura 0 (el usuario, 2026-12-27; antes se borraba después y cambiaba de
  ranura cada vez). Si falla entre medias, queda sin PIN hasta repetirlo: por eso exige
  que haya alguna llave inscrita. La ranura temporal del primer arranque (§22) va en la 31.

  ```
  systemd-cryptenroll --wipe-slot=tpm2 <partición LUKS2>
  systemd-cryptenroll --unlock-fido2-device=auto \
      --tpm2-device=auto --tpm2-with-pin=yes --tpm2-pcrs=0+2+3+5+6+7 \
      --tpm2-public-key= --tpm2-pcrlock= \
      --tpm2-argon2id-memory=256M --tpm2-argon2id-iter-time=500ms \
      <partición LUKS2>
  ```

- **Ligado a los PCR `0+2+3+5+6+7`** del arranque en curso si Secure Boot está activo y
  verificando con nuestra `db` (§18). Si no, avisa y, solo escribiendo `si`, lo inscribe
  sin PCR: sirve para la VM.
- Exige una sola llave conectada. El PIN nuevo se escribe dos veces, las que pide
  `systemd-cryptenroll`; no se vuelve a pedir para probarlo ni se avisa de rehacer la
  copia de la cabecera (el usuario, 2026-12-26).
- No puede comprobar que se arrancó con rEFInd: si se arrancó de otra forma, los PCR
  podrían ser otros. En ese caso se entra con una llave y se repite.
- Añade `jq` al `pacstrap`.

## 21. Paquetes del AUR (2026-12-27)

Decisión del usuario, al principio para Keyguard (`keyguard-bin`), que no está en ningún repo;
hoy, solo para `lmstudio-bin`.
Clave `aur_packages` de `settings.jsonc`: array de *pkgbase*, vacío por defecto.

- Tras `chwd`, el instalador baja la receta del AUR, la construye con `makepkg` como el
  usuario y la instala con `pacman -U`: otra excepción al `pacstrap` único (§5). No usa
  `paru`, que llamaría a `sudo`, y en el `chroot` nadie puede autenticarse (§17).
- **Si uno falla, la instalación no es válida** y se detiene (el usuario; antes solo
  avisaba). Se intenta tres veces, cada una desde cero, por si falló la red o la descarga
  está mal. `makepkg` tiene un límite de 90 minutos, por si una descarga se queda parada.
- Las dependencias que falten se instalan de los repos (`--asdeps`; las de construcción no
  se quitan después). Si están en el AUR, ese paquete falla.
- **Riesgo aceptado**: ejecuta la receta que haya en ese momento, sin revisarla, y la
  instala como root. Solo paquetes de confianza. `keyguard-bin` lo mantiene la cuenta
  del autor del programa y baja el mismo fichero que su Flatpak (3.15.0, misma suma). La receta de
  `lmstudio-bin` es de un usuario, no de la empresa.
- Después se actualizan con `paru -Syu`; `pacman -Syu` no los toca.
- **Keyguard, quitado el 2026-12-30** (el usuario): en Linux pide su contraseña cada vez que se abre.
  Con él abierto, se desbloquea por polkit (`com.artemchep.keyguard.unlock`,
  `auth_self`), así que lo piden la ventana de polkit y `pam_pixmatic` (§17); el paquete ya
  trae la regla. La clave solo está en memoria (`BiometricKeyRepositoryDesktop.kt`).
  Bitwarden de escritorio tiene el mismo límite. `rbw` admite un `pinentry` propio, que podría
  sacar la contraseña de un servicio de root con polkit: sin hacer.
- Descartados: Flatpak (otro sistema de paquetes, y la regla de polkit a mano) e
  incluirlo ya construido en la ISO.
- Probada la función sin root ni instalar: `keyguard-bin` 3.15.0 se construye, y un
  paquete inexistente falla sin cortar el resto. Falta en una instalación.

## 22. Script de primer arranque (2026-12-27)

Decisión del usuario, implementada y probada en una instalación (2026-12-30): el instalador configura lo mínimo
imprescindible y el resto lo hace un script en el primer arranque, lanzado por systemd,
visible en pantalla y antes del entorno gráfico. Si falla un módulo, sigue con los demás y
avisa al final (2027-01-02); si falla otra cosa, se detiene: se arregla el instalador y se
repite la instalación.

### Reparto

Criterio: en el instalador, lo necesario para arrancar, descifrar, tener red y poder
entrar a diagnosticar, y lo que solo existe en el live.

| Se queda en el instalador | Motivo |
|---|---|
| Formateo, subvolúmenes y unidades `.mount` | sin esto no hay sistema |
| HOOKS, cmdline, preset, clave `db`, hook de firma y `pixmatic-unlock` | van en la UKI, o la generan, en el `pacstrap` |
| `machine-id` | sin él, systemd lo trata como primer arranque: aplica *presets* y puede lanzar `systemd-firstboot` |
| `pacman.conf` y mirrorlists | los usan `chwd` y el AUR en la instalación |
| Bloqueo de contraseñas | Arch trae a root sin contraseña |
| Usuario, `sudo` de `wheel`, `pixmatic-auth` y PAM | poder entrar por otra tty si el script falla |
| Red (`networkd`, `resolved`, `resolv.conf`) | la necesita el script |
| `chwd` | instala paquetes y puede regenerar la UKI |
| Instantánea inicial de snapper | estado previo al script; habrá otra al terminar este con éxito |
| Copia de `setup-pin` | sale de la ISO; se ejecuta a mano |
| Plymouth (§24) y conexiones de NetworkManager (hoy inactivas) | uno va en el initramfs; las otras vienen del live |

| Pasa al script |
|---|
| Locales, zona horaria, reloj y teclado de consola (`vconsole.conf`) y de X11 |
| Hostname y `hosts` |
| `avahi-daemon`, `systemd-timesyncd`, `fstrim.timer`, `bluetooth` y `sshd` con su drop-in |
| Autologin en tty1 y lanzamiento de Hyprland desde fish |
| ufw, sddm y CUPS (hoy inactivos) |
| Lo instalado sin configurar: libvirt, Ollama, hyprpaper, etckeeper, chezmoi… |

El instalador tendrá que copiar `settings.jsonc` al sistema: el script lee de ahí locale,
teclado, etc.

### Funcionamiento

- **Con las herramientas de systemd** (`hostnamectl`, `localectl`, `timedatectl`), en
  lugar de escribir los ficheros a mano (el usuario): necesitan el sistema arrancado, así
  que no valen en el `chroot`. `localectl set-keymap` pone a la vez el teclado de consola
  y el de X11, pero se ponen por separado con `--no-convert`: pueden ser distintos, y la
  conversión añade una opción que Calamares no pone. `localectl set-locale` activa el
  locale en `locale.gen` y lo genera (comprobado); solo se fija `LANG`, no las `LC_*`
  iguales de Calamares. El reloj ya va en UTC por defecto, sin `/etc/adjtime`.
- **`vconsole.conf` también en el script** (el usuario): los PIN no llevan caracteres
  especiales, así que no importa que el initramfs del primer arranque use el teclado
  `us` (el hook `sd-vconsole` solo avisa si falta el fichero). El script regenera la UKI
  (`mkinitcpio -P`, que la firma) antes de reiniciar: si no, el teclado del initramfs
  pasaría a `es` más tarde, con la siguiente actualización del kernel.
- **Hyprland no se bloquea: no se activa.** El instalador deja de escribir
  `getty@tty1.service.d/autologin.conf` y `conf.d/pixmatic-hyprland.fish`; los crea el
  script al final. Descartado añadir `Requires=` a `getty@tty1`: no se tocan otras
  unidades por algo que se ejecuta una vez (el usuario).
- **Si termina bien, siempre reinicia**, así que habilita servicios pero no los inicia. Si
  un paso necesita uno en marcha (p. ej. bajar modelos de Ollama), se inicia solo para
  ese paso o se hace por ficheros. El reinicio obliga a desbloquear el disco otra vez.
- **Unidad propia** `oneshot`, en tty1, con `Before=getty@tty1.service` para que el
  `login:` no se mezcle con la salida. No espera a la red: ningún módulo la usa todavía;
  el que la necesite tendrá que esperarla.
- **Primero, `setup-pin`** (el usuario), lo único interactivo. Se ejecuta siempre:
  el PIN es nuevo en cada instalación.
- **El instalador borra el PIN anterior** (el usuario, 2026-12-28; antes, si seguía
  valiendo, se podía abrir con él el primer arranque y se conservaba). Sin PIN en la
  cabecera, `unlock-root` pide directamente una llave (§19), sin cambios. Lo hace con
  `systemd-cryptenroll --wipe-slot=tpm2`, justo antes de habilitar la unidad: si la
  instalación falla antes, el PIN sigue valiendo. Exige que haya alguna llave FIDO2
  inscrita (se comprueba al empezar, antes de formatear) y comprueba después que no queda ningún token `systemd-tpm2`. No cambian las llaves, la
  clave de recuperación ni la clave maestra. Hasta que `setup-pin` pone el nuevo, solo se
  entra con una llave (o la clave de recuperación), también en el live.
- **La llave, una sola vez.** Solo en el primer arranque, `unlock-root` abre el disco con
  `link-volume-key=`, que deja la clave del volumen en el llavero del kernel de root.
  `setup-pin` crea con ella una ranura temporal aleatoria para `systemd-cryptenroll` (no
  acepta la clave directamente), inscribe el PIN y borra ranura y clave: ni PIN de la
  llave ni toque. No vale reenviar el PIN de la llave en la variable `PIN`: systemd 263
  la gasta con la primera llave inscrita, sea o no la conectada. Si la clave no está, pide
  la llave como siempre; así funciona también `setup-pin` a mano, más adelante.
- La marca `/etc/pixmatic/firstboot-pending` mete eso en el initramfs del `pacstrap`; el
  script la borra, y la UKI que regenera al final ya no lo lleva.
- **Se deshabilita al empezar**: se ejecuta una sola vez, termine bien o mal.
- **Si falla un módulo, sigue con los siguientes** (el usuario, 2027-01-02; antes, se detenía
  ahí). Al final, antes de reiniciar, sale en tty1 «Hubo errores en los siguientes módulos:»,
  con el error de cada uno, y se espera a que se pulse Intro; después reinicia y arranca Hyprland.
  - El módulo se corta en el error, sin deshacer lo hecho. Lo que deje en `/etc` va en su propio
    commit de etckeeper, con «(failed)».
  - Cada módulo va en un subshell: sus variables y funciones no llegan a los demás.
  - Un fallo puede arrastrar otros: sin `chezmoi`, Hyprland crea su propia configuración (§7), y
    las claves se quedan en `/root/pixmatic-chezmoi` (§26).
- **Si falla algo que no es un módulo, se detiene** (PIN, `etckeeper init`, UKI, inicio de sesión automático,
  instantánea) y deja el control de la consola (el usuario): ni espera
  ni reinicia. Al salir entra getty en tty1, con su `login:` y sin entorno gráfico. Como
  getty limpia la pantalla, el script deja el error y la ruta del log en `/run/issue`,
  que `agetty` muestra encima del `login:`. La instalación se da por fallida y hay que
  repetirla.
- **Si termina bien**: activa Hyprland como último paso y reinicia.
- Salida por `StandardOutput=tty` y log propio con `tee`.
- **Ficheros**: en el repo, en `components/installer/`,
  `archiso/airootfs/usr/local/share/pixmatic/firstboot/` (unidad, script y
  `modules/NN-nombre.sh`); en el sistema instalado, `/usr/local/lib/pixmatic/firstboot/`.
  El instalador habilita la unidad al final: si falla antes, el disco arranca en la
  consola, sin entorno gráfico.
- **El log se conserva para analizarlo desde el rescate** (el usuario): en
  `/var/log/pixmatic-firstboot.log`, en el disco (subvolumen `@log`, que monta la
  *Consola en CachyOS instalado* del live). El instalador ya hace lo mismo: si falla con el
  disco montado, copia el suyo a `/var/log/pixmatic-install.log` del sistema instalado.
  Reinstalar formatea el disco y los borra: hay que leerlos antes.

### etckeeper no restaura nada

Decisión del usuario; cambia el objetivo inicial de restaurar `/etc` con etckeeper. El
script hace `etckeeper init` (con identidad de git propia del repo: sin ella no hay commits)
y va haciendo commits en las distintas fases: queda registrado
qué cambia cada paso, también lo que escriben los comandos. Restaurar el historial de otra
instalación traería su `shadow`, `machine-id`, claves de host SSH o PAM.

**`etckeeper.timer`, habilitado** (el usuario, 2026-12-27), tras el commit inicial: los
hooks de pacman solo hacen commit en las transacciones que tocan `/etc`, y las ediciones a
mano quedarían pendientes hasta la siguiente. El del paquete ya sirve tal cual: 15 minutos
después de cada arranque y luego cada 24 h, y solo si hay cambios.

## 23. Reglas para configurar aplicaciones (2026-12-27)

Reglas del usuario para el script de primer arranque (§22). Valen para cualquier
aplicación.

1. **Prioridad de métodos.** Si algo se puede configurar de varias maneras, se usa la
   primera posible de esta lista:
   1. Comandos no interactivos.
   2. Ficheros de configuración.
   3. Comandos interactivos.
   4. Copia de ficheros binarios. Excepcionalmente, antes que los comandos interactivos,
      si estos exigen mucha interacción.
   5. A mano, en la interfaz gráfica, tras terminar la instalación: solo cuando no haya
      más remedio.
2. **Configuración por ficheros.**
   1. Se crean ficheros nuevos; los que ya existen solo se tocan si no hay más remedio.
      En ese caso, un cambio mínimo y con comprobación posterior: si no queda como se
      esperaba, el script falla.
   2. Siempre bajo el paraguas de chezmoi y etckeeper:

      | Ámbito | De dónde sale | Quién lo aplica | Historial |
      |---|---|---|---|
      | `$HOME` | repo de chezmoi | `chezmoi apply` | git de chezmoi |
      | `/etc` | este repo | el script | etckeeper (§22) |
      | `/usr/local` | este repo | el instalador o el script | git de este repo |

   3. Siempre en `/etc` y `/home/pixmatic`; los binarios de sistema, en
      `/usr/local/bin`, y los scripts auxiliares que no se ejecutan a mano, en
      `/usr/local/lib/pixmatic`. Si algo tiene que ir en otro lugar (`/opt`, `/usr`,
      `/var`), se indica expresamente. Excepción actual: `/var/lib/secureboot`, con la
      clave privada `db`, fuera de `/etc` para que etckeeper no la versione (§18).
   4. **Secretos**: en principio, nunca en este repo (es público), el repo de etckeeper
      solo local (contiene `shadow` y las claves de host SSH) y en chezmoi, cifrados o
      fuera. Se verá caso por caso. Excepción: `chezmoi.luks` (§26), que solo abren las
      llaves FIDO2.
   5. **Ficheros que la propia aplicación reescribe**: no entran en chezmoi y, en
      principio, no se editan: normalmente no están pensados para modificarse. Se valora
      en cada caso cómo configurar esa aplicación.
3. **Un módulo por aplicación**, en su propio fichero y en un orden fijo. Si el paquete no
   está instalado, se salta. Al terminar cada uno, un commit de etckeeper con su nombre.
4. **Todo se comprueba, y cualquier fallo es un error.** Cada módulo
   verifica el resultado, no solo que el comando no haya dado error. No hay pasos
   opcionales ni reintento del script tras un fallo. El de un módulo no detiene a los
   demás: se avisa al final (§22). Lo que use la red sí se reintenta dentro del propio paso, por si
   hubo un corte o la descarga está mal; si sigue fallando, es un fallo más.
5. **Lo interactivo, al principio y junto**; después, todo desatendido. Lo que quede para
   hacer a mano (método 5 de la regla 1) se muestra al terminar y se guarda en una lista.
6. **Solo lo que se aparta del valor por defecto**, con un comentario que diga el motivo.
7. **`$HOME` o `/etc`, según a quién afecte.** Si la aplicación admite ambos, las
   preferencias personales van en `$HOME` (chezmoi) y lo que afecta a servicios, seguridad
   o hardware, en `/etc`. Los comandos del usuario se ejecutan como `pixmatic`, no como
   root.
8. **Primero se prueba en el sistema instalado y luego pasa al script**, consultando la
   documentación de la versión instalada. Solo se da por bueno tras una instalación
   limpia.

## 24. Pantalla de desbloqueo: TPM comprobado antes, y PIN sin Intro (2026-12-27)

Decisión del usuario; completa §19 y §20. Probada por el usuario en un arranque real, sobre el
sistema ya instalado, y en una instalación limpia (2026-12-30).

### Comprobación previa del TPM

Antes de pedir nada, `unlock-root` mira si el PIN puede abrir el disco. Si no puede, pide
directamente la llave FIDO2, con el **fondo en rojo oscuro** y el motivo. Solo lee: no gasta
intentos del TPM. Motivo: el 2026-12-27, tras borrarse el TPM, el arranque pidió un PIN
que no podía funcionar.

| Se compara | Cabecera LUKS2 (token `systemd-tpm2`) | Ahora | Detecta |
|---|---|---|---|
| SRK | `tpm2_srk` (un `ESYS_TR`, que contiene la parte pública) | `/run/systemd/tpm2-srk-public-key.tpm2b_public`, de `systemd-tpm2-setup-early.service` | TPM borrado o distinto |
| Política | `tpm2-policy-hash` | PolicyPCR + PolicyAuthValue, calculada con `/sys/class/tpm/tpm0/pcr-sha256/` | cambio en algún PCR |

- La política se calcula como `tpm2_calculate_sealing_policy()` (systemd `v263`,
  `src/shared/tpm2-util.c`). Solo se entiende lo que inscribe `setup-pin`: PIN, PCR en
  SHA-256 y sin política firmada, pcrlock ni FIDO2.
- **Ante la duda, se pide el PIN**, como antes. Sin ningún TPM, la llave y en rojo.
- Sin PIN inscrito (primer arranque), la llave con el fondo normal: no es una alerta.
- No detecta un TPM bloqueado por fallos ni dice qué PCR ha cambiado: el token solo guarda
  la huella conjunta.
- Es un aviso, no una protección: quien pueda cambiar el initramfs puede quitarlo. De eso
  se encarga Secure Boot (§18).

### PIN de 4 a 6 dígitos

- Se **envía solo al sexto dígito**; con menos, con Intro. Intro en blanco pasa a la llave
  y `-` borra lo escrito. `setup-pin` exige de 4 a 6 dígitos (`max_pin` está en los dos
  scripts). Un PIN anterior más largo o con otros caracteres ya no se puede escribir: se
  entra con la llave y se repite `setup-pin`.
- `plymouth ask-for-password` solo termina con Intro, así que se lee tecla a tecla con
  `plymouth watch-keystroke`. Ese modo no recibe Esc ni Retroceso; de ahí `-`. Descartado un
  lector propio de `/dev/input` en C: más código compilado en el arranque.
- `--command` no pasa por una shell (`execvp`), y al terminar hay que usar
  `ignore-keystroke`: matar al cliente no basta, y se pierde la primera tecla siguiente.
- El PIN de la llave lo pide systemd y sigue necesitando Intro.
- Sin Plymouth, o si deja de responder, `systemd-ask-password` como antes, con Intro.

### Tema de Plymouth

- `plymouth` pasa a `true` en `settings.jsonc`, con **tema propio** (`pixmatic`), basado en
  el diseño y las imágenes de Omarchy (`default/plymouth`, commit `ac2690cd`, licencia
  MIT, incluida), con el logo de CachyOS en claro (del usuario). Desviación de Calamares, que usa `cachyos-bootanimation` o `cachyos`; se
  mantiene `UseSimpledrm=1`.
- Se escala con la pantalla (diseñado para 1080 de alto) e ignora Esc, que cambiaría a los
  mensajes de arranque.
- `unlock-root` le manda órdenes con `plymouth update --status=pixmatic:…` (`pin:<n>`,
  `key`, `alert:<texto>`, `opened`). Solo viaja el número de dígitos, nunca el PIN.
- En el repo, `components/installer/archiso/airootfs/usr/local/share/pixmatic/plymouth/`;
  en el sistema, `/usr/share/plymouth/themes/pixmatic/` (fuera de `/usr/local`: es donde el
  hook de mkinitcpio busca los temas), antes del `pacstrap`.
- `pixmatic-firstboot.service` espera a `plymouth-quit-wait.service`, como getty: hasta
  entonces Plymouth tiene la pantalla y el teclado.

## 25. `setup-pin` y `tpm-setup`: scripts en `lib`, enlaces en `bin` (2026-12-27)

Decisión del usuario; en uso desde la instalación del 2026-12-30.

- Los dos scripts van en `/usr/local/lib/pixmatic/tpm/`, con enlaces simbólicos relativos en
  `/usr/local/bin`. Matiza §23, regla 2.3.
- **`tpm-setup`**, nuevo en el instalador: configura los límites contra fuerza bruta de un
  TPM recién borrado y, si no lo está, ofrece borrarlo en el siguiente arranque. Es una copia
  del `tpm-setup.sh` del proyecto `refind_boot` (con la cabecera y un aviso adaptados): los
  cambios que se hagan allí hay que traerlos a mano.
- **Solo con `sudo`**: `root:root` y modo 744 (los demás pueden leerlo, no ejecutarlo). Con
  `bash tpm-setup` lo para la comprobación del propio script.
  `setup-pin` sigue en 755: se relanza con `sudo` si hace falta.
- Necesita `tpm2-tools`, en `extra_packages`; si no está, el script lo dice y termina.

## 26. Clave de age para los secretos de chezmoi (2026-12-28)

**Desde el 2026-12-30, las dos claves salen de `secrets.luks`** (§35), que no es público, y al instalar
no hay que tocar la llave otra vez. Lo que sigue describe `chezmoi.luks`, ya sin uso.

Los secretos del repo de dotfiles se cifran con `age` (chezmoi ya lo trae). La clave
privada tiene que sobrevivir a las reinstalaciones, que formatean `$HOME`.

- **En un contenedor LUKS2 propio, `chezmoi.luks`** (el usuario), como `db.luks` (§18):
  lo abre cualquiera de las tres llaves FIDO2, con PIN y toque.
- **Versionado en este repo, que es público** (el usuario): así se puede recuperar siempre
  con las llaves. No tiene contraseña ni clave de recuperación; cada ranura se abre con un
  secreto aleatorio de 256 bits que solo da la llave, así que no hay nada que adivinar.
  A cambio, lo publicado no se puede retirar: si alguien se hace con una llave y su PIN, hay
  que cambiar la clave de `age` y los propios secretos. Y sin ninguna de las tres llaves, la
  clave se pierde.
- **Lo crea `chezmoi-key.sh`**, una sola vez; no sustituye una clave que ya exista. `check`
  lo abre con una llave y comprueba que la clave corresponde a `chezmoi.pub`, la pública. `restore`, además, la deja en
  `~/.config/chezmoi/key.txt` (600): chezmoi la necesita también para cifrar.
- **Lleva también una clave SSH** (el usuario): el repo de dotfiles es privado, y en una
  instalación nueva no hay ninguna clave que GitHub conozca. Es una *deploy key*, de solo
  lectura y solo para ese repo. La crea y registra `chezmoi-key.sh deploy-key`. Descartado,
  para el primer arranque, usar claves `ed25519-sk` de las llaves: habría que registrar una
  por llave y elegir la conectada.
- **4 MB**, no los 20 de `db.luks`: git guarda una copia entera por cada cambio. Zona de
  ranuras de 2 MB (caben 8) en lugar de 16, y las claves escritas en el volumen sin sistema de
  ficheros: la de `age` en los primeros 4096 bytes y la SSH en los siguientes.
- **En el overlay del instalador** (`/usr/local/share/pixmatic/chezmoi/` en el live), así
  que llega a la ISO sin cambiar `build.sh`.
- **Descartado**: guardarla en la cabecera LUKS2 del disco, cifrada con la clave maestra (no
  convence al usuario); cifrarla con el propio `age` (una frase larga en cada instalación, o
  un complemento para FIDO2 que no está en los repos).

### Uso al instalar

Con `chezmoi_repo` en `settings.jsonc`; sin esa clave no se pide la llave ni se configura
el `$HOME`.

- **`pixmatic-install`** abre `chezmoi.luks` justo después de `db.luks`, antes de formatear:
  una vez, con PIN y toque, y salen las dos claves. Las deja en `/root/pixmatic-chezmoi`
  (700): dentro del LUKS2 y en el subvolumen `@root`, para que no queden en las
  instantáneas de `@`.
- **Módulo `80-chezmoi.sh`** del primer arranque: pone la clave de `age` en
  `~/.config/chezmoi/key.txt`, ejecuta `chezmoi init` y `chezmoi apply` como el usuario,
  comprueba con `chezmoi verify` y borra las claves de `/root`. Es el primer módulo que usa
  la red: la espera reintentando unos 2 minutos, y el clonado, tres veces. Si falla, se avisa
  al final (§22), y las claves pueden quedarse en `/root/pixmatic-chezmoi`: hay que borrarlas a mano.
- **Las claves de host de GitHub** se piden por HTTPS a `api.github.com/meta` en ese momento:
  no se acepta cualquiera ni se fijan en el repo, donde caducarían si GitHub las cambia.
- El clon queda con la URL SSH: la *deploy key* se borra, así que para `pull` y `push` hace
  falta después una clave propia registrada en GitHub.

## 27. Pantalla, tema oscuro y diálogos de archivos (2026-12-28)

Decisiones del usuario, probadas en el sistema instalado (Hyprland 0.57.2, kernel 7.4)
y en una instalación limpia (2026-12-30). Los ficheros de `$HOME` van en chezmoi.

### Pantalla (`hyprland.lua`)

Televisor OLED 4K por HDMI 2.1. Desde el kernel 7.4, `amdgpu` trae FRL activado
(`DC_FRL_MASK` en `dcfeaturemask`): no hace falta ningún parámetro.

| Ajuste | Valor | Motivo |
|---|---|---|
| Modo | `3840x2160@120`, `bitdepth = 10` | `preferred` se queda en 60 Hz. Comprobado: RGB 4:4:4, FRL a 40 Gbps, sin DSC. 12 bits no caben, y Hyprland no los admite |
| HDR | `cm = "hdr"`, `cm_auto_hdr = 0` | Permanente, para que el televisor no cambie de modo a pantalla completa |
| Luminancias | `min_luminance`, `max_luminance`, `max_avg_luminance` | El EDID no las trae, y Hyprland anunciaba 10 000 nits |
| SDR en HDR | `cm_sdr_eotf = "srgb"`, `sdr_min_luminance = 0`, `sdr_max_luminance = 200` | Al principio se puso 2.2 porque se veía lavado, pero la causa era el rango RGB (§31). En HDR, el `sdr_eotf` del monitor no se usa |
| VRR | `vrr = 3` (a pantalla completa, solo ventanas que se declaran juego o vídeo; desde 2027-01-01, antes `2`) | Con `1`, los grises oscuros cambian al mover y parar el ratón. Con `2`, entraba cualquier ventana, como qimgv (§45). Un juego que no se declare se queda sin VRR: haría falta una regla de ventana con `content` |
| Escala | `1.6` | Tiene que dar píxeles enteros: 1.75 no vale en 4K |
| XWayland | `force_zero_scaling = true` | Nítido, y los juegos ven 4K. Spotify, en Wayland nativo (`spotify-launcher.conf`) |

**Fallo de Hyprland 0.57.2:** al recargar, `CMonitorRule::compare`
(`Hyprland:src/config/shared/monitor/MonitorRule.cpp`) no compara `vrr` ni `sdr_eotf`: si
solo cambia eso, no se aplica. Hay que cambiar a la vez otro campo de la regla o reiniciar
Hyprland. Además, `cm_sdr_eotf` solo se relee al recargar, no con `hyprctl eval`.

### Tema oscuro

- **Preferencia del sistema**: `gsettings set org.gnome.desktop.interface color-scheme
  prefer-dark`, en el módulo `75-dark-theme.sh`. La sirve `xdg-desktop-portal-gtk`, ahora
  explícito en `extra_packages` (antes solo llegaba como dependencia). Basta para Chromium.
- **Qt**: `QT_QPA_PLATFORMTHEME=xdgdesktopportal` en `hyprland.lua` y el paquete `breeze`
  (colores Breeze Dark). Probado con Dolphin, Ark, Qalculate, CopyQ y mpc-qt. Descartados:
  `gtk3` (el de Omarchy; Dolphin sigue claro) y `ColorScheme=BreezeDark` en `kdeglobals`
  (solo Dolphin y Okular).
- **GTK 3**: `gtk-application-prefer-dark-theme=1` en `~/.config/gtk-3.0/settings.ini`.

### Diálogos de abrir y guardar

Los de `xdg-desktop-portal-cosmic`, con iconos y miniaturas; el de GTK 3 solo tiene lista.
`~/.config/xdg-desktop-portal/hyprland-portals.conf` le asigna solo `FileChooser`; el resto
sigue en los portales de Hyprland y GTK. Los usan las aplicaciones Qt (por la variable de
arriba) y Chromium. El de KDE traería buena parte de Plasma.

## 28. Ventanas de Hyprland (2026-12-28)

Decisiones del usuario, en `hyprland.lua` (chezmoi) y probadas en el sistema instalado.

- **Cada ventana nueva, en un escritorio propio a la derecha del actual** (si el actual está
  vacío, se queda en él), a pantalla completa. La regla (`workspace = "emptyn"`) la abre en el
  siguiente hueco y el evento `window.open` la coloca al lado, corriendo los demás con
  `workspace.change_id`. Así nace ya en su escritorio y conserva la pantalla completa. No afecta a las que nacen flotantes ni a las
  modales. A las que hace flotar otra regla sí: esa regla tiene que llevar además
  `workspace = "unset"` e ir después, como la de los diálogos de archivos (§27).
- **`SUPER+TAB`**: la siguiente ventana se abre en mosaico en el escritorio actual. Desactiva
  la regla anterior hasta que se abre una ventana no flotante; pulsado otra vez, lo cancela.
- **`SUPER+Z`**: la ventana activa, a un escritorio nuevo a la derecha.
- **Numeración siempre seguida** (el usuario): al crearse o vaciarse un escritorio se
  renumeran. `SUPER+número` indica, por tanto, la posición y no una aplicación concreta.
- **Al cerrar la última ventana del escritorio actual** se va al de la izquierda, o al de la
  derecha si era el primero (el usuario, 2026-12-29). El lanzador solo sale si no queda otro.
- **Mosaico sin huecos, esquinas redondeadas ni sombra**, pensando en el panel OLED: borde
  de 4 gris oscuro en la activa y negro en las demás, y las inactivas un 15 % más oscuras
  (`dim_inactive`). Una ventana sola no lleva borde (`w[tv1]`). Las flotantes conservan un
  borde de 2 y las esquinas, para distinguirlas de lo que tapan.
- **`binds:scroll_event_delay = 0`**: con los 300 ms por defecto, el segundo toque rápido
  de `SUPER+rueda` no cambia de escritorio y le llega a la aplicación.
- El diálogo de COSMIC no se cierra con `SUPER+C`; sí con `Escape` o «Cancelar».
- **Sin `ALT+TAB`** (el usuario): `SUPER+ALT` muestra los escritorios en uso (§29). Se usó
  unas horas `hyprshell` para ambos, con iconos y sin miniaturas; retirado el mismo día, al
  hacerlo Quickshell. `hyprlauncher` tampoco se instala, y `SUPER+R` queda libre.

## 29. Lanzador en lugar del fondo de escritorio (2026-12-28)

Decisión del usuario, probada en el sistema instalado. Los escritorios vacíos muestran las
aplicaciones, al estilo de GNOME, en vez de un fondo: una fila de favoritas y debajo todas.

- **Propio, con `quickshell`** (`~/.config/quickshell/desktop/shell.qml`, en chezmoi; lo lanza
  `hyprland.lua` con `qs -c desktop`). Descartados `nwg-drawer` y `cosmic-app-library`: solo se
  abren por encima, no pueden ir de fondo. `hyprpaper` sobra y ya no se instala.
- **Uso**: clic para abrir, escribir para buscar (en un escritorio vacío tiene el teclado),
  botón derecho para poner o quitar favoritas. Estas se guardan en
  `~/.local/state/quickshell/`, fuera de chezmoi, porque las reescribe el programa: tras
  reinstalar salen las del `shell.qml`.
- **`SUPER` a secas** lo pone por encima de las ventanas. El atajo es al soltar la tecla, y
  entonces Hyprland 0.57.2 solo envía «released» (`onReleased` en el QML); el segundo
  argumento de `hl.dsp.global` que describe la wiki aún no existe en esa versión.
- **Reloj, bandeja del sistema y ventanas abiertas**: arriba en el centro, arriba a la derecha
  y abajo en el centro. Solo se ven con el lanzador (el usuario): una barra fija marcaría el
  OLED. Sin bandeja, las aplicaciones que se minimizan a ella quedaban invisibles. La
  derecha es solo para las aplicaciones; los botones propios (apagado, luz nocturna,
  mezclador, red, Bluetooth, notificaciones y ajustes) van arriba a la izquierda (el usuario, 2026-12-31). Volumen, red,
  Bluetooth y notificaciones se despliegan debajo de su icono, sin quitar el lanzador (`Panel.qml`, el
  usuario, 2027-01-01); el mezclador con `SUPER+A` sigue saliendo en el centro. Para ir a
  una ventana se cambia antes de escritorio: Hyprland no la enfoca mientras el lanzador tiene
  el teclado.
- **Vista de escritorios** (`SUPER+ALT`, `Overview.qml`): los que están en uso, con miniaturas en vivo
  de tamaño fijo, en filas centradas de cinco. El título del seleccionado, en negrita. Flechas, `Tab`, número o clic. El atajo salta al pulsar `ALT`, no al
  soltarla, para que dé igual qué tecla se suelte antes. La X (solo con el cursor encima) o `Supr` cierran las ventanas de
  un escritorio, sin confirmar, y arrastrando se reordenan.
- **`Spaces.qml`**: Quickshell 0.3.2 no atiende `changeworkspaceid`, y su lista de escritorios
  queda mal al renumerar. Los escritorios se deducen de los datos de cada ventana.
- **Notificaciones** (`Notifications.qml`): hace de servidor, porque no había ninguno. Arriba a
  la derecha; caducan a los 6 s, salvo las críticas, o cuando pida la aplicación. El texto se
  muestra sin interpretar. Con un juego o un vídeo a pantalla completa ni se ven ni suenan, y
  esperan a que termine: por el tipo de contenido que declara la ventana, porque inhibe el reposo
  o por su clase. Comportamiento elegido por el usuario (2026-12-31):
  - Entran deslizándose por la derecha y, al cerrarse, se desvanecen en 250 ms. Una barra fina
    abajo, como en KDE, muestra el tiempo que les queda.
  - No se mueven de su sitio: cada una ocupa el primer hueco libre desde arriba. Hasta cinco; las
    demás esperan.
  - Con el cursor encima se aclaran, no caducan (al salir, su tiempo empieza de cero) y sale una X,
    como la de la vista de escritorios. La X o el botón derecho cierran sin más.
  - Al hacer clic se hunden como un botón. Solo si hay acción, el cursor es una mano y el clic la
    ejecuta y cierra la notificación.
  - Suenan al aparecer, una sola vez si llegan varias juntas: `message-highlight`, de
    `ocean-sound-theme` (elegido por el usuario entre los de Ocean, freedesktop y Oxygen). No, si la
    aplicación lo pide (`suppress-sound`), como el aviso de las capturas, que ya tienen su sonido. Se
    quita con `sonido` en `desktop.conf` (§39).
  - Probado, clics incluidos, en un Hyprland anidado; con un vídeo de mpv, no con un juego.
  - **Historial y «no molestar»** (`NotificationHistory.qml`, el usuario, 2027-01-01), con la campana
    del lanzador. Un punto azul si alguna ha caducado sin que se cerrara ni se pulsara. Con «no
    molestar» solo salen las críticas; las demás van al historial. Las últimas 100, solo en memoria:
    pueden llevar mensajes o códigos, así que no se escriben en disco y se pierden al salir. Fuera
    las que la aplicación marca como pasajeras (`transient`), como el aviso de una captura.
- **Bluetooth** (`BluetoothPanel.qml`, el usuario, 2027-01-01), con `Quickshell.Bluetooth` y sin
  instalar nada: encender, buscar, emparejar, conectar, olvidar y batería. Al emparejar se marca como
  de confianza, para que se conecte solo.
  - No atiende códigos: Quickshell 0.3.2 no hace de agente de BlueZ. Valen mandos, auriculares y
    ratones; un teclado o un móvil que lo exija, con `bluetoothctl`.
  - Probada la búsqueda; **falta** emparejar y conectar un dispositivo.
- **Rueda de ajustes** (el usuario, 2027-01-01): abre `desktop.conf` (§39) con la aplicación predeterminada.
- **Volumen** (`VolumeOsd.qml`): una barra horizontal, centrada en la parte baja, que sale 1,5 s
  al cambiarlo o silenciarlo. También sobre juegos y vídeos; los clics la atraviesan.
- **Mezclador** (`Mixer.qml`, el usuario, 2026-12-30), en lugar de `hyprpwcenter` y sin
  `pavucontrol`: volumen y silencio de las salidas, los micrófonos y cada aplicación con audio
  abierto. Con `SUPER+A` o el altavoz del lanzador, arriba a la izquierda. Con varias salidas (p. ej.
  auriculares USB), un clic en el nombre elige la que se usa, y las aplicaciones se pasan a ella.
  - Fuera: perfiles de la tarjeta (`wpctl set-profile`), llevar una sola aplicación a otra salida
    (`pw-metadata`), el grafo de conexiones y los micrófonos virtuales (`Audio/Source/Virtual`),
    que no aparecen.
  - Probado en el sistema instalado (el usuario, 2026-12-31) y, el cambio de salida, con salidas
    falsas en un PipeWire aparte. `hyprpwcenter` ya no se instala.
- **Estado de la red** (`Network.qml` y `Net.qml`, el usuario, 2026-12-31): conexión, velocidad del
  enlace, a qué está conectada (LLDP), direcciones, DNS y tráfico (bytes, paquetes, descartes y
  errores) de cada tarjeta física. No configura nada. Con el icono de red del lanzador, que
  cambia si no hay conexión.
  - Los datos son de `networkctl --json` (systemd-networkd), `ip -s` y `/sys/class/net`, cada segundo
    con la ventana abierta y cada 5 s con el lanzador a la vista. El módulo `Quickshell.Networking`
    (0.3.2) solo habla con NetworkManager, que no se instala (§8).
  - Botón para desconectar y conectar (el usuario, 2027-01-01): `networkctl down` y `up`. Lo autoriza
    polkit (`org.freedesktop.network1.manage-links`, `auth_admin_keep`), sin regla propia: pide el PIN
    o la llave.
  - **Incidencias** (el usuario, 2027-01-01): un «!» amarillo en el icono, con el motivo en la ventana.
    Enlace por debajo de `velocidad_minima` (`[red]` en `desktop.conf`, §39; 1000 Mb/s) o semidúplex;
    sin IP, puerta de enlace o DNS; y sin salida a internet. Los paquetes descartados no cuentan: los
    hay con la red bien.
  - La salida a internet se comprueba con `http://ping.archlinux.org/nm-check.txt`, la página que Arch
    configura en NetworkManager para lo mismo: cada 60 s, solo con el lanzador o la ventana a la vista,
    y con dos fallos seguidos (10 s entre ellos) antes de avisar. Solo si falla se prueba el router
    (`ping`) y el DNS, para decir cuál es.
- **Capturas de pantalla** (`Screenshot.qml`, el usuario, 2026-12-31), en lugar de `hyprshot`, que
  no tiene sonido, destello ni el nombre de la aplicación. Sin el cursor, con destello y sonido.
  - `Impr Pant`: una región, con la pantalla congelada y su tamaño en píxeles a la vista (también
    clic, la ventana de debajo; `Intro`, toda la pantalla). `CTRL`: toda la pantalla. `CTRL+MAYÚS`:
    la ventana en primer plano, o toda la pantalla si el escritorio está vacío.
  - Se guardan en `~/Imágenes/Screenshots`, en **WebP sin pérdida**, con el nombre
    `2026-12-21 22.02.39-Aplicación.webp`. En una región o en toda la pantalla, el de la
    aplicación que se ve; si hay varias o ninguna, «Desktop». No cuentan las que ocupan menos del 5 %.
  - En EXIF, con `exiv2`: la fecha con su zona horaria y las aplicaciones (`ImageDescription`; si
    hay varias, todas).
  - Al portapapeles van en PNG: pocas aplicaciones aceptan pegar WebP.
  - `grim` captura la pantalla y `ffmpeg` recorta y convierte (comprobado: píxeles idénticos). Una
    4K tarda unos 0,3 s en copiarse y 1,5 s en guardarse; el aviso sale después.
  - Con la pantalla en HDR, los colores SDR salen exactos (medido). **El contenido HDR,
    no**: sale más claro de lo que se ve y, por encima de unos 125 nits, todo blanco (medido con mpv
    y parches de 5 a 1000 nits). Lo convierte Hyprland 0.57.2 al entregar la imagen, sin mapeo de
    tonos (en su código, `TODO HDR -> SDR tonemap`); con `hyprshot` sería igual. Corregido en su rama
    principal después de esa versión (`3773b9cfc5`, `b5abd60ccb` y `705a5d89f3`): **repetir la
    prueba con la siguiente**.
  - Probado en el sistema instalado (el usuario, 2026-12-31). `hyprshot` ya no se instala.
- **Portapapeles** (`Clipboard.qml` y `clipboard-read.sh`, el usuario, 2027-01-01): al copiar o cortar
  suena un clic (`button-pressed`, de `ocean-sound-theme`) y lo copiado sale 1,5 s, centrado y
  al 40 % de la altura. Se ajusta en `[portapapeles]` de `desktop.conf` (§39).
  - Texto: la ventana se adapta a él, hasta 1920×1080 píxeles reales, y acaba en «…» si no cabe. La
    letra, la de Alacritty, es más grande cuanto más corto el texto. Una línea larga primero ensancha la
    ventana, luego reduce la letra (hasta 13 px) y solo entonces se parte.
  - Texto con formato (`text/html`): con sus colores, listas y tablas, hasta donde llega el HTML de Qt. Sin
    imágenes, para no pedirlas a internet.
  - Lo demás, en 600×400: imágenes, ajustadas a la ventana y al 200 % como mucho; ficheros, con icono o
    miniatura, nombre y carpeta (si son varios, los doce primeros).
  - Con el cursor encima no se va hasta que sale; si ya estaba ahí al copiar, solo si se mueve. La
    posición se pregunta a Hyprland mientras está a la vista, para que los clics la atraviesen.
  - «Cortado» solo con ficheros: con lo demás, el portapapeles no lo distingue de copiar.
  - Lo que un gestor de contraseñas marca como secreto (`x-kde-passwordManagerHint`) no se muestra.
    La extensión de Bitwarden no lo marca: en Chromium se reconoce por el origen de la copia
    (`chromium/x-source-url`). Firefox no lo indica, así que ahí **la contraseña se ve** (el usuario lo deja así;
    descartado ocultar todo lo que se copie de Firefox como texto sin formato).
  - **Historial, con `copyq`**: las últimas 200 copias, en disco y sin caducidad. En el sistema instalado, una
    regla suya descarta las de Bitwarden en Chromium, por el mismo origen; las de Firefox se guardan. No está en
    chezmoi (CopyQ reescribe el fichero, §23, regla 2.5) ni en el instalador: se pierde al reinstalar.
    Probado con extensiones de prueba. **Falta** probarlo con Bitwarden.
  - Ni se ve ni suena con un juego o un vídeo a pantalla completa, ni con las capturas, que se siguen
    copiando y ya avisan.
  - Avisa `wl-paste --watch`. Claude Code copia al seleccionar: se quita en `/config`, «Copy on select».
  - Probado en un Hyprland anidado, con el corte de ficheros simulado. **Falta** probar el corte desde Dolphin.
- **Menú de apagado** (`Power.qml`, `PowerMenu.qml`): apagar, reiniciar y suspender, con
  `SUPER+CTRL` en el centro o con el botón del lanzador, arriba a la izquierda. Se abre sin
  nada elegido.
- **Cierre de las aplicaciones, desde Quickshell** (el usuario, 2026-12-30; antes, con
  `hyprshutdown`, que cerraba también Quickshell y obligaba a reabrirlo al cancelar). Al apagar,
  reiniciar o salir (`SUPER+M`), `Power.qml` pide a cada ventana que se cierre y espera sin
  límite; `PowerWait.qml` muestra las que faltan, con «Cancelar» (también `SUPER+CTRL`) y
  «Forzar», que las mata. Un clic lleva a la ventana, y el panel no toma el teclado, para poder
  contestar a las que pregunten si guardar.
  - A un programa que sigue vivo sin ventanas (p. ej. minimizado a la bandeja) se le envía
    SIGTERM a los 2 s. Los que ya no tenían ventana al empezar los cierra systemd.
  - Al terminar llama a `systemctl` sin salir antes de Hyprland; si falla, muestra el error.
  - `SUPER+M` va por IPC (`qs ipc call power logout`): si Quickshell no responde, sale de
    Hyprland sin más.
  - Probado en el sistema instalado (el usuario, 2026-12-30). `hyprshutdown` ya no se instala.
- **Fondo de Hyprland en negro**, sin sus imágenes: asomaban al arrancar y al apagar.
- **Al apagar el televisor** se desconecta el HDMI y los paneles de Quickshell desaparecen sin
  volver con la pantalla. Todos toman la pantalla de `Spaces.screen`, que los crea de nuevo.
  Probado quitando pantallas en un Hyprland anidado.
- **Pantalla completa al abrir**: Hyprland ignora esa petición si el teclado lo tiene un panel
  (`Window.cpp`, `WINDOW_STATE_NO_INITIAL_FOCUS`), y los juegos nacerían en ventana y sin VRR.
  El lanzador suelta el teclado al abrir algo, hasta que sale la ventana o pasan 60 s.
- **OLED**: fondo negro. Los iconos ya no se desvanecen solos (2026-12-31, el usuario): de eso se ocupará el
  salvapantallas.
- **Riesgo**: `quickshell` avisa de que puede fallar si se actualiza Qt y no se recompila (hoy,
  compilado con Qt 6.12.0 y el sistema con 6.12.1). Si se cae, no se reinicia: queda el fondo
  de Hyprland, y `SUPER+Q` sigue abriendo un terminal.
  Visto: fallo de segmentación al cerrarlo (`qs kill`) tras recargar cambios, no en uso.
- **Escritorios**: animación `slide` en vez de `fade`, que transparentaba el fondo al cambiar.
  `SUPER+rueda` es circular y desliza siempre en el mismo sentido; `workspace_wraparound` solo
  se activa durante el salto entre extremos, porque con dos escritorios invierte todos.

## 30. Alacritty (2026-12-28)

Decisiones del usuario, en `~/.config/alacritty/alacritty.toml` (chezmoi) y probadas en el
sistema instalado y en una instalación limpia (2026-12-30).

- **Terminal elegida**: `alacritty`; `cosmic-terminal` ya no se instala.
- **Colores**: Gruvbox oscuro clásico con el fondo `#1f1714` en lugar del suyo (`#282828`):
  rojizo, con el brillo del fondo por defecto (`#181818`) y menos azul, por el panel OLED.
- **Fuente**: JetBrains Mono al tamaño por defecto, 11.25 (`ttf-jetbrains-mono-nerd`, con
  iconos). Alacritty no dibuja ligaduras, y el usuario prefirió renunciar a ellas a cambiar de
  terminal.
- **Historial** de 50 000 líneas (por defecto, 10 000). Sin márgenes, como viene.
- **`Ctrl+C` copia y `Ctrl+V` pega** (el usuario), como en las demás aplicaciones. Con `Shift`
  se envían al programa los originales: `^C` para interrumpir y `^V`. No cambia en los modos vi
  y búsqueda de Alacritty (salvo pegar en la búsqueda).
  En los programas a pantalla completa (micro, vim, less) es al revés, como viene por defecto:
  sin `Shift` llegan al programa. Si no, `Ctrl+C` no llegaba a micro, que no copiaba, y se
  seguía pegando lo anterior.
- **`Ctrl+X` en fish corta** la orden sin ejecutar: la copia y la borra (por defecto solo la
  copia). En `~/.config/fish/conf.d/cut.fish` (chezmoi).
- **fish con la configuración de CachyOS** (2027-01-01, el usuario): `cachyos-fish-config`, como
  en una instalación estándar (`ls` con `eza`, prompt Pure, `man` con `bat`, `!!`...).
- **fish sin saludo**: el de CachyOS ejecuta `fastfetch`. `~/.config/fish/config.fish` (chezmoi)
  carga su configuración, como el del skel, y después redefine `fish_greeting` vacía; en `conf.d`
  no serviría, porque se lee antes. Sustituye a `conf.d/greeting.fish`.
- **Aviso al terminar una orden** con la terminal en segundo plano (2027-01-02, el usuario): lo
  trae `cachyos-fish-config` (*done*). En `config.fish` (chezmoi), a partir de 1 s en lugar de 10
  y sin caducar en lugar de 3 s, como los de Claude Code. El clic no lleva a la ventana.
- **Comandos modernos en fish** (2027-01-01, el usuario), en `config.fish` (chezmoi) y solo en
  sesiones interactivas: fish también lo lee con `fish -c`, en sus scripts y en las órdenes por
  `ssh`. Con alias, los de uso equivalente: `cat` → `bat -pp` y `top` → `btop`. Con abreviaturas,
  que se expanden a la vista (`Ctrl+Espacio` lo evita), los que cambian de opciones o de
  comportamiento: `grep` → `rg` (`-r` es reemplazar, y omite ocultos e ignorados), `find` → `fd`,
  `du` → `dust` y `cd` → `z` (zoxide; puede saltar a otro directorio parecido). `fd`, `zoxide` y
  `dust` van en `extra_packages`; `bat` llega con `cachyos-fish-config`.
  `z` usa las completaciones de `cd` (2027-01-02): con las de zoxide, fish no sugería la carpeta
  al escribir. Se pierde su lista con espacio y tabulador; la misma la da `zi`.
  `cd carpeta` sin barra final no se guarda en el historial (`fish_should_add_to_history`): fish la
  sugería antes que `carpeta/`, y al aceptarla no se podía seguir con la subcarpeta.
- **Editor de la consola: `micro`** (2027-01-01, el usuario). `EDITOR` y `VISUAL` en
  `~/.config/fish/conf.d/editor.fish` (chezmoi): sin ellas, `git commit` y otros buscan `vi` o
  `nano`, que no se instalan. En `conf.d`, y antes por orden alfabético que
  `pixmatic-hyprland.fish`, para que las herede Hyprland. `nano`, `vi` y `vim` son alias de
  `micro` en las sesiones interactivas (`config.fish`).
- **`ttf-firacode-nerd`**: para VS Code, que se configurará más adelante.
- Las dos fuentes van en `extra_packages` y cumplen `ttf-font-nerd`, así que `goverlay` ya no
  trae `otf-atkinsonhyperlegiblemono-nerd` (§8).

## 31. Rango RGB completo por HDMI (2026-12-28)

- **Problema** (lo vio el usuario): el negro no apagaba los píxeles del OLED y las sombras
  salían aclaradas. El televisor espera el rango completo (nivel de negros en «Completo») y
  `amdgpu`, con `Broadcast RGB` en automático, envía el limitado en los modos de vídeo
  estándar (`amdgpu_dm_connector.c`, `rgb_output_is_limited_range`, kernel 7.4).
- **Solución**: `Broadcast RGB = Full`. Hyprland 0.57.2 no tiene opción, y solo puede cambiarlo
  quien controla la pantalla: lo hace `pixmatic-hdmi-full-range.service` con `proptest`
  (paquete `libdrm`), después de Plymouth y antes de la sesión. Hyprland no lo toca después.
  Lo instala el módulo `65-hdmi-range.sh`.
- Descartado poner el televisor en «Limitado»: pierde niveles (877 en vez de 1024 a 10 bits) y
  no valdría para Windows, que envía el completo.
- **Comprobar**: `cat /sys/kernel/debug/dri/*/crtc-0/amdgpu_current_colorspace`, como root, da
  `BT2020_RGB`; con el limitado da un error, porque el kernel no lo reconoce.
- `amdgpu` no va en el initramfs y termina de cargarse después que Plymouth: el script lo
  espera hasta 8 s (unas décimas, en la práctica). Sin esa espera fallaba al arrancar.
- Probado en un arranque real del sistema instalado (el usuario confirma que el negro apaga los
  píxeles), y se conserva al suspender y al apagar el televisor. Falta en una instalación
  limpia.

## 32. Audio: todo por PipeWire al conversor USB (2026-12-29)

Decisiones del usuario, probadas en el sistema instalado y en una instalación limpia (2026-12-30).

- **Cadena**: PC → conversor USB a S/PDIF (SMSL PO100 2024) → coaxial → altavoces Edifier S1000MKII,
  que llevan el DAC y el amplificador. Según su manual, solo admiten PCM a 44,1, 48, 96 y 192 kHz.
- **48 kHz fijos** (`pipewire.conf.d/10-rates.conf`). Se probó a permitir también 44,1, 96 y 192: a
  veces, al cambiar de frecuencia (YouTube a 48, Spotify a 44,1), el sonido tardaba cerca de un
  segundo en salir. PipeWire cambia en menos de 50 ms; el resto se atribuye a que los altavoces se
  resincronizan.
- **Remuestreo a la máxima calidad**, 14 (por defecto, 4), en `client.conf.d` y
  `pipewire-pulse.conf.d`. Solo actúa sobre lo que no viene a 48 kHz.
- **Sin acceso exclusivo** (`wireplumber.conf.d/20-usb-no-exclusive.conf`): PipeWire mantiene el
  conversor siempre abierto, enviando silencio, y no lo cede por D-Bus. Abrirlo por ALSA (`hw:`) da
  «dispositivo ocupado». No es una barrera de seguridad: queda libre si PipeWire se para.
- **Sin audio por HDMI**: `blacklist snd_hda_intel` en `/etc/modprobe.d/pixmatic-no-hdmi-audio.conf`
  (módulo `66-hdmi-audio.sh`). Desactivarlo solo en WirePlumber no bastaba: ALSA seguía mostrando la
  tarjeta. En este equipo solo la usa la gráfica; si se activa el audio de la placa base en la BIOS,
  puede hacer falta quitarlo.
- Los cuatro ficheros de PipeWire y WirePlumber van en `~/.config` (chezmoi).
- **Comprobar**: `aplay -l` solo muestra `SMSL USB AUDIO`, y
  `/proc/asound/card0/pcm0p/sub0/status` dice `RUNNING` sin nada sonando.

## 33. Teclas multimedia (2026-12-29)

Reglas del usuario, en `~/.config/quickshell/desktop/Media.qml` (chezmoi). Antes, `playerctl` sin
indicar aplicación elegía la primera de su lista.

| | Sin `SUPER` | Con `SUPER` |
|---|---|---|
| Suena una | esa | esa |
| Suenan varias, play/pausa | las pausa todas | las pausa todas |
| Suenan varias, pista | la última que sonó, sin navegadores | nada |
| No suena nada | la última que sonó y siga abierta, sin navegadores | la última que sonó, también navegadores |

- **Que suenen varias es siempre un accidente** (el usuario): por eso play lo para todo, y al
  volver a pulsarlo sigue solo la prioritaria.
- Tras pausar un vídeo del navegador, play sin `SUPER` no lo reanuda: va a la última aplicación que
  no sea navegador. El usuario lo prefirió a una excepción.
- **Sonar** es enviar audio a PipeWire, con 2 s de margen entre canciones. Un vídeo silenciado no
  cuenta, ni lo que no se controla por MPRIS (juegos, avisos). Un navegador cuenta como una sola
  aplicación.
- El historial se pierde al reiniciar Quickshell: hasta que algo suene, las teclas no hacen nada.
- `mpv` necesita el paquete `mpv-mpris`.
- Atajos globales de Quickshell (`MediaKeys.qml`, `hyprland.lua`): si se cae, estas teclas no
  funcionan.
- Las reglas están probadas con reproductores simulados.

## 34. `sync-home`: `~/repos` y `~/.claude` en Google Drive (2026-12-29)

Pedido por el usuario (hasta el 2026-12-30, `sync-repos`). `sync-home push` o `pull` copia, en un solo sentido, entre el `$HOME`
y la carpeta `home` del remoto `google-drive` de `rclone`: `repos` y, desde el 2026-12-30, `.claude` y
`.claude.json`.

- El script, en `/usr/local/lib/pixmatic/sync-home`, con enlace en `/usr/local/bin` (como §25). Lo
  pone el instalador.
- Usa `rclone sync` (en local, `rsync --delete`): el destino queda idéntico al origen, y se borra lo que sobre. En Drive, lo
  borrado va a la papelera; en el `$HOME` y en la RAID, no.
- `push`, `pull`, `backup` y `restore` son argumentos, sin `--` (el usuario, 2027-01-01; antes, opciones).
- **`--remote` o `--local`** (el usuario, 2027-01-01), con los cuatro: la copia está en Google Drive o en
  `/mnt/raid/backups/home` (§46). Hay que indicar una: no hay valor por defecto, para no borrar en el sitio
  equivocado. Misma estructura y exclusiones en las dos.
  - La local se hace con `rsync` (el usuario): entre discos locales conserva permisos, enlaces simbólicos y
    enlaces duros, y también copia los cambios que son solo de permisos, que `rclone` no detecta. `cp` y `scp` no
    borran lo que sobra ni tienen exclusiones.
  - Se niega si la RAID no está montada (`nofail`) o falta el directorio, y `pull --local`, si
    falta o está vacío alguno de los tres en la copia.
- Pide confirmación, y una segunda en `pull` si ya hay algo en local. `push` se niega si
  falta o está vacío alguno de los tres: borraría lo de la copia. `--dry-run` solo muestra los cambios.
- Drive no guarda los permisos: tras un `pull`, los ficheros pierden el bit de ejecución. Los
  enlaces simbólicos se guardan como `.rclonelink`, y los documentos de Google se ignoran.
- De `repos`, excluye los directorios de compilación, dependencias y cachés (`target`, `node_modules`, `.venv`,
  `__pycache__`, `.pio`...; lista en el script): no se copian; `push` los borra de la copia
  (`--delete-excluded`) y `pull` no toca los locales. Excepciones que sí se copian: `notis/dist` y `waysaver/tmp`. `build`,
  `dist`, `out` y `tmp`, solo en la raíz de cada proyecto: más adentro pueden ser código fuente
  (`qmk_firmware/lib/chibios/doc/build`). `.git` va siempre entero, y no se tiene en cuenta
  `.gitignore` ni `.git/info/exclude` (decisión del usuario).
- `upstream-src` también se excluye: `clone-upstream-src.sh` lo vuelve a clonar.
- **De `.claude`, excluye el login** (`.credentials.json`) **y lo temporal** (`cache`, `sessions`,
  `daemon`, `shell-snapshots`...), solo en su raíz: los plugins pueden necesitar su `node_modules`.
  Tras reinstalar hay que iniciar sesión. `.claude.json` no lleva tokens (comprobado). Claude Code
  puede estar escribiendo: que un fichero cambie durante la copia no es un error.
- Se sincroniza cada elemento por separado, nunca el `$HOME` entero: un error en los filtros no
  puede borrar nada más.
- **`backup` y `restore`** (el usuario): un solo `home/home.tar.zst` (`push` y `pull` no lo tocan), para uso
  ocasional y para cada reinstalación; `push` y `pull`, para el uso diario. Con decenas de miles
  de ficheros pequeños, bajar uno solo es mucho más rápido. Desatendidos y sin confirmación.
  - Mismas exclusiones, y `tar` sí conserva permisos y enlaces.
  - `zstd -3` (el usuario, 2027-01-01; antes, `-15 --long=27`, que tardaba mucho). Con los datos reales (9,05 GB), solo
    leer y comprimir: `tar` solo, 2 s; `-3`, 4 s y 7,38 GB; `-15 --long=27`, 42 s y 7,09 GB.
  - `backup` sustituye la copia anterior; falla si falta alguno de los tres, o si algún
    fichero de `repos` cambia mientras se lee.
  - `restore` falla si ya existe alguno de los tres. Descomprime en un directorio temporal del `$HOME` y lo
    mueve al final: nada queda a medias.
- **Restauración automática**: módulo `85-home.sh` del primer arranque, con `restore_home` en
  `settings.jsonc`. Por orden, hasta que uno funcione (el usuario, 2027-01-01): `pull --local`, `restore --local`,
  `restore --remote` y `pull --remote`. Tras cualquier error, borra lo que haya quedado a medias y pasa al siguiente; si
  fallan los cuatro, falla la instalación (§23). Por eso exige que al empezar no exista ninguno de los tres.
  - Sin más reintentos: `rclone` ya reintenta por su cuenta.
  - Gana la primera copia que funcione, no la más reciente: antes de reinstalar, `push --local`.
  - `--yes` (solo con `push` y `pull`) quita la confirmación, para usarlo desatendido.
- **El remoto (`~/.config/rclone/rclone.conf`, con el token) tiene que venir de chezmoi**, cifrado y
  con `create_`: rclone reescribe el fichero al renovar el token, así que solo se crea si falta.

## 35. Contenedor único de secretos y certificados personales (2026-12-30)

Decisión del usuario. **`secrets.luks` sustituye a `db.luks` (§18) y a `chezmoi.luks` (§26)** en la
build, el live y el instalador; falta probarlo en una build y en una instalación. Hasta entonces se
conservan los dos antiguos y `chezmoi-key.sh`; `chezmoi.luks` sigue yendo en la ISO, sin uso.

### El contenedor

- **`pixmatic_autoinstall/secrets/secrets.luks`**, ignorado por Git: lleva la identidad de personas y la
  clave de firma, y este repo es público. La copia es la de `~/repos` en Drive (§34) y otra fuera del
  equipo. Se pierde la recuperación desde GitHub que tenía `chezmoi.luks`.
- LUKS2 que solo abren las tres llaves FIDO2, con PIN y toque. Cabecera de 2 MiB, justa para 8 ranuras
  (252 KiB cada una), y 16 MiB de datos: un ext4 sin diario, con un directorio por uso:

  | Directorio | Contenido |
  |---|---|
  | `secureboot/` | `db.key`, `db.pem` y `GUID`, copiados de `db.luks` |
  | `chezmoi/` | `key.txt` (`age`), `chezmoi.pub` y `deploy` (SSH) |
  | `certificates/` | certificados personales, `.p12` con contraseña vacía |
  | `raid/` | `raid0.key`, la clave de la RAID (§46) |

- **`secrets-keys.sh`** inscribe las llaves; **`secrets.sh`** lo abre en `/run/pixmatic-secrets`, lo cierra
  y convierte los `.p12` (`add-p12`). `build.sh` se niega a empezar si está abierto.
- **Al lado, `db.pem`**: hace falta sin abrir el contenedor. Ya no hay `SHA256SUMS`: cambiaría cada vez que se
  abre, y la firma de la ISO comprueba `db.key` contra `db.pem`.
- Si `refind_boot` cambia la `db`, hay que copiarla también aquí.
- **Un toque menos al instalar**: con una llave en `pixmatic-gate` quedan abiertos el disco y
  `secrets.luks`, y el instalador no pide nada. Al firmar la ISO y mientras el live lo tiene abierto, root
  puede leerlo todo.

### Certificados personales

- **En el sistema instalado, en `/var/lib/pixmatic/certificates`** (700, de root). Los pone el instalador si los hay;
  si no, no falla. Los snapshots de `@` también los llevan, como la clave de Secure Boot.
- **Los nombres de fichero pueden llevar datos personales**: no se escriben en el log ni en este repo.
- **Paquete propio `pixmatic-certs`** (2026-12-30), que se instala solo si hay certificados. La clave
  privada no sale de root:
  - `pixmatic-certd`: servicio de root, activado por socket. Enseña los certificados solo al usuario de
    `auth.conf` y firma tras preguntar a polkit (`dev.pixmatic.certificates.sign`), con el PIN o una
    llave (§17). La ventana dice qué programa y qué certificado.
  - `pixmatic-pkcs11.so`: el módulo que cargan los navegadores. Se presenta como un token sin PIN, para
    que no muestren su propia ventana.
  - Firefox lo carga por su política (`/etc/firefox/policies/policies.json`); en Chromium lo registra
    `87-certificates.sh` en el almacén NSS del usuario.
- **Hay 30 segundos para autorizar en Chromium**, y no se puede cambiar. En Firefox, 3 minutos, por la
  política. Si se pasa el tiempo, la autorización ya dada sirve al recargar.
- **Una autorización vale 5 minutos para ese programa y ese certificado**: Firefox firma en cada
  conexión, y una página de prueba con seis imágenes pedía doce autorizaciones. Las simultáneas
  comparten la respuesta, también si se cancela. La recuerda el servicio, no polkit (`_keep`), que no
  distinguiría el certificado.
- **Descartado**: importarlos con `pk12util` en los almacenes NSS (`key4.db`) sin contraseña maestra, porque la
  clave la podría leer cualquier programa del usuario; llevarlos en chezmoi, porque la clave de
  `age` se lee desde la sesión; y `tpm2-pkcs11`, porque exige dar acceso al TPM al usuario.

## 36. Build en un contenedor de Podman sin root (2026-12-30)

Decisión del usuario: no instalar las herramientas de build en el anfitrión y ganar seguridad, sin
trabajar dentro del contenedor. Uso y detalle en [build.md](build.md#contenedor-de-build).

- **Podman sin root, no Distrobox**: Distrobox monta en el contenedor `$HOME`, `/dev` y el sistema del
  anfitrión. Aquí el root del contenedor es un UID sin privilegios fuera, y no ve discos, llaves ni
  `/dev/mapper`.
- **`build.sh` sigue siendo el único comando**, ahora sin `sudo`. Pide `sudo` solo para lo que necesita root
  de verdad: leer la huella del disco, firmar y volcar.
- **La UKI se firma en el anfitrión**: la clave no entra en el contenedor. `mkarchiso` deja la UKI en un
  directorio y espera a que aparezca firmada en otro, que solo puede leer. Se firma una copia que
  el contenedor no puede tocar.
- **La firma también se comprueba en el anfitrión**, con `sbverify`: `sbsigntools` va en `extra_packages`
  (el usuario, 2027-01-01). Hacerlo en un contenedor evitaría ese paquete, pero no ningún `sudo`.
- **La llave se pide al principio** (el usuario, 2026-12-30), para no estar pendiente de la firma. A cambio, la
  clave `db` está en `/run`, legible solo por root, toda la build y no unos segundos. `secrets.luks` se
  cierra enseguida. Un proceso de root (`host-root.sh signer`) la borra al firmar, o si la build termina o se
  interrumpe antes.
- **`build-iso`** (pedido por el usuario): atajo de `build.sh -P cli -d`, con confirmación. Lo pone el instalador
  en `/usr/local/lib/pixmatic/build-iso`, con enlace en `/usr/local/bin` (como §25). Usa el repo de
  `~/repos/CachyOS-Live-ISO`.
- **Contenedor nuevo en cada build**, sin caché de paquetes ni árbol de trabajo que mantener.
- **Tres envoltorios** (`container/`): sin root real no se puede montar `devtmpfs`. `pacstrap` y
  `arch-chroot` van con `-N`, y `unshare`, sin crear otro espacio de usuarios. Dependen de
  `arch-install-scripts`.
- **El `pacman` de CachyOS** en la imagen: el de Arch rechaza los paquetes `x86_64_v3`. Su clave sale del
  llavero del anfitrión.
- **`CAP_SYS_ADMIN` y `/proc` sin máscara**, para los montajes: solo valen dentro del espacio de usuarios
  del contenedor, pero amplían la parte del kernel a su alcance.
- **Límite aceptado**: el anfitrión firma la UKI que le da el contenedor. Un paquete malicioso podría acabar
  en una ISO firmada, igual que antes.

## 37. Bloqueo de pantalla (2026-12-31)

Decisión del usuario: con Quickshell, en lugar de `hyprlock`, para reutilizar la ventana del PIN de
polkit (§17). Protege de quien pasa por delante; con el equipo apagado, protege el cifrado del disco.

- **`Lock.qml`**, en `~/.config/quickshell/desktop` (chezmoi), pero en un proceso aparte (`qs -p`), que
  `hyprland.lua` relanza si se cae. Usa el protocolo de bloqueo de Wayland: Hyprland tapa la sesión y no le
  envía teclas, tampoco si el bloqueo se cae.
- **Cuándo**: `SUPER+L`, «Bloquear» en el menú de apagado, al suspender (retiene la suspensión hasta estar
  bloqueado) y tras un tiempo sin actividad, en `desktop.conf` (§39). Desactivado por ahora
  (`0`, el usuario).
- **`PinPrompt.qml`**, compartido con `Polkit.qml`: pestañas para el PIN y la llave. La tecla que quita el
  salvapantallas no se escribe: con el envío al sexto dígito gastaría un intento del TPM.
- **Servicio de PAM propio**, `pixmatic-lock` (`pixmatic-auth` 0.1.8), con el mismo trato que polkit para cambiar
  de pestaña. Si falta, no se bloquea y avisa: no se podría desbloquear.
- **Al suspender** (el usuario), la pantalla se apaga en 250 ms sobre el escritorio y se bloquea en negro; el
  PIN sale al reanudar.
- **Sin señal al reanudar, una vez de cinco** (2026-12-31): la TV no la recuperó ni apagándola. El sistema
  había vuelto y `amdgpu` no registró ningún error. Sin causa clara: el enlace FRL a 40 Gbps (cable sin
  certificar o driver) es lo más probable. Repetir con el cable certificado.
- **No se apaga solo** (el usuario): de cuidar la OLED se ocupa el salvapantallas.
- **Salvapantallas** (waysaver, §48; rehecho el 2027-01-02, cuando sus temas pasaron de ventanas a capas): se sigue viendo si salta
  el bloqueo, y salta también con la pantalla bloqueada, las veces que haga falta. Hyprland pinta la capa del tema
  (`waysaver-theme`) encima del bloqueo, con la regla `above_lock = 1` de `hyprland.lua`: sin teclas ni clics, y el escritorio
  sigue oculto. Un tema transparente se ve sobre negro.
  - Las teclas y el ratón (también moverlo, desde que waysaver va sin `--ignore-mouse`) llegan a `Lock.qml`, que reinicia `waysaver.service` para quitarlo y mostrar el PIN. También al
    suspender, antes de dejar que el equipo se duerma: si no, taparía el negro.
  - **La regla y `Lock.qml` van juntos**: con la regla y el `Lock.qml` anterior, el tema taparía el PIN.
  - Un tema que abra una ventana propia, en vez de usar la capa, no se ve: negro. Los de `waysaver-themes` usan la capa.
  - El tema `blur`, que no entra en el conjunto `set`, mostraría bloqueado la captura desenfocada del escritorio.
  - Descartado `misc:session_lock_xray`, que pinta todo lo que hay debajo: el escritorio se vería al fallar un tema.
  - Probado en un Hyprland anidado, sin PAM y con `matrix`, `matrix-live` y `set`: en los dos órdenes, repetido, y al suspender
    y reanudar (simulado). Falta en el sistema instalado.
- **Inicio de sesión automático, una vez por arranque** (el usuario): se entra sin PIN porque se acaba de poner
  para abrir el disco. Después, tty1 lo pide: `session/tty1` deja una marca de root en `/run`. Sirve también para
  `SUPER+M`, que antes dejaba una consola abierta. Descartado guardar una clave en memoria: la marca no
  es un secreto.
- **Si Hyprland se cae bloqueado**, `start-hyprland` lo relanza bloqueado, pero en modo seguro, sin
  `hyprland.lua` ni pantalla del PIN. `session/hyprland` quita el modo seguro en ese caso.
- **Probado** en un Hyprland anidado, con un servicio de PIN y un salvapantallas simulados: PIN y llave, caídas de
  ambos, pantalla que se desconecta e inactividad. `test.sh` de `pixmatic-auth`, bien. En el
  sistema instalado (el usuario, 2026-12-31): PIN, llave, suspensión y la ventana de polkit. **Falta** el
  inicio de sesión de tty1 y la caída de Hyprland, en una instalación. `hyprlock` ya no se instala.

## 38. Luz nocturna (2026-12-31)

Decisión del usuario: `hyprsunset`, que tiñe la pantalla entera, encendido y apagado por Quickshell
(`NightLight.qml`, chezmoi) según lo que haya en el escritorio a la vista. Como cada ventana nace en su propio
escritorio (§28), equivale casi siempre a un filtro por aplicación.

- **4000 K, de 21:00 a 7:30**, en `desktop.conf` (§39). El botón del lanzador lo cambia a mano hasta el siguiente
  cambio de horario.
- **Ni en juegos ni en vídeos a pantalla completa**, sean de la aplicación que sean, salvo que se active en
  `desktop.conf` (vuelve 5 s después de
  pausarlos). Un vídeo dentro de una página sí lleva filtro: Hyprland no sabe en qué recuadro está.
- **En todas las aplicaciones menos las de una lista**: Alacritty y VS Code (el usuario).
  Los nombres salen con `qs -c desktop ipc call aplicaciones listar`.
- **Con filtro** también el lanzador (con `SUPER`, sobre cualquier ventana) y los escritorios vacíos.
- **Cambio de golpe y al momento** (el usuario): `render:ctm_animation = 0`. Mientras una ventana recién abierta no
  dice en qué escritorio está, se mantiene lo que hubiera: el suyo parecería vacío y el filtro parpadearía.
- **En un mosaico mixto, filtro en toda la pantalla.** Siguiente paso: que ahí lo haga un shader
  (`decoration:screen_shader`) solo sobre las ventanas que lo piden. Probado en un Hyprland anidado que se puede
  limitar a rectángulos, sin salir en las capturas; falta ver si el tono coincide en HDR.
- **Descartado**: una capa de color de Quickshell, que encendería los negros de la OLED, y los plugins de
  shaders por ventana, que hay que recompilar con cada Hyprland.

## 39. Ajustes del escritorio en un solo fichero (2026-12-31)

Decisión del usuario: `~/.config/desktop.conf` (chezmoi), con lo que se cambia a menudo y estaba repartido por
varios ficheros: pantalla, bloqueo, luz nocturna, capturas, notificaciones, portapapeles, red, ventanas y aplicaciones. El
salvapantallas se configura aparte (§48).

- **Formato TOML**, aunque se llame `.conf` (el usuario), porque lo leen Quickshell (`Settings.qml`) y Hyprland (`hyprland.lua`), admite comentarios y se escribe a
  mano. Cada uno lleva su lector, solo de la parte sencilla: secciones, textos, números, `true`/`false` y listas
  en una línea.
- **Se aplica al guardar**: Quickshell vigila el fichero y recarga Hyprland si cambia algo suyo.
- **Lo que falta o está mal toma el valor por defecto**, con un aviso que dice la línea.
- **El modo de pantalla se comprueba antes** contra los que anuncia la tele, porque Hyprland intentaría también los
  demás y podría dejarla sin imagen. El último válido queda en `~/.local/state/desktop-mode`, que es el que usa
  `hyprland.lua`.
- **Aplicaciones predeterminadas**, en `[abrir_con]`: cada una con su lista de categorías MIME (`image/*`), tipos
  (`text/html`) y extensiones (`pdf`); manda lo más concreto (el usuario; descartados grupos con nombre propio).
  `Apps.qml` lo traduce a tipos MIME en `~/.config/hyprland-mimeapps.list`, que en Hyprland manda sobre
  `mimeapps.list`, el que reescriben las aplicaciones. No va en chezmoi: se genera al entrar. `SUPER+E` abre la
  de carpetas.
- **`~/.config/menus/applications.menu`** (chezmoi), con todas las aplicaciones: sin él, «Otra aplicación…» de Dolphin
  sale vacío, porque ese menú lo trae Plasma.

## 40. Chromium (2026-12-31)

Decisiones del usuario.

- **Políticas del sistema**, en `/etc/chromium/policies/managed/pixmatic.json`, que escribe el módulo
  `70-chromium.sh` del primer arranque (§23). Obligatorias por defecto; `chrome://policy` muestra las aplicadas.
- **Extensiones**: Bitwarden, uBlock Origin Lite, Checker Plus for Gmail, Cesturefy, Dark Reader, Tampermonkey y los
  Speeder de HBO Max, Prime Video y Disney+. Con `normal_installed`: se instalan solas y se pueden desactivar.
  Descartado `force_installed`, que no deja. Fijadas en la barra (`default_pinned`): Bitwarden, uBlock Origin Lite,
  Checker Plus y Dark Reader.
- **Pestañas verticales y ocultas**, que se expanden al pasar el ratón. Sin `chrome://flags`: ya es un ajuste normal, y
  expandirse viene activado. No hay política conocida, así que va en `/usr/lib/chromium/initial_preferences`, fuera de `/etc`
  porque Chromium solo lo lee junto al binario. Solo vale para perfiles nuevos; `--headless` lo ignora.
- **Más políticas**: Google como buscador, fijado (así no lo pregunta en el primer inicio); restaurar las pestañas al
  abrir; botón de página de inicio; preguntar dónde guardar cada descarga; nada en segundo plano al cerrar; sin DNS
  seguro; sin gestor de contraseñas (Bitwarden) ni aviso de contraseñas inseguras.
- **Notificaciones**: ninguna web puede enviarlas ni pedir permiso, salvo las de `google.com`, `google.es` y `youtube.com`.
- **Sin telemetría, IA ni autocompletado** de direcciones, tarjetas y demás datos. La IA, función a función:
  `GenAiDefaultSettings`, que las cubre todas, solo se admite desde la nube de Google. Al actualizar Chromium pueden aparecer
  otras nuevas.
- **Sin alertas de problemas de rendimiento**: tampoco hay política conocida. Va en `~/.config/chromium/Local State`, creado
  antes del primer inicio y solo si no existe. No va en chezmoi: Chromium lo reescribe (§23, regla 2.5).
- **El perfil se llama como el usuario**, también por `Local State`. Con políticas, el asistente del primer inicio lo llamaría
  «Trabajo»: se da por terminado con `browser.first_run_finished`. `initial_preferences` se sigue aplicando.
- **Sin almacén de claves**: `--password-store=basic` en `~/.config/chromium-flags.conf` (chezmoi). Las cookies se cifran con una
  clave fija y conocida: en reposo las protege el LUKS2. Fijado, para que instalar uno para otro programa no cambie el de Chromium.
- **uBlock Origin Lite, sin filtrar por defecto**: solo en las webs donde el usuario lo active, desde su botón. Por política
  (`3rdparty`, `defaultFiltering: none`), que se vuelve a aplicar al abrir; las webs activadas se conservan. Probado.
- **Gestos y menú contextual** (2027-01-01): en Linux, Chromium abre el menú al pulsar el botón derecho, y Cesturefy lo anula
  salvo con doble clic. En chezmoi: `--blink-settings=showContextMenuOnMouseUp=true`, que lo abre al soltar, y una extensión
  propia sin empaquetar (`~/.local/share/chromium-extensions/gesture-menu`), que lo anula tras un gesto. Es un ajuste interno:
  puede desaparecer al actualizar. Descartados un script de Tampermonkey (exige un permiso a mano) e instalarla por
  política (exige una clave de firma). Probado por el usuario en el sistema instalado (2027-01-01).
- **A mano, una vez**: en Tampermonkey, activar «Permitir secuencias de comandos de usuario»; iniciar sesión en
  Bitwarden y Checker Plus.
- **Al instalarse abren seis pestañas de bienvenida.** `DoNotOpenWebsiteOnInstall`, la política de Checker Plus
  para no abrir la suya, no tuvo efecto en la prueba.
- **Certificados**: aparte, en §35. `AutoSelectCertificateForUrls` queda fuera: el filtro llevaría datos personales.
- **Probado** en Chromium 159 con un perfil temporal y `/etc` simulado: se instalan las nueve, y una desactivada sigue
  así al reiniciar. Aplicado en el sistema instalado (2026-12-31). **Falta** en una instalación.

## 41. Firefox (2026-12-31)

Decisiones del usuario. La cuenta de Firefox ya trae al iniciar sesión buena parte de los ajustes, las
extensiones y los marcadores: aquí va solo lo que no sincroniza.

- **Políticas**, en `/etc/firefox/policies/policies.json`, desde el módulo `71-firefox.sh`; `about:policies` muestra las aplicadas.
  Firefox solo lee ese fichero, que es de `pixmatic-certs` (§35): el módulo añade lo suyo a lo que haya.
- **Botón de página de inicio**, visible.
- **Dos contenedores en lugar de los cuatro de serie**: «Account 2» (azul) y «No account» (amarillo). Solo al crear el perfil.
- **Sin la extensión Multi-Account Containers**: los contenedores son nativos desde Firefox 153. Abrir siempre una web en el suyo
  también, pero en la 162 viene desactivado (`privacy.containers.switchDuringNavigation.enabled`).
- **Pestañas verticales** que se expanden al pasar el ratón; se pueden cambiar en Ajustes.
- **DuckDuckGo como único buscador.** Los demás se quitan por su nombre, que depende del idioma y de la región: si Firefox añade
  otro, hay que ponerlo en la lista.
- **Sin gestor de contraseñas** (2027-01-02): van en Bitwarden. La cuenta sincroniza ese ajuste, así que puede llegar a otros equipos.
- **Fijadas en la barra**: uBlock Origin, Dark Reader y Bitwarden (2027-01-02). La cuenta no sincroniza la barra. Por política, sin
  instalarlas: solo dice dónde va el botón al llegar la extensión, y se puede mover.
- **Notificaciones**: ninguna web puede enviarlas ni pedir permiso, sin excepciones (a diferencia de Chromium, §40).
- **Sin DNS seguro, telemetría, estudios ni IA.** Firefox cuenta el traductor como IA: se queda, pero sin ofrecerse solo.
- **Probado** en Firefox 162 con un perfil temporal y `/etc` simulado. **Falta** en una instalación.

## 42. Sin carpeta Escritorio (2026-12-31)

Decisión del usuario: no hay iconos en el fondo, así que `~/Escritorio` sobra.

- La crea `xdg-user-dirs.service` al entrar por primera vez en la sesión gráfica, no el instalador. El módulo
  `76-user-dirs.sh` apunta antes `XDG_DESKTOP_DIR` a `$HOME`, y así no llega a existir. Es la forma prevista de
  desactivar una carpeta, y el servicio la respeta en los inicios siguientes. Las demás las crea ya el módulo, porque
  Dolphin guarda en ellas sus vistas (§43).
- **No basta con quitarla de `/etc/xdg/user-dirs.defaults`**: sin valor, las aplicaciones usan `~/Desktop`.
- **Efectos**: lo que un programa quiera dejar en el escritorio (p. ej. accesos directos de Steam o Wine) irá a
  `$HOME`. El panel Lugares de Dolphin mostraría «Escritorio» apuntando ahí: se quita en §43.
- **Probado** con un `$HOME` temporal y aplicado en el sistema instalado (2026-12-31). **Falta** en una instalación.

## 43. Dolphin (2026-12-31)

Decisiones del usuario. Lo configura el módulo `77-dolphin.sh`.

- **Panel Lugares con `~/repos`, como «Repositorios», y sin «Escritorio»** (§42). No hay un ajuste para no mostrarlo: Dolphin lo pone al crear
  `~/.local/share/user-places.xbel`. El módulo crea antes ese fichero, solo con la carpeta personal y `~/repos`; Dolphin añade las demás
  entradas de serie, pero no esa. No va en chezmoi: Dolphin lo reescribe (§23, regla 2.5).
- **Vista general, la de serie** (iconos, por nombre), y **cada carpeta recuerda la suya**: `GlobalViewProps=false`, en
  `/etc/xdg/dolphinrc`, que el usuario puede cambiar desde Dolphin (lo suyo va en `~/.config/dolphinrc` y manda).
- **Vistas propias**, solo con lo que cambia; las subcarpetas no las heredan:

  | Carpeta | Vista |
  |---|---|
  | `$HOME` | con ficheros ocultos |
  | Imágenes y Vídeos | lo más reciente primero (fecha de modificación), con las carpetas delante, e iconos de 192 px (de serie, 64) |
  | Descargas | agrupada por tipo y, en cada grupo, lo más reciente primero. De serie, Dolphin la agrupa por fecha |

- **Se guardan en un atributo extendido** de cada carpeta (`user.kde.fm.viewproperties#1`), con `setfattr`, que es donde las guarda
  Dolphin. No en chezmoi, que no copia atributos, ni en ficheros `.directory`. Son valores iniciales: se cambian desde Dolphin.
- **Con fecha futura** (2099): en su primer inicio, Dolphin da por caducadas las vistas anteriores, y Descargas volvería a la de serie.
- **Sin Baloo**, el indexador de KDE, que en Hyprland no arranca: «Modificado hoy» y «Modificado ayer» salían vacías en Lugares. El módulo pone
  `withBaloo` en el mismo `user-places.xbel`: Dolphin las da por añadidas y no crea ni la sección, Recientes. Marcarla como oculta no
  sirve, porque al completar el fichero la vuelve a mostrar; en el sistema instalado, ya completo, sí. Tampoco hay columnas de artista, álbum o duración.
- **Dispositivos, sin `cachyos-luks` ni la partición interna con esta ISO** (`COS_*`, `build.sh -d`; en un USB sí sale): regla de udev
  `/etc/udev/rules.d/90-pixmatic-udisks.rules`, por etiqueta, con `UDISKS_IGNORE`. Vale para cualquier programa que use udisks2.
  `cachyos-luks` es el sistema, que ya sale abierto como «Unidad interna». Las ESP ya las oculta udisks2.
- **`raid0-luks` se queda, como «RAID0»** (el usuario; desde 2027-01-01 se oculta, y «RAID0» es su contenido, §46): `UDISKS_NAME` en la misma regla, sin tocar la etiqueta del disco. Se queda porque se desbloqueará al arrancar. Entonces saldrán dos, como con el sistema: esa y su
  contenido, y se podrá ocultar igual. Hoy no se abre desde Dolphin, que se queda esperando: la clave la pide `soliduiserver`, de
  Plasma. Lo mismo pasaría con un USB cifrado.
- **La partición de Windows, como «Windows 11»** (el usuario), en lugar de «Basic data partition», también con `UDISKS_NAME`. Se
  reconoce por ser NTFS, interna y de tipo «datos básicos», no por su UUID, que cambiaría al reinstalar Windows. Al pulsarla se
  monta en lectura y escritura (`ntfs3`): sin cambios de momento.
- **Probado** en Dolphin 26.12.0 con un `$HOME` temporal, abriéndolo varias veces, salvo el tamaño de los iconos. Aplicado en el
  sistema instalado (2026-12-31), con `GlobalViewProps` en `~/.config/dolphinrc`. **Falta** en una instalación.
- **Fallo en la instalación de 2027-01-01**: `as_user install … /dev/stdin <<EOF` da «Permission denied», porque el usuario no puede
  volver a abrir un stdin creado por root, y el primer arranque se detuvo ahí. Ahora el fichero lo crea root, con `-o` y `-g`. En los
  módulos, para escribir como el usuario: eso, o `as_user tee`, que no abre `/dev/stdin`.

## 44. `save-config`: guardar los dotfiles (2026-12-31)

Pedido por el usuario. `save-config -m "mensaje" [--add fichero]...` lleva al repo de chezmoi los ficheros de `$HOME`
que han cambiado y los nuevos de `--add` (ruta relativa a `~/`), y hace commit y push. Lo pone el instalador en
`/usr/local/lib/pixmatic/save-config`, con enlace en `/usr/local/bin` (como §25).

- **Solo lo modificado en `$HOME`**. Si lo que ha cambiado es el repo, `chezmoi re-add` sin argumentos lo desharía con la
  versión antigua de `$HOME`. Si han cambiado los dos, se detiene.
- **El commit incluye también lo editado directamente en el repo** de chezmoi, aunque no se haya aplicado.
- **Sin secretos en claro**: `chezmoi re-add` solo avisa, así que antes se comprueba con `chezmoi add --dry-run
  --secrets=error` (sin `--force`, que anula el error) y no se guarda nada. Los ya cifrados se vuelven a cifrar.
- **Lo borrado en `$HOME` no se borra del repo**, y las plantillas no se actualizan: solo avisa.
- Si falla el push, el commit queda hecho; al repetir la orden, se sube.

## 45. qimgv (2027-01-01)

Visor predeterminado para todas las imágenes (`image/*` en `desktop.conf`, §39), salvo DjVu, que no admite y abre Okular. Lo
configura el módulo `78-qimgv.sh`.

- **Valores por defecto en `/etc/xdg/qimgv/qimgv.conf`**, que qimgv solo lee. Lo que se cambie desde sus ajustes va en
  `~/.config/qimgv/qimgv.conf` y manda. Ese no va en chezmoi: qimgv lo reescribe (§23, regla 2.5).
- **`jxlAnimation=true`**: de serie, no abre los JPEG XL animados.
- **Las imágenes pequeñas se amplían hasta llenar la ventana, al 200 % como mucho** (el usuario): `expandImage=true` y
  `expandLimit=2`. Son píxeles reales, sin contar la escala de Hyprland. qimgv no admite reglas por tamaño, y el tope es entero:
  `1.5` lo lee como 0, sin tope.
- **La rueda cambia el zoom** hacia el cursor y **Ctrl+rueda, la imagen**: hacia arriba, la siguiente (el usuario). También, las
  flechas y los botones laterales. `zoomStep`, de 0.01 a 0.5, es el paso: 0.2, el de serie.
- **En español, a pantalla completa, sin los vídeos de la carpeta y con calidad 100 al guardar JPG** (el usuario). Sin
  `openInFullscreen`, llena la pantalla solo si es la única ventana del espacio: es cosa de Hyprland (`fullscreen_on_one_column`).
- **Indicador de zoom siempre visible**, salvo al 100 %. Sale abajo a la izquierda, sin opción de moverlo.
- **Filtro de escalado, el de serie** (`scalingFilter=3`, cúbico). Solo se usa al reducir: por debajo del 50 % promedia por área y
  enfoca un poco. El 4 solo añade enfoque entre el 50 y el 100 %. Al ampliar, siempre bilineal, sin opción de cambiarlo.
- **Los atajos son una sola lista**, que sustituye a la de serie entera. Al pasar a otra versión, qimgv la copia a `$HOME`, y desde
  entonces no vale la de `/etc`.
- **Limitaciones**: los SVG se convierten a mapa de bits a su tamaño original (borrosos al ampliar) y, si son animados, salen
  fijos, como los PNG animados. Tampoco admite DWG, DXF, WMF ni EMF, ni JPEG XR sin `jxrlib`.
- **Probado** en `1.0.2.r190.g3127a2d`, sin pantalla y con carpetas temporales. Aplicado en el sistema instalado (2027-01-01).
  **Falta** en una instalación.

## 46. RAID0 de datos, abierta al arrancar (2027-01-01)

Decisión del usuario. El sistema instalado abre la RAID0 (`raid0-luks`, XFS) con una clave propia y la monta en `/mnt/raid`.
La crea `raid-setup.sh` de `refind_boot`; el instalador no la abre, no la formatea ni toca su cabecera.

- **Clave**: 64 bytes aleatorios (512 bits, como la clave maestra de AES-256-XTS), en `secrets.luks` (`raid/raid0.key`, §35). Se
  crea una sola vez y vale para todas las reinstalaciones. Su ranura usa PBKDF2 con 1000 iteraciones, como las FIDO2 de
  `systemd-cryptenroll`: con una clave aleatoria, Argon2 solo retrasaría el arranque.
- **En el sistema instalado, `/var/lib/pixmatic/raid0.key`** (600, de root), con la ruta en `/etc/crypttab`. No en
  `/etc/cryptsetup-keys.d`, que versiona etckeeper, ni con un enlace ahí, que no hace falta. Los snapshots de `@` también la llevan.
- **Si falta la clave en `secrets.luks` o no mide 64 bytes, el instalador se detiene** antes de formatear. Que abra la RAID no
  lo comprueba. `test-keys.sh` pone una inventada.
- **`/etc/crypttab` con `nofail` y unidad `mnt-raid.mount`** con `noatime,nofail`: si falta la RAID, el sistema arranca sin
  esperarla. El UUID es el fijo de `raid-setup.sh`. TRIM, con `fstrim.timer`: XFS no tiene discard asíncrono.
- **La raíz del XFS es de root** (755), para mezclar directorios de root y del usuario (UID 1000, el mismo en cada instalación):
  los de root, en la raíz, no dentro de los del usuario. Los propietarios quedan en el propio XFS, así que se conservan al reinstalar.
- **Papelera del usuario, `/mnt/raid/.Trash-1000`** (700), creada a mano una vez: en una raíz de root, los programas no pueden
  crearla, y lo borrado se copiaría a la de `$HOME`.
- **Dolphin**: se oculta `raid0-luks` y su contenido sale como «RAID0» (§43).
- **Al regenerar la RAID, o restaurar una copia de su cabecera sin esta ranura**, hay que volver a añadirla con la misma clave,
  con la RAID y una llave conectadas; y, si se ha regenerado, con ella montada, volver a crear la papelera y el directorio de copias:

  ```bash
  ./pixmatic_autoinstall/secrets.sh open
  sudo cryptsetup luksAddKey --token-only --token-type systemd-fido2 --pbkdf pbkdf2 --hash sha512 \
      --pbkdf-force-iterations 1000 /dev/disk/by-uuid/6bf4e741-ea16-43e1-9515-1b1ff155516d \
      /run/pixmatic-secrets/raid/raid0.key
  ./pixmatic_autoinstall/secrets.sh close
  sudo install -d -m700 -o 1000 -g 1000 /mnt/raid/.Trash-1000
  sudo install -d /mnt/raid/backups
  sudo install -d -m700 -o 1000 -g 1000 /mnt/raid/backups/home   # sync-home --local (§34)
  ```

## 47. Gestos del ratón en los navegadores (2027-01-01)

Decisión del usuario: que Gesturefy (Firefox) y Cesturefy (Chromium) tengan sus gestos al instalarse, aunque lleguen después.

- **Un solo fichero para los dos**, `~/.config/mouse-gestures.json` (chezmoi): la copia de seguridad de Gesturefy. El formato es
  común. Si se cambia un gesto, hay que exportarlo otra vez.
- **Módulo `82-gestures.sh`**, tras chezmoi. Solo escribe ficheros: no abre los navegadores ni usa la red.
  - Chromium: el LevelDB de Cesturefy en el perfil, antes de que exista.
  - Firefox: un perfil vacío y predeterminado, con los gestos en el formato antiguo (`browser-extension-data`), que Firefox importa al
    instalar la extensión, y el permiso para reabrir pestañas.
- **Excepción a §23, regla 4** (el usuario): no comprueba el resultado. Si algo cambia en los navegadores, salen los gestos de serie.
- **`extensions.webextensions.keepStorageOnUninstall`**, por política (§41): sin él, Firefox no importa nada en una instalación nueva.
  A cambio, los datos de las extensiones se quedan en el perfil al desinstalarlas.
- **En Chromium, reabrir pestaña e ir arriba** necesitan permisos opcionales, que no se pueden conceder antes de instalar la
  extensión. Descartado abrir Chromium en el primer arranque para ponerlos después.
- **Probado** en perfiles temporales: los diez gestos en los dos. **Falta** en una instalación.

## 48. Salvapantallas: waysaver (2027-01-02)

Decisión del usuario. `waysaver` y `waysaver-themes`, del proyecto `~/repos/waysaver`. Como aún no están en el AUR ni en ningún
repo, los compila `build.sh`, van en la ISO y los instala el instalador.

- **La receta es la del propio proyecto** (`packaging/aur`), leída en cada build: `waysaver=../waysaver/packaging/aur` en
  `packages.local`. Sin copia aquí, que quedaría atrás. Da los dos paquetes.
- **Se compila la versión publicada que diga la receta**, que baja de GitHub con su suma, no el árbol de trabajo: los cambios de
  `~/repos/waysaver` no llegan a la ISO hasta publicar una versión y actualizar la receta. La build necesita ese clon.
- **Para x86-64-v3**: el `makepkg.conf` de CachyOS compila para la CPU que construye. `build.sh` lo cambia para todos los
  paquetes propios. La imagen del contenedor lleva `rust` y `dbus`.
- **El instalador los instala con `pacman -U`** tras el `pacstrap`, como `pixmatic-auth` (§17), y antes de formatear comprueba que
  sus dependencias se pueden resolver. Las de los temas (WebKitGTK, VTE…) salen de los repos.
- **`clock`, `pipes` y `bonsai`** no necesitan otros programas desde la `1.0.0-beta.3`.
- **Servicio de usuario**, que arranca con `graphical-session.target`. Lo habilita `30-services.sh` con `systemctl --global`, que
  solo escribe en `/etc/systemd/user` y no necesita una sesión abierta.
- **Configuración, en chezmoi** (el usuario): el tiempo, la resolución, los FPS y el brillo, en
  `~/.config/systemd/user/waysaver.service.d/override.conf` (sin `--ignore-mouse`: mover el ratón lo quita), y el conjunto de temas, en `~/.config/waysaver/sets/set.toml`. Sin
  el primero valen los del paquete: 120 s, 1080 y 30 FPS.
- **Fuera de `desktop.conf` (§39)**, por ahora: el usuario quitó su sección `[salvapantallas]`, que no tenía efecto.
- **Probado** (2027-01-02): compilación en el contenedor de build, dependencias contra los repos, e instalación de los dos y
  activación del servicio en un contenedor. **Falta** en una build completa y en una instalación.
