# Sincronización con upstream

Protocolo para traer a `pixmatic_iso` los cambios de
[CachyOS/CachyOS-Live-ISO](https://github.com/CachyOS/CachyOS-Live-ISO).

- `master` es un espejo de upstream: solo avanza por fast-forward, nunca lleva
  commits propios (los hooks locales bloquean commits fuera de `pixmatic_iso`).
- Todo lo nuestro vive en `pixmatic_autoinstall/`; no borramos ni modificamos
  ficheros de upstream salvo los listados en *Ficheros de upstream modificados*
  de [build.md](build.md). Por eso los conflictos deberían ser raros, pero un merge
  limpio **no garantiza** que nuestra build siga funcionando: hay que hacer
  siempre la revisión del paso 5.

## 1. Partir de `pixmatic_iso`, limpia

```sh
# fetch origin master:master falla si estoy en master
git checkout pixmatic_iso
# no debe mostrar nada
git status --porcelain
```

## 2. Sincronizar `master` con upstream

```sh
# actualiza master del fork en GitHub; falla si master ha divergido (no usar --force)
gh repo sync pixmatic/CachyOS-Live-ISO --source CachyOS/CachyOS-Live-ISO --branch master
# trae master a local; solo fast-forward
git fetch origin master:master
```

## 3. Ver qué trae upstream antes de fusionar

```sh
git log --oneline pixmatic_iso..master
git diff --stat pixmatic_iso...master
```

## 4. Fusionar sin confirmar

```sh
# -X no-renames: sin detección de renombrados; los ficheros nuevos de upstream
# entran como A en vez de emparejarse con otro fichero parecido
git merge --no-commit --no-ff -X no-renames master
```

Revisar el estado:

```sh
git status --porcelain --no-renames | sort
```

Códigos de conflicto (columnas XY: X = nuestro lado, Y = upstream):

| Código | Significado | Qué hacer |
|---|---|---|
| `UU` | ambos modificaron | resolver a mano |
| `UD` | upstream borró un fichero que modificamos | decidir si mantenerlo (`git add`) o borrarlo (`git rm`) y actualizar *Ficheros de upstream modificados* de [build.md](build.md) |
| `DU` | nosotros borramos, upstream modificó | no debería pasar (no borramos ficheros de upstream): restaurar la versión de upstream con `git checkout master -- ruta` y `git add ruta` |
| `AA` | ambos añadieron la misma ruta | resolver a mano |

Para ver el cambio de un fichero concreto:

```sh
git diff --staged -- ruta/al/archivo
```

Salida de emergencia en cualquier momento antes del commit:

```sh
git merge --abort
```

## 5. Revisión obligatoria (aunque no haya conflictos)

```sh
# a) prepare_profile() de upstream: si hay diff, ver si hay que llevar algo
#    al prepare_profile.sh de esa capa y regenerar su referencia
find pixmatic_autoinstall/profiles pixmatic_autoinstall/components \
    -mindepth 2 -maxdepth 2 -name prepare_profile.upstream 2>/dev/null \
  | while read -r ref; do
  diff <(awk '/^prepare_profile\(\)/,/^}/' util-iso.sh) "$ref" && echo "sin cambios: $ref"
done
# awk '/^prepare_profile\(\)/,/^}/' util-iso.sh > pixmatic_autoinstall/profiles/cli/prepare_profile.upstream

# b) cambios en cómo se construye la ISO
git diff --staged -- buildiso.sh util-iso.sh util.sh util-iso-mount.sh archiso/profiledef.sh

# c) rutas de los remove.list de las capas que ya no existen en upstream ni
#    en el overlay de otra capa (-L: algunas son symlinks que apuntan a rutas
#    del live, no del repo)
find pixmatic_autoinstall/profiles pixmatic_autoinstall/components \
    -mindepth 2 -maxdepth 2 -name remove.list 2>/dev/null \
  | while read -r f; do
  grep -vE '^\s*(#|$)' "$f" | while read -r p; do
    for d in archiso $(find pixmatic_autoinstall/profiles pixmatic_autoinstall/components \
                           -mindepth 2 -maxdepth 2 -name archiso 2>/dev/null); do
      [ -e "$d/$p" ] || [ -L "$d/$p" ] && continue 2
    done
    echo "no existe ($f): $p"
  done
done

# d) paquetes de las listas de las capas (packages.x86_64, packages.add) que
#    no están en los repos de esta máquina (requiere los repos de CachyOS
#    configurados; solo muestra los que faltan)
find pixmatic_autoinstall/profiles pixmatic_autoinstall/components \
    -mindepth 2 -maxdepth 2 \( -name packages.x86_64 -o -name packages.add \) 2>/dev/null \
  | xargs sed -e 's/#.*//' -e '/^\s*$/d' \
  | xargs sh -c 'pacman -Si "$@" 2>&1 >/dev/null' sh | grep -i 'error'
#    (sh -c: en zsh, «2>&1 >/dev/null» también deja pasar stdout por MULTIOS)

# e) cambios en la lista de paquetes de escritorio (pistas de renombrados)
git diff --staged -- archiso/packages_desktop.x86_64

# f) pacman.conf de build: si hay diff, llevarlo al archiso/pacman.conf de
#    esa capa (en cli, conservando los repos -v3) y regenerar la referencia
find pixmatic_autoinstall/profiles pixmatic_autoinstall/components \
    -mindepth 2 -maxdepth 2 -name pacman.conf.upstream 2>/dev/null \
  | while read -r ref; do
  diff archiso/pacman.conf "$ref" && echo "sin cambios: $ref"
done
# cp archiso/pacman.conf pixmatic_autoinstall/profiles/cli/pacman.conf.upstream
```

Comprobar que no queda ningún conflicto sin resolver (no debe mostrar nada):

```sh
git diff --name-only --diff-filter=U
```

## 6. Commit y push

```sh
# firmado automáticamente (commit.gpgsign)
git commit -m "Merge upstream master ($(git rev-parse --short master))"
git push
```

Después, cuando toque, construir la ISO y probarla en VM.
