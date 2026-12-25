# Impacto de `cachyos-calamares` 3.4.2-10 en las auditorías

La ISO de upstream deja `cachyos-calamares-staging` y vuelve a
**`cachyos-calamares`** (`d7a345e` y `5ccdc32`, 2026-11-20; en `pixmatic_iso`
desde el merge `757e7b5`, 2026-12-14). Este documento recoge las diferencias
con lo auditado (`cachyos-staging` `42a91ab23`). **No sustituye a las
auditorías**: es la lista de deltas para leerlas.

## Versiones

| | Auditado | Lo que instala hoy la ISO oficial |
|---|---|---|
| Paquete | `cachyos-calamares-staging` 3.4.2-3 | **`cachyos-calamares` 3.4.2-10** (compilado el 2026-11-24 13:32 CET) |
| Rama | `cachyos-staging` `42a91ab23` (2026-11-15) | **`cachyos` `37bda3156`** (2026-11-24) |
| PKGBUILD | `pkgbuilds:cachyos-calamares-staging/` `a7b3058` | `pkgbuilds:cachyos-calamares/` `3a5a8b4` (`#branch=cachyos`, sin commit fijo) |

- El commit es deducido: es el último de la rama anterior a la compilación
  (el siguiente, `2462d7a61`, es de las 16:22 de ese día). La configuración
  se ha comprobado además en el contenido del paquete publicado.
- **Las ramas se han reunificado**: `cachyos` parte de la punta de
  `cachyos-staging` (`255a96ed1`) y añade lo que solo tenía `cachyos-dev`
  (greetd, *handheld*, usuario antes de los paquetes). Todos los commits de lo
  auditado siguen presentes. `cachyos-staging` se reescribió (force-push):
  `42a91ab23` ya no está en la rama remota.
- `netinstall.yaml` se sigue descargando de la rama `cachyos` al instalar
  (`src/modules/netinstall/netinstall.conf:9`), así que manda su HEAD
  (`8e5e818ee`, 2026-12-18), no la copia del paquete.

Rutas y líneas: relativas a `cachyos-calamares` en `37bda3156`; `iso:` = este
repo, `master` `8881bd4`.

## Cambios en la instalación base

| Tema | Auditado | 3.4.2-10 | Cita | Cal § |
|---|---|---|---|---|
| Orden de `users` | tras `initcpio` | **tras `machineid`**, antes de `packages@online`: el usuario se crea sin los ficheros de skel de los paquetes de netinstall, que llegan con la recopia de `/etc/skel` | `settings_online.conf:102-103` | 9, 29 |
| Tipo GPT de la raíz | `0FC63DAF…` (genérico) | **`4F68BCE3…`** (`SD_GPT_ROOT_X86_64`) en UEFI: cierra R12 | `src/modules/partition/core/PartitionLayout.cpp:360-364` | 1 |
| `loader.conf` | `console-mode keep` | `console-mode max` | `src/modules/bootloader/bootloader.conf:30` | 26 |
| `plymouthd.conf` | descomentaba `#[Daemon]` además de tocar `[Daemon]`: dos secciones | solo toca `[Daemon]`: **una sección** (el fichero del paquete la trae comentada; la crea `plymouth-set-default-theme`) [deducido] | `src/modules/plymouthcfg/main.py:91` | 18 |
| `dmcheck`: origen | `/usr/local/bin/dmcheck` del live | `/etc/calamares/scripts/dmcheck` del paquete (upstream lo borra de la ISO en `8881bd4`) | `src/modules/shellprocess/shellprocess.conf:97-99` | 7, 29 |
| `dmcheck`: detección | `pacman -Qs` (casa por descripción) | `pacman -Q` (nombre exacto): **desaparecen el enlace roto `ly@tty2.service` y la pérdida de `getty@tty2`** | `src/scripts/dmcheck` | 29 |
| `arch-update-tray.service` | activado con `--global` | quitado (va por autostart XDG); no estaba instalado | `src/modules/services-systemd/services-systemd.conf` | 28 |
| Kernels | en `pacstrap.conf` | en `pacstrap/main.py` según plataforma; mismos paquetes en escritorio | `src/modules/pacstrap/main.py:94-98` | 7 |
| Plataforma | — | se lee de `/etc/edition-tag` del live (`desktop`/`handheld`) y filtra grupos, bootloaders y escritorios; sin efecto en escritorio | `src/libcalamares/utils/System.cpp:292` | — |
| netinstall | incluye `shelly` | **sin `shelly`** (solo en el HEAD de la rama, `8e5e818ee`; la copia del paquete aún lo trae) | `netinstall.yaml` | 14 |

Comparadas por script, el resto de listas que replicamos (*CachyOS Packages*,
*shell configuration*, *Base-devel + Common packages*, *Plymouth*, *Firefox*,
impresión) no cambian.

`shellprocess@before`, que llama a `/usr/local/bin/removeun` (borrado de la
ISO en `8881bd4`), solo está en `settings_offline.conf`; la ISO usa siempre
`settings_online.conf` (`iso:archiso/airootfs/usr/local/bin/calamares-online.sh:22`),
así que ese borrado no rompe la instalación oficial.

## Cambios con Hyprland

Vuelve lo que tenía `cachyos-dev`:

| Tema | Auditado | 3.4.2-10 | Cita |
|---|---|---|---|
| Grupo | `hyprland dolphin kitty sddm cachyos-hypr-noctalia` | `hyprland dolphin kitty` **`noctalia-greeter`** `cachyos-hypr-noctalia` (`greetd` entra como dependencia) | `src/modules/netinstall/netinstall.yaml:612-632` |
| `displaymanager` | escribe `/etc/sddm.conf` | configura greetd: `/etc/greetd/environments` y `config.toml` con `agreety` | `src/modules/displaymanager/displaymanager.conf:17`, `main.py:882-979` |
| `shellprocess@greetd` | no existe | copia `/usr/share/noctalia-greeter/config.toml` a `/etc/greetd/`, ajusta el usuario `greeter` y los permisos | `src/modules/shellprocess/shellprocess_greetd.conf`, `settings_online.conf:125` |
| `display-manager.service` | → `sddm.service` | → `greetd.service` | `src/scripts/dmcheck` |
| Dotfiles | los copia `useradd -m` | llegan por la recopia de `/etc/skel` (el usuario ya existe) | `src/modules/shellprocess/shellprocess.conf` |
| Seguridad | `allow_empty_password = true` inerte | **vuelve a tener efecto** en el greeter | [anexo](anexo-hyprland-calamares.md), hallazgo 3 |

Consecuencia para la comparación: los dos oficiales **dejan de coincidir** en
el display manager (NCI `0.13.0` sigue con SDDM).

## Qué supone para nuestro instalador

Ninguna decisión queda contradicha:

- **Tipo GPT de la raíz** y **sin `ly@tty2` roto**: Calamares pasa a hacer lo
  que ya habíamos decidido.
- **Usuario tras los paquetes**: seguimos la forma de NCI. Respecto a
  Calamares vuelve a ser una desviación deliberada, con el mismo resultado
  (`useradd -m` copia el skel completo y no hace falta recopia).
- **Display manager**: no instalamos ninguno (decisiones §7); da igual SDDM
  que greetd.
- **`console-mode`**: no nos afecta, no hay systemd-boot en el sistema.

`settings.jsonc` no se toca (2026-12-25): el sistema ya se aparta de la
réplica de Calamares y no usa greeter, así que no se siguen los cambios de
netinstall en `shelly` (retirado) ni en el grupo *Hyprland* (`sddm` →
`noctalia-greeter`). Los tres están o estarían a `false`.

## Qué viene después

- `cachyos-calamares-next` 3.4.2-15 compila `cachyos-dev` (`72ff222af`,
  2026-12-24), que ya incluye todo lo anterior y añade, entre otros:
  `cachyos-recovery` por defecto (`7c7555b59`), sin `phonon` ni `vlc-plugins`
  (`32c7888d5`) y particiones LUKS alineadas a 4K (`27ec03c83`).
- El PKGBUILD `cachyos-calamares/` genera ahora el paquete `-next`
  (`4eff11c`, 2026-12-24).
- NCI: el repo `cachyos` sirve ya `0.13.1-1` (`cachyos-installer-libs` y
  `cachyos-cli-installer-new`); lo auditado es `0.13.0`. **Sin revisar.**
