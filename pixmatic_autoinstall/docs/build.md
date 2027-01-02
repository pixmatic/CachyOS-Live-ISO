# Construcción de la ISO

Cómo se construyen nuestras ISO sin modificar ficheros de upstream, cómo se
definen perfiles y componentes, qué hay que vigilar al fusionar upstream y
cómo se comporta el live del perfil `cli`.

## Uso

```bash
./pixmatic_autoinstall/build.sh -P <perfil> [opciones de buildiso.sh salvo -p]
```

El perfil es obligatorio. El de la ISO de consola con el instalador propio es
**`cli`**: `./pixmatic_autoinstall/build.sh -P cli`.

Funciona desde cualquier directorio (calcula las rutas desde su propia
ubicación). El `buildiso.sh` de upstream ignora `pixmatic_autoinstall/`: con
él sale la ISO oficial de escritorio.

### Contenedor de build

La build se hace en un contenedor de Podman sin root, con Arch mínimo y las
herramientas ([decisiones.md §36](decisiones.md#36-build-en-un-contenedor-de-podman-sin-root-2026-12-30)).
`build.sh` se lanza **sin `sudo`** y se encarga de todo: crea la imagen si falta,
se vuelve a ejecutar dentro y borra el contenedor al terminar.

| Dónde | Qué |
|---|---|
| Contenedor | capas, paquetes propios, `mkarchiso`, squashfs, UKI sin firmar e ISO final |
| Anfitrión, con `sudo` | `host-root.sh digest` (huella del disco), `host-root.sh signer` (firma; pide la llave FIDO2 al principio) y, con `-d`, `write-partition.sh` |

- **Imagen** `localhost/pixmatic-iso:<huella de container/>`, de 1 GB: se rehace sola
  si cambia algo de `container/`. **`-i`** la rehace para actualizar las
  herramientas; `build.sh` avisa si tiene más de 30 días.
- **Herramientas**: las del `Containerfile`. Si un paquete propio necesita otra para
  compilarse, se añade ahí. `mkinitcpio-archiso` no hace falta, aunque lo pida el
  README de upstream: se usa en el chroot de la ISO.
- **El contenedor solo ve**, en solo lectura, los scripts, `archiso/`, `components/`,
  `packages/`, el perfil, las recetas de otros proyectos (`packages.local`) y los ficheros de
  `secureboot.list` (`secrets.luks`, cifrado).
  Escribe en `out/pixmatic/`.
- **El árbol de trabajo se borra con el contenedor**: `-c` y `-w` ya no cambian nada.
  `build/` ya no se usa en el anfitrión.
- **En el anfitrión** hacen falta `podman`, `jq`, `cryptsetup`, `libfido2`, los
  llaveros de CachyOS y `sbsigntools` (no con `-u`). `archiso` y `systemd-ukify`, no.
  `sbsigntools` va en `extra_packages` de `settings.jsonc`.
- Con repos x86-64-v3 (como `cli`), una CPU con x86-64-v3.

### Instalador en una partición interna

```bash
build-iso                                            # construir y volcar, con confirmación
./pixmatic_autoinstall/build.sh -P cli -d            # lo mismo, sin confirmación
sudo ./pixmatic_autoinstall/write-partition.sh <iso> # volcar una ISO ya hecha
sudo ./pixmatic_autoinstall/write-partition.sh -c    # solo comprobar el destino
```

Vuelca el instalador en su partición interna (PARTUUID fijo, en `write-partition.sh`) en lugar de en un
USB ([decisiones.md §14](decisiones.md#14-instalador-en-una-partición-interna-2026-12-25)).
Sin confirmación: borra lo que haya en esa partición. El destino se comprueba antes de construir, y la ISO se
conserva en `out/pixmatic/`: si el volcado falla, basta con repetirlo.

## Perfiles y componentes

Mecanismo propio ([decisiones.md §2](decisiones.md#2-iso-live)): el de
upstream (`-p`) solo cambia la lista de paquetes y el display manager sobre
un `archiso/` común y no admite extensiones sin modificar `util-iso.sh`.

**Principio: un perfil vacío produce la misma ISO que `./buildiso.sh`** (el
escritorio de upstream; comprobado comparando los árboles de trabajo tras
`prepare_profile`, idénticos). Toda personalización (paquetes, ficheros,
configuración, `prepare_profile`…) está en capas:

- **Perfil**: `pixmatic_autoinstall/profiles/<nombre>/`. Es lo que se elige
  con `-P`.
- **Componente**: `pixmatic_autoinstall/components/<nombre>/`, una capa
  reutilizable por varios perfiles (p. ej. `installer`, el instalador
  propio). Un perfil los incluye listándolos en su `components.list`, uno por
  línea. Los componentes no incluyen otros componentes.

Orden de aplicación: los componentes, en el orden de `components.list`, y
después el perfil, que tiene la última palabra. Nombres: minúsculas,
dígitos, `_` y `-` (sin `.`, para que el borrado de una build no alcance la
ISO de otro perfil).

Una capa (perfil o componente) puede tener estos ficheros, todos opcionales.
Cualquier otro nombre (salvo `*.md`, para documentarla) hace fallar la build,
para que una errata no se ignore en silencio:

| Fichero | Efecto |
| --- | --- |
| `components.list` | solo en perfiles: componentes que incluye |
| `remove.list` | rutas (relativas a `archiso/`) que se borran de la copia; puede quitar también ficheros de capas anteriores |
| `archiso/` | overlay sobre la copia de `archiso/` (tras el `remove.list` de la capa). No puede llevar listas de paquetes |
| `packages.x86_64` | lista de paquetes base, en lugar del `packages_desktop.x86_64` de upstream. Solo en una capa |
| `packages.remove` | paquetes que se quitan de la lista; falla si alguno no está (errata o cambio de la lista base no seguido) |
| `packages.add` | paquetes que se añaden; los que ya estén no se repiten (dos capas pueden necesitar el mismo) |
| `packages.local` | paquetes propios que se compilan y se dejan en el live, en `/usr/local/share/pixmatic/packages/<paquete>.pkg.tar.zst`, sin instalarlos. `nombre`: receta en `packages/<nombre>/`. `nombre=ruta`: receta de otro proyecto, con la ruta relativa a la raíz del repo (`waysaver=../waysaver/packaging/aur`). Una receta puede dar varios paquetes |
| `secureboot.list` | ficheros del directorio de secretos (`-k`; por defecto, `pixmatic_autoinstall/secrets/`, ignorado por Git) que se copian al live, en `/usr/local/share/pixmatic/secureboot/`. No admite `kek*` ni `*.key` |
| `profiledef.append.sh` | se añade al final de `profiledef.sh`, en el orden de las capas |
| `settings.jsonc` | configuración de `pixmatic-install`: se usa el de la **última** capa que lo tenga, entero (no se mezclan: se perderían los comentarios) |
| `prepare_profile.sh` | sustituye al `prepare_profile()` de upstream. Solo en una capa, y exige `prepare_profile.upstream` |
| `prepare_profile.upstream` | copia de referencia del `prepare_profile()` de upstream (vigilancia) |
| `pacman.conf.upstream` | copia de referencia del `archiso/pacman.conf` de upstream; obligatoria si la capa trae `archiso/pacman.conf` (vigilancia) |

Notas:

- Si una capa quita un fichero que tiene entrada en `file_permissions`, su
  `profiledef.append.sh` debe hacer `unset` de esa entrada (como hace `cli`
  con los scripts de upstream que quita).
- Sin `prepare_profile.sh` propio se usa el de upstream, que solo acepta el
  perfil `desktop`: `build.sh` llama a `buildiso.sh -p desktop` (y
  `/etc/edition-tag` dice `desktop`, como en la ISO oficial). Con
  `prepare_profile.sh` propio, `-p pixmatic-<perfil>`.
- **Perfiles privados**: los directorios `profiles/*-local/` están en
  `pixmatic_autoinstall/.gitignore`, p. ej. para un perfil con otro
  `settings.jsonc`. No se versionan: hay que guardarlos aparte.
- `-p` no se acepta en `build.sh` (lo fija él); el resto de opciones se
  reenvían a `buildiso.sh`.

### Capas existentes

- **`components/secureboot`**: arranque con una UKI, squashfs verificado y
  autenticación en tty1 antes del menú (`pixmatic-gate`)
  ([decisiones.md §18](decisiones.md#18-secure-boot-con-claves-propias-2026-12-26)).
  Pone `bootmodes` y `cert_list` y quita `efiboot` de upstream. El perfil tiene que
  traer `archiso/efiboot/cmdline` (admite comentarios `#` y las variables
  `%INSTALL_DIR%`, `%ARCH%`, `%ARCHISO_UUID%` y `%ARCHISO_LABEL%`). Requiere
  el componente `installer` para firmar. `build.sh` guarda en la ISO la huella del disco del sistema, o el
  `disk.digest` del directorio de claves si existe (para una VM); sin ella, el live
  solo admite llaves.
  La UKI se firma por defecto y pide una llave al principio: lanzar la build en un
  terminal. Con `-u`, sin firma.
- **`components/installer`**: el instalador propio y su menú en el live
  (`pixmatic-install`, `pixmatic-menu`, `pixmatic-rescue`,
  `/usr/local/lib/pixmatic/disk.sh`, el lanzador
  `/etc/profile.d/pixmatic-menu.sh`), `settings.jsonc`, sus permisos y los
  paquetes que necesita en el live (`packages.add`: `arch-install-scripts`,
  `chwd`, `jq`, `dialog`, `sbsigntools` y las herramientas de disco). Lleva
  también `secrets.luks` (decisiones §35) y `db.pem` (`secureboot.list`), el desbloqueo de la raíz con PIN o
  llave (`unlock-root`, decisiones §19), su tema de Plymouth (§24), `setup-pin` (§20), `tpm-setup` (§25) y el hook que firma la UKI
  ([decisiones.md §18](decisiones.md#18-secure-boot-con-claves-propias-2026-12-26)):
  **la ISO no se publica**.
- **`profiles/cli`** (incluye `installer` y `secureboot`): live de consola mínimo.
  `packages.x86_64` propio, `pacman.conf` con repos x86-64-v3, solo UEFI
  con UKI (`remove.list` quita GRUB y syslinux; `efiboot/cmdline`; initramfs del live sin el
  hook `memdisk`, solo BIOS, con un drop-in de mkinitcpio), `multi-user.target`, motd,
  `environment`, teclado español, SSH desactivado (solo clave pública) y su
  `prepare_profile.sh` (sin los pasos del escritorio ni
  `change_grub_version`).

## Qué hace `build.sh`

Es un **envoltorio de `buildiso.sh`**. Dentro del contenedor:

1. Copia `*.sh` y `archiso/` a `build/pixmatic-<perfil>/tree`. Nada más de `pixmatic_autoinstall/` (p. ej. `upstream-src/`) acaba
   en la ISO: solo lo que aportan las capas.
2. Capa a capa, borra las rutas de su `remove.list` y aplica su overlay
   `archiso/`.
3. Genera `packages.x86_64`: el `packages.x86_64` de la capa que lo tenga (o
   el `packages_desktop.x86_64` de upstream) con los `packages.remove` y
   `packages.add` de todas las capas. Lo copia también sobre
   `packages_desktop.x86_64`, porque el `prepare_profile()` de upstream copia
   ese fichero sobre `packages.x86_64`. Después compila los paquetes de los
   `packages.local` con `makepkg`, como el dueño de la receta (`makepkg` no admite
   root) y en un directorio temporal, para x86-64-v3 y no para la CPU que construye. Sus dependencias van en la imagen del contenedor.
   Copia los ficheros de los `secureboot.list`; se comprueban también antes de
   empezar, para no fallar a mitad.
4. Añade los `profiledef.append.sh` de las capas al final de la copia de
   `profiledef.sh` (no cambiar `iso_name`: `run_build` espera
   `cachyos-<fecha>-x86_64.iso`). Con el componente `secureboot`, antes crea en
   `/run` la clave de un solo uso del squashfs y escribe ahí sus variables.
5. Si alguna capa trae `settings.jsonc`, lo copia tal cual, con sus
   comentarios, a `/etc/pixmatic/settings.jsonc`, para poder editarlo en el
   live; `pixmatic-install` quita las líneas que empiezan por `//` al leerlo
   (solo comentarios de línea completa, para no romper valores con `//`).
   Antes lo valida igual que el instalador (aborta
   si no es un objeto JSON). Los permisos (`/etc/pixmatic` 700, el fichero
   600) los pone el `profiledef.append.sh` de `installer`.
6. Añade al final de la copia de `util-iso.sh` un `import` de:
   - `gen_iso_fn.sh`, que sustituye a `gen_iso_fn()` para que la ISO tenga
     nombre fijo (paso 7);
   - `trap_exit.sh`, que sustituye a `trap_exit()` para no avisar de error
     al terminar bien (mismo cambio que el PR upstream #122; cuando lo
     fusionen, `build.sh` avisa y se borran `trap_exit.sh` y su import);
   - el `prepare_profile.sh` de la capa que lo tenga, que sustituye a
     `prepare_profile()`.

   Nunca se parchea con `sed`: añadir líneas al final no depende de patrones
   y no falla en silencio. Estas funciones no cambian el contenido de la ISO
   (salvo el `prepare_profile.sh` de una capa).
7. Ejecuta `./buildiso.sh <opciones> -p <desktop|pixmatic-<perfil>>` en la
   copia y mueve el resultado a `out/pixmatic/` con **nombre fijo, sin
   fecha**: `cachyos-pixmatic-<perfil>.iso` (más `.sha1`, `.sha256` y
   `cachyos-pixmatic-<perfil>.pkgs.txt`), en lugar del
   `cachyos-<perfil>-linux-AAMMDD` de upstream. El nombre se define en
   `build.sh` (`PIXMATIC_ISO_NAME`) y lo devuelve el `gen_iso_fn()` de
   `gen_iso_fn.sh`. Cada build sustituye a la anterior **del mismo perfil**
   (borra antes los `cachyos-pixmatic-<perfil>.*` de `out/pixmatic/`); las de
   otros perfiles se conservan. El éxito se comprueba por la ISO generada con
   ese nombre, no solo por el código de salida (si upstream deja de usar
   `gen_iso_fn`, la build falla ahí). La etiqueta de volumen (`COS_AAAAMM`) y
   `/etc/version-tag` siguen llevando fecha.

Reparto: *qué va en la ISO* (las capas) es nuestro; *cómo se construye*
(`buildiso.sh`, `run_build`, firma, opciones) es de upstream y se hereda
solo.

## `settings.jsonc`

- Configuración de `pixmatic-install`
  (`components/installer/settings.jsonc`; un perfil puede traer el suyo), con
  esquema propio: **todas** las opciones presentes, las no usadas comentadas
  en su sitio con descripción, valores posibles y valor por defecto. Si se
  quiere omitir algo, se comenta, no se borra. Las de fases futuras van
  comentadas y marcadas «NO IMPLEMENTADA»
  ([decisiones.md §8](decisiones.md#8-configuración-del-instalador-settingsjsonc)).
  El de un perfil sigue las mismas normas y se valida igual.

## Vigilancia tras cada merge de upstream

El procedimiento completo está en
[sincronizacion-upstream.md](sincronizacion-upstream.md). Lo que `build.sh`
vigila por sí solo, en las capas del perfil que se construye:

- `prepare_profile.upstream` guarda el `prepare_profile()` de upstream del
  que parte el `prepare_profile.sh` de la capa. Si cambia, `build.sh` se
  detiene con el diff: revisar si hay que llevar algo a `prepare_profile.sh`
  y regenerar la referencia con
  `awk '/^prepare_profile\(\)/,/^}/' util-iso.sh > pixmatic_autoinstall/profiles/cli/prepare_profile.upstream`
  (o la capa que corresponda).
- `mkarchiso` (paquete `archiso`): si cambia de versión, revisar las funciones que
  usa `components/secureboot/profiledef.append.sh`. No lo vigila `build.sh`.
- `pacman.conf.upstream` es copia del `archiso/pacman.conf` de upstream (el
  del overlay de la capa es ese mismo más sus cambios; en `cli`, los repos
  -v3). Si cambia, `build.sh` se detiene: llevar el cambio al overlay y `cp
  archiso/pacman.conf pixmatic_autoinstall/profiles/cli/pacman.conf.upstream`.

A mano: revisar `git diff` de `buildiso.sh` y `util-iso.sh`, y que no se
renombren rutas o paquetes de los `remove.list`, `packages.x86_64`,
`packages.add` y `packages.remove` de las capas (`profiles/*/`,
`components/*/`).

## Ficheros de upstream modificados

Mantener esta lista al día (fichero — motivo):

- _(ninguno por ahora)_

## Comportamiento del live del perfil `cli` (sin probar aún)

UKI (solo UEFI) → initramfs archiso (verifica el squashfs; `copytoram=auto`; si
algo falla, se apaga) →
`multi-user.target` → `pacman-init`, NetworkManager, resolved → **autenticación**
en tty1 (`pixmatic-gate`: PIN del disco o llave FIDO2) →
autologin de `liveuser` (sudo sin contraseña) en tty1 → motd → **menú del
instalador** (`pixmatic-menu`, lanzado por `/etc/profile.d/pixmatic-menu.sh`
en tty1 y al entrar por SSH;
[decisiones.md §10](decisiones.md#10-menú-del-live-2026-11-17)): instalar
(elegir disco de la lista y confirmar el borrado; al terminar bien, reinicia solo;
si falla, menú con consola, reiniciar o apagar), editar `settings.jsonc` (`/etc/pixmatic/settings.jsonc`,
con sus comentarios),
regenerar y firmar la UKI (§18)
o abrir una consola en un sistema ya instalado (`pixmatic-rescue`,
[decisiones.md §11](decisiones.md#11-rescate-desde-el-live-2026-11-22)),
modo consola o apagar. **No instala nada sin confirmación.** El menú ejecuta `pixmatic-install <disco>` (el sistema
instalado no tiene contraseñas, decisiones §17; log en `/var/log/pixmatic-install.log`,
copiado también al sistema instalado).

Detalles: teclado español en la consola del live (`vconsole.conf` del
overlay), wifi con `nmtui`, SSH desactivado (`ssh/sshd_config.d/20-pixmatic.conf`), el mecanismo `script=` de upstream no aplica (solo root+zsh).

## Estructura de upstream (referencia)

- `buildiso.sh`: punto de entrada (`sudo ./buildiso.sh -p desktop -v -w`).
- `util-iso.sh`: `prepare_profile`, `run_build`; genera motd, mirrorlist,
  etiquetas de versión y edición y el enlace del display manager; llama a
  `mkarchiso`.
- `util.sh`, `util-msg.sh`, `util-iso-mount.sh`: utilidades.
- `archiso/`: perfil archiso (`profiledef.sh`, `packages_desktop.x86_64` →
  `packages.x86_64`, `pacman.conf`, `bootstrap_packages.x86_64`, `grub/`,
  `syslinux/`, `efiboot/`, `airootfs/`).
- Solo existe el perfil `desktop` (los demás se eliminaron en `0f91b1e`);
  `handheld` vive en la rama `cachyos-deckify`.
- `testiso.sh`, `testcases/`, `machines/`: tests en QEMU.
- `.github/workflows/build.yml`: CI de upstream (solo push a `master` y PRs;
  no construye nuestra ISO).
