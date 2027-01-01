# pixmatic_autoinstall

Modificaciones propias del fork `pixmatic/CachyOS-Live-ISO` (rama `pixmatic_iso`).

Objetivo: ISO mínima de CachyOS, sin interfaz gráfica, que instala el sistema de
forma desatendida con un **instalador propio de bajo nivel** (particionado,
`pacstrap`, chroot…), instala Hyprland adaptando Omarchy y después restaura la
configuración con etckeeper (`/etc`) y chezmoi (`$HOME`).

El sistema instalado debe ser lo más fiel posible al que dejan los instaladores
oficiales (Calamares y `cachyos-installer`); toda desviación es deliberada y
está documentada. Por eso, antes de escribir el instalador, se auditan los
oficiales (ver `docs/`).

Todo el trabajo propio vive en este directorio para minimizar los conflictos al
fusionar periódicamente con upstream (`CachyOS/CachyOS-Live-ISO`).

## Estructura

Construcción por **perfiles** (`profiles/`) y **componentes** reutilizables
(`components/`), aplicados como capas sobre el `archiso/` de upstream; un
perfil vacío produce la ISO oficial de escritorio. Detalle en
`docs/build.md`.

- `build.sh` — envoltorio de `buildiso.sh`
  (`./pixmatic_autoinstall/build.sh -P <perfil> [-w] [-r] [-v]`; acepta
  las opciones de `buildiso.sh` salvo `-p`). Copia los scripts y `archiso/` a
  `build/pixmatic-<perfil>/tree`, aplica las capas (componentes del perfil y
  el perfil), genera la lista de paquetes y ejecuta `buildiso.sh` en la
  copia. Resultado en `out/pixmatic/cachyos-pixmatic-<perfil>.iso`. Se lanza sin
  `sudo` y construye en un contenedor de Podman sin root.
- `container/` — imagen de ese contenedor: `Containerfile` y envoltorios de
  `pacstrap`, `arch-chroot` y `unshare` para trabajar sin root real.
- `host-root.sh` — lo que `build.sh` hace con `sudo` en el anfitrión: huella del
  disco y firma de la UKI.
- `gen_iso_fn.sh`, `trap_exit.sh` — sustituyen a esas funciones de
  `util-iso.sh` en la copia (nombre fijo de la ISO; sin falso aviso de error
  al terminar). No cambian el contenido de la ISO.
- `profiles/cli/` — perfil de la ISO de consola mínima: `packages.x86_64`,
  `archiso/` (overlay: `pacman.conf` con repos x86-64-v3, cmdline,
  motd, SSH, teclado…), `remove.list`, `profiledef.append.sh`,
  `prepare_profile.sh` (sustituye al de upstream, específico del escritorio)
  con sus referencias de vigilancia (`prepare_profile.upstream`,
  `pacman.conf.upstream`) y `components.list` (incluye `installer` y
  `secureboot`).
- `secrets-keys.sh`, `secrets.sh` — contenedor de secretos `secrets/secrets.luks`
  (ignorado por Git): inscribir las llaves FIDO2, abrirlo, cerrarlo y añadir
  certificados.
- `test-keys.sh` — contenedor de secretos de prueba, para VM.
- `components/secureboot/` — arranque con una UKI (firmada; `build.sh -u`, sin firma) y
  squashfs verificado; nunca da una consola sin autenticarse (`pixmatic-gate`).
- `components/installer/` — el instalador propio, reutilizable por cualquier
  perfil:
  - `archiso/airootfs/usr/local/bin/pixmatic-install` — el instalador (bash,
    un solo fichero; primera versión de pruebas, ver `docs/fases.md`).
  - `archiso/airootfs/usr/local/bin/pixmatic-menu` — menú del live
    (`dialog`) que se abre al entrar en tty1 o por SSH
    (`etc/profile.d/pixmatic-menu.sh`): instalar en el disco
    con el GUID fijado en `disk.sh` (preparado aparte; solo formatea), editar
    `settings.jsonc`, rescate, consola o apagar.
  - `archiso/airootfs/usr/local/bin/pixmatic-rescue` y
    `archiso/airootfs/usr/local/lib/pixmatic/disk.sh` — rescate
    desde el live; funciones compartidas del disco
    preparado (comprobación y desbloqueo del LUKS2).
  - `settings.jsonc` — configuración de `pixmatic-install`, comentada (todas
    sus opciones). `build.sh` lo valida y lo copia tal cual (con
    comentarios, para editarlo en el live; `pixmatic-install` quita las
    líneas `//` al leerlo) a la ISO como `/etc/pixmatic/settings.jsonc`
    (permisos 600).
  - `packages.add`, `packages.local`, `profiledef.append.sh` — sus paquetes
    (del live y propios) y permisos.
- `packages/pixmatic-auth/` — paquete propio que instala el instalador:
  autenticación sin contraseña con el PIN del TPM2 o las llaves FIDO2 del
  LUKS2 (servicio, módulo PAM y `test.sh`; `docs/decisiones.md` §17).
- `packages/pixmatic-certs/` — paquete propio: certificados personales en Chromium y
  Firefox, con cada uso autorizado por polkit (`docs/decisiones.md` §35).
- El salvapantallas `waysaver` se compila con la receta de su propio proyecto, `../waysaver`
  (`docs/decisiones.md` §48).
- `profiles/*-local/` — perfiles privados (ignorados por git).
- `docs/` — auditorías de los instaladores oficiales, comparaciones,
  decisiones y el protocolo de sincronización con upstream (índice en
  `docs/README.md`).
- `clone-upstream-src.sh` — vuelve a clonar `upstream-src/`.
- `upstream-src/` — clones de los repos de upstream que se auditan
  (Calamares, New-Cli-Installer, PKGBUILDS, Omarchy…). Ignorado por git
  (`.gitignore`); no se incluye en la ISO.
