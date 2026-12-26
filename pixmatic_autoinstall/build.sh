#!/bin/bash
#
# Construye la ISO de un perfil (pixmatic_autoinstall/profiles/<perfil>/)
# usando el buildiso.sh de upstream sobre una copia del repo, sin modificar
# ningún fichero versionado. Un perfil vacío produce la misma ISO que
# ./buildiso.sh (el escritorio de upstream): toda personalización la aportan
# las capas, que son los componentes que lista el perfil en components.list
# (pixmatic_autoinstall/components/<nombre>/), en orden, y el propio perfil.
#
#   1. copia los scripts y archiso/ a build/pixmatic-<perfil>/tree
#   2. aplica, capa a capa, su remove.list y su overlay archiso/
#   3. genera la lista de paquetes: el packages.x86_64 de la capa que lo
#      tenga (si ninguna, el packages_desktop.x86_64 de upstream) con los
#      packages.remove y packages.add de todas las capas
#      y compila los paquetes propios (packages/<nombre>/) que listen los
#      packages.local de las capas, en /usr/local/share/pixmatic/packages/
#      y copia los ficheros de claves de Secure Boot de los secureboot.list,
#      en /usr/local/share/pixmatic/secureboot/
#   4. añade los profiledef.append.sh de las capas al final de profiledef.sh
#   5. valida el settings.jsonc de la última capa que lo tenga y lo copia tal
#      cual, con comentarios, a /etc/pixmatic/settings.jsonc
#   6. hace que la copia de util-iso.sh cargue gen_iso_fn.sh (nombre fijo),
#      trap_exit.sh (no avisa de error al terminar bien; PR #122 de upstream)
#      y, si una capa lo trae, su prepare_profile.sh
#   7. ejecuta ./buildiso.sh en la copia (-p pixmatic-<perfil> con
#      prepare_profile.sh propio; -p desktop con el de upstream) y mueve el
#      resultado a out/pixmatic, con nombre fijo (${iso_name}.iso, sin fecha),
#      sustituyendo la build anterior de ese perfil
#   8. con -d, vuelca además el instalador en la partición interna
#      reservada para él (write-partition.sh); la ISO se conserva
#
# Formato de las capas: docs/build.md, sección «Perfiles y componentes».
#
# Uso: sudo ./pixmatic_autoinstall/build.sh -P <perfil> [-s] [-k <dir>] [-d [-y]] [opciones de buildiso.sh salvo -p]

set -e

pix_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src_dir="$(dirname "${pix_dir}")"

source "${src_dir}/util-msg.sh"
import "${src_dir}/util.sh"

usage() {
    echo "Usage: ${0##*/} -P <profile> [-s] [-k <dir>] [-d [-y]] [buildiso.sh options except -p]"
    echo '    -P <profile>       profile from pixmatic_autoinstall/profiles/ (required)'
    echo '    -s                 sign the UKI of the ISO with the Secure Boot db key (components/secureboot)'
    echo '    -k <dir>           Secure Boot keys (default: ~/refind_boot/secureboot of the repo owner)'
    echo '    -d                 also write the installer to its internal partition'
    echo '    -y                 with -d, do not ask before erasing that partition'
    echo '    -c, -r, -w, -v     passed to buildiso.sh (see ./buildiso.sh -h)'
    echo '    -h                 This help'
    exit $1
}

check_root "$0" "$@"

# -P, -s, -k, -d e -y son nuestros; el resto se reenvía a buildiso.sh (mismas letras que su
# getopts, salvo -p, que lo fija este script).
pix_profile=""
keys_dir=""
pix_sign=0
write_partition=""
write_args=()
buildiso_args=()
while getopts 'P:p:k:sdycvhrw' arg; do
    case "${arg}" in
        P) pix_profile="${OPTARG}" ;;
        s) pix_sign=1 ;;
        k) keys_dir="${OPTARG}" ;;
        d) write_partition=1 ;;
        y) write_args+=("-y") ;;
        p) die "-p is set by build.sh; use -P <profile> to choose a pixmatic profile" ;;
        h) usage 0 ;;
        \?) usage 1 ;;
        *) buildiso_args+=("-${arg}") ;;
    esac
done
shift $((OPTIND - 1))
buildiso_args+=("$@")

[[ -n "${pix_profile}" ]] || { error "A profile is required (-P <profile>)"; usage 1; }
(( ${#write_args[@]} == 0 )) || [[ -n "${write_partition}" ]] || die "-y is only valid with -d"
# El destino se comprueba antes de construir, para no fallar al final
[[ -z "${write_partition}" ]] || "${pix_dir}/write-partition.sh" -c

# Nombres de perfil y componente. Sin '.': el borrado de la build anterior
# (cachyos-pixmatic-<perfil>.*) no debe alcanzar la ISO de otro perfil.
valid_name() {
    [[ "$1" =~ ^[a-z0-9][a-z0-9_-]*$ ]]
}

# Entradas de una lista (sin comentarios ni espacios)
list_entries() {
    sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$1"
}

# Ruta de una capa relativa a pixmatic_autoinstall/, para los mensajes
layer_name() {
    echo "${1#${pix_dir}/}"
}

valid_name "${pix_profile}" \
    || die "Invalid profile name [%s]: use lowercase letters, digits, '_' and '-'" "${pix_profile}"
profile_dir="${pix_dir}/profiles/${pix_profile}"
[[ -d "${profile_dir}" ]] || die "Profile not found: [%s]" "${profile_dir}"

profile="pixmatic-${pix_profile}"
tree_dir="${src_dir}/build/${profile}/tree"
out_dir="${src_dir}/out/pixmatic"
# Nombre fijo de la ISO (sin fecha); lo usa gen_iso_fn() de gen_iso_fn.sh
export PIXMATIC_ISO_NAME="cachyos-${profile}"
iso_name="${PIXMATIC_ISO_NAME}"

# Capas, en orden de aplicación: componentes del perfil y el perfil
layers=()
if [[ -f "${profile_dir}/components.list" ]]; then
    while read -r comp; do
        valid_name "${comp}" || die "Invalid component name [%s] in %s" "${comp}" "${profile_dir}/components.list"
        [[ -d "${pix_dir}/components/${comp}" ]] || die "Component not found: [%s]" "${pix_dir}/components/${comp}"
        for layer in "${layers[@]}"; do
            [[ "${layer}" != "${pix_dir}/components/${comp}" ]] || die "Component listed twice: [%s]" "${comp}"
        done
        layers+=("${pix_dir}/components/${comp}")
    done < <(list_entries "${profile_dir}/components.list")
fi
layers+=("${profile_dir}")

# Validación de las capas. Un fichero desconocido es un error (una errata no
# debe ignorarse en silencio); packages.x86_64 y prepare_profile.sh solo
# pueden venir de una capa.
packages_layer=""
prepare_layer=""
settings_file=""
for layer in "${layers[@]}"; do
    for entry in "${layer}"/* "${layer}"/.[!.]*; do
        [[ -e "${entry}" || -L "${entry}" ]] || continue
        case "${entry##*/}" in
            components.list)
                [[ "${layer}" == "${profile_dir}" ]] \
                    || die "components.list is only allowed in profiles: [%s]" "${entry}" ;;
            remove.list|archiso|packages.x86_64|packages.remove|packages.add|profiledef.append.sh|\
            packages.local|secureboot.list|settings.jsonc|prepare_profile.sh|prepare_profile.upstream|pacman.conf.upstream|*.md) ;;
            *) die "Unknown file in layer: [%s]" "${entry}" ;;
        esac
    done
    for entry in "${layer}"/archiso/packages*.x86_64; do
        if [[ -e "${entry}" ]]; then
            die "Package lists go in the layer itself (packages.x86_64, packages.add, packages.remove), not in archiso/: [%s]" "${entry}"
        fi
    done
    if [[ -f "${layer}/packages.x86_64" ]]; then
        [[ -z "${packages_layer}" ]] \
            || die "packages.x86_64 in more than one layer: [%s] and [%s]" "$(layer_name "${packages_layer}")" "$(layer_name "${layer}")"
        packages_layer="${layer}"
    fi
    if [[ -f "${layer}/prepare_profile.sh" ]]; then
        [[ -z "${prepare_layer}" ]] \
            || die "prepare_profile.sh in more than one layer: [%s] and [%s]" "$(layer_name "${prepare_layer}")" "$(layer_name "${layer}")"
        [[ -f "${layer}/prepare_profile.upstream" ]] \
            || die "%s/prepare_profile.sh requires prepare_profile.upstream (copy of upstream's prepare_profile())" "$(layer_name "${layer}")"
        prepare_layer="${layer}"
    fi
    if [[ -f "${layer}/archiso/pacman.conf" && ! -f "${layer}/pacman.conf.upstream" ]]; then
        die "%s/archiso/pacman.conf requires pacman.conf.upstream (copy of upstream's archiso/pacman.conf)" "$(layer_name "${layer}")"
    fi
    if [[ -f "${layer}/settings.jsonc" ]]; then
        settings_file="${layer}/settings.jsonc"
    fi
done

# Claves de Secure Boot (secureboot.list de las capas): se comprueban antes de
# construir. SHA256SUMS lista también ficheros que aquí no se usan (kek.luks):
# solo se comprueban los que se copian.
secureboot_files=()
for layer in "${layers[@]}"; do
    [[ -f "${layer}/secureboot.list" ]] || continue
    while read -r file; do
        [[ "${file}" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ && "${file}" != kek* && "${file}" != *.key ]] \
            || die "%s/secureboot.list: [%s] is not allowed" "$(layer_name "${layer}")" "${file}"
        secureboot_files+=("${file}")
    done < <(list_entries "${layer}/secureboot.list")
done
# Componente secureboot: arranque con UKI y squashfs verificado
use_uki=""
[[ " ${layers[*]} " != *" ${pix_dir}/components/secureboot "* ]] || use_uki=1
(( ! pix_sign )) || [[ -n "${use_uki}" ]] || die "-s requires the component secureboot in the profile"
(( ! pix_sign )) || secureboot_files+=(db.luks db.pem)
if (( ${#secureboot_files[@]} )); then
    # Como root, ~ no es el del usuario: el dueño del repo
    real_keys_dir="$(getent passwd "$(stat -c %U "${pix_dir}")" | cut -d: -f6)/refind_boot/secureboot"
    [[ -n "${keys_dir}" ]] || keys_dir="${real_keys_dir}"
    [[ -f "${keys_dir}/SHA256SUMS" ]] || die "Secure Boot keys not found in [%s] (see -k)" "${keys_dir}"
    keys_dir="$(realpath "${keys_dir}")"
    # Una ISO firmada con la db real vale para siempre en el equipo: no se firma
    # hasta haber probado la autenticación del live (decisiones §18; lo quitará
    # la entrega 4)
    if (( pix_sign )) && cmp -s "${keys_dir}/db.pem" "${real_keys_dir}/db.pem"; then
        die "Refusing to sign with the real keys: the authentication of the live system has not been tested yet. Use test keys (test-keys.sh and -k <dir>)"
    fi
fi
if [[ -n "${use_uki}" ]]; then
    type -P ukify > /dev/null || die "ukify not found: install systemd-ukify"
    (( ! pix_sign )) || type -P sbverify > /dev/null || die "sbverify not found: install sbsigntools"
fi
# Suma de un fichero de claves según SHA256SUMS
check_key_file() {  # <directorio> <fichero>
    local sum
    sum="$(awk -v f="$2" '$2 == f || $2 == "*" f { print $1 }' "${keys_dir}/SHA256SUMS")"
    [[ "${sum}" =~ ^[0-9a-f]{64}$ ]] || die "%s/SHA256SUMS has no entry for %s" "${keys_dir}" "$2"
    echo "${sum}  $1/$2" | sha256sum -c --quiet - || die "%s/%s does not match SHA256SUMS" "$1" "$2"
}
for file in "${secureboot_files[@]}"; do
    check_key_file "${keys_dir}" "${file}"
done

# Con prepare_profile.sh propio, el nombre del perfil llega a /etc/edition-tag;
# con el de upstream hay que usar "desktop", el único perfil que acepta.
if [[ -n "${prepare_layer}" ]]; then
    buildiso_profile="${profile}"
else
    buildiso_profile="desktop"
fi

# Si upstream cambia prepare_profile(), revisar qué hay que llevar al
# prepare_profile.sh de la capa antes de actualizar la referencia.
if [[ -n "${prepare_layer}" ]] && ! diff -u "${prepare_layer}/prepare_profile.upstream" \
        <(awk '/^prepare_profile\(\)/,/^}/' "${src_dir}/util-iso.sh"); then
    error "prepare_profile() ha cambiado en upstream (diff arriba)."
    plain "Revisa si hay que incorporar algo a pixmatic_autoinstall/$(layer_name "${prepare_layer}")/prepare_profile.sh y actualiza la referencia:"
    plain "awk '/^prepare_profile\\\\(\\\\)/,/^}/' util-iso.sh > pixmatic_autoinstall/$(layer_name "${prepare_layer}")/prepare_profile.upstream"
    exit 1
fi

# El pacman.conf de build de una capa = el de upstream + sus cambios. Si
# upstream lo cambia, llevar el cambio a la capa antes de actualizar la
# referencia.
for layer in "${layers[@]}"; do
    [[ -f "${layer}/pacman.conf.upstream" ]] || continue
    if ! diff -u "${layer}/pacman.conf.upstream" "${src_dir}/archiso/pacman.conf"; then
        error "archiso/pacman.conf ha cambiado en upstream (diff arriba)."
        plain "Lleva el cambio a pixmatic_autoinstall/$(layer_name "${layer}")/archiso/pacman.conf y actualiza la referencia:"
        plain "cp archiso/pacman.conf pixmatic_autoinstall/$(layer_name "${layer}")/pacman.conf.upstream"
        exit 1
    fi
done

if [[ -n "${settings_file}" ]]; then
    type -P jq > /dev/null || die "jq is required to validate settings.jsonc"
fi

# trap_exit.sh replica el PR #122 de upstream; si ya está incorporado, sobra.
if grep -q '"$sig" != EXIT' "${src_dir}/util-iso.sh"; then
    warning "util-iso.sh ya incluye el arreglo de trap_exit (PR #122): borra pixmatic_autoinstall/trap_exit.sh y su import en build.sh"
fi

msg "Preparing tree [${tree_dir}]"
rm -rf "${tree_dir}"
mkdir -p "${tree_dir}" "${out_dir}"
cp -a "${src_dir}"/*.sh "${src_dir}/archiso" "${tree_dir}/"

# 2. remove.list y overlay, capa a capa: el remove.list de una capa puede
# quitar también ficheros de las capas anteriores.
for layer in "${layers[@]}"; do
    msg2 "Applying layer [$(layer_name "${layer}")]"
    if [[ -f "${layer}/remove.list" ]]; then
        while read -r path; do
            [[ -z "${path}" || "${path}" == \#* ]] && continue
            rm -rf "${tree_dir:?}/archiso/${path}"
        done < "${layer}/remove.list"
    fi
    if [[ -d "${layer}/archiso" ]]; then
        cp -a --remove-destination "${layer}/archiso/." "${tree_dir}/archiso/"
    fi
done

# 3. Lista de paquetes. Quitar un paquete que no está es un error (errata, o
# un cambio de la lista base que la capa no ha seguido); añadir uno que ya
# está no lo es (dos capas pueden necesitar el mismo).
msg2 "Generating packages.x86_64"
packages="${tree_dir}/archiso/packages.x86_64"
if [[ -n "${packages_layer}" ]]; then
    cp "${packages_layer}/packages.x86_64" "${packages}"
else
    [[ -f "${tree_dir}/archiso/packages_desktop.x86_64" ]] \
        || die "archiso/packages_desktop.x86_64 not found: has upstream renamed it?"
    cp "${tree_dir}/archiso/packages_desktop.x86_64" "${packages}"
fi
for layer in "${layers[@]}"; do
    if [[ -f "${layer}/packages.remove" ]]; then
        while read -r pkg; do
            list_entries "${packages}" | grep -qxF "${pkg}" \
                || die "%s/packages.remove: [%s] is not in the package list" "$(layer_name "${layer}")" "${pkg}"
            # Comparación literal (hay nombres con '+' o '.')
            awk -v pkg="${pkg}" '{ l = $0; sub(/#.*/, "", l); gsub(/[[:space:]]/, "", l) } l != pkg' \
                "${packages}" > "${packages}.new"
            mv "${packages}.new" "${packages}"
        done < <(list_entries "${layer}/packages.remove")
    fi
    if [[ -f "${layer}/packages.add" ]]; then
        printf '\n# --- %s/packages.add ---\n' "$(layer_name "${layer}")" >> "${packages}"
        while read -r pkg; do
            list_entries "${packages}" | grep -qxF "${pkg}" || echo "${pkg}" >> "${packages}"
        done < <(list_entries "${layer}/packages.add")
    fi
done
# El prepare_profile() de upstream copia packages_desktop.x86_64 sobre
# packages.x86_64: se deja igual para que use esta misma lista.
cp "${packages}" "${tree_dir}/archiso/packages_desktop.x86_64"

# 3b. Paquetes propios. makepkg se niega a ejecutarse como root: los compila el
# dueño del repo, en un directorio temporal. Van a la ISO con nombre fijo, para
# que el instalador los instale con pacman -U.
build_local_package() {  # <nombre>
    local name="$1" owner tmp built
    [[ -f "${pix_dir}/packages/${name}/PKGBUILD" ]] || die "Local package not found: [%s]" "packages/${name}"
    owner="$(stat -c %U "${pix_dir}")"
    [[ "${owner}" != root ]] || die "%s belongs to root: makepkg needs a regular user" "${pix_dir}"
    tmp="$(mktemp -d)"
    chown "${owner}:" "${tmp}"
    msg2 "Building local package [${name}]"
    if ! (cd "${pix_dir}/packages/${name}" && runuser -u "${owner}" -- env BUILDDIR="${tmp}/build" \
            PKGDEST="${tmp}" SRCDEST="${tmp}" LOGDEST="${tmp}" PKGEXT=.pkg.tar.zst makepkg -f --noconfirm); then
        rm -rf "${tmp}"
        die "makepkg failed for %s" "${name}"
    fi
    built=("${tmp}/${name}"-[0-9]*.pkg.tar.zst)
    [[ ${#built[@]} -eq 1 && -f "${built[0]}" ]] || die "Expected one package file for %s" "${name}"
    install -Dm644 "${built[0]}" "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/packages/${name}.pkg.tar.zst"
    rm -rf "${tmp}"
}
for layer in "${layers[@]}"; do
    [[ -f "${layer}/packages.local" ]] || continue
    while read -r pkg; do
        valid_name "${pkg}" || die "Invalid local package name [%s]" "${pkg}"
        build_local_package "${pkg}"
    done < <(list_entries "${layer}/packages.local")
done

# 3c. Claves de Secure Boot, comprobadas ya copiadas
for file in $(printf '%s\n' "${secureboot_files[@]}" | sort -u); do
    msg2 "Installing Secure Boot file [${file}] from [${keys_dir}]"
    install -Dm600 "${keys_dir}/${file}" "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/secureboot/${file}"
    check_key_file "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/secureboot" "${file}"
done

# 3d. Huella del disco del sistema (pixmatic-gate): el PIN solo vale con él. Si
# el directorio de claves trae disk.digest (p. ej. el del disco de una VM de
# prueba), se usa ese. Sin huella, el live solo admite llaves.
if [[ -n "${use_uki}" ]]; then
    disk_digest="$(
        if [[ -n "${keys_dir}" && -f "${keys_dir}/disk.digest" ]]; then
            cat "${keys_dir}/disk.digest"
        else
            . "${pix_dir}/components/installer/archiso/airootfs/usr/local/lib/pixmatic/disk.sh"
            disk="$(pixmatic_find_disk)" && pixmatic_disk_check "${disk}" tpm2-optional \
                && pixmatic_luks_digest "${pixmatic_luks}"
        fi)" || disk_digest=""
    if [[ "${disk_digest}" =~ ^[0-9a-f]{64}$ ]]; then
        msg2 "Fingerprint of the system disk: ${disk_digest}"
        install -Dm600 /dev/stdin "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/secureboot/disk.digest" <<< "${disk_digest}"
    else
        warning "No fingerprint of the system disk: the live system will only accept FIDO2 keys, not the disk PIN"
    fi
fi

# 3e. Clave de un solo uso que firma el squashfs de esta build. Solo en /run
# (tmpfs), y se borra al salir: nadie puede firmar otro squashfs para esta UKI.
# Sin caducidad: el initramfs la comprueba con el reloj del equipo, que puede
# estar mal, y la ISO tiene que seguir arrancando.
if [[ -n "${use_uki}" ]]; then
    msg2 "Creating the single-use key for the squashfs"
    [[ "$(stat -f -c %T /run)" == tmpfs ]] || die "/run is not a tmpfs"
    pix_build_dir="$(mktemp -d /run/pixmatic-build.XXXXXX)"
    trap 'rm -rf "${pix_build_dir}"' EXIT
    openssl req -x509 -newkey rsa:4096 -noenc -subj "/CN=pixmatic live squashfs" \
        -not_before 19700101000000Z -not_after 99991231235959Z \
        -keyout "${pix_build_dir}/cms.key" -out "${pix_build_dir}/cms.crt" 2> /dev/null \
        || die "Could not create the squashfs signing key"
    # Variables del profiledef.append.sh del componente (mkarchiso se ejecuta
    # con sudo, que no conserva el entorno)
    printf '\n# --- build.sh ---\npixmatic_dir=%q\npixmatic_build_dir=%q\npixmatic_keys_dir=%q\npixmatic_sign=%q\n' \
        "${pix_dir}" "${pix_build_dir}" "${keys_dir}" "${pix_sign}" >> "${tree_dir}/archiso/profiledef.sh"
fi

# 4. profiledef.sh
for layer in "${layers[@]}"; do
    if [[ -f "${layer}/profiledef.append.sh" ]]; then
        printf '\n# --- %s/profiledef.append.sh ---\n' "$(layer_name "${layer}")" >> "${tree_dir}/archiso/profiledef.sh"
        cat "${layer}/profiledef.append.sh" >> "${tree_dir}/archiso/profiledef.sh"
    fi
done

# 5. settings.jsonc va tal cual (con comentarios, para editarlo en el live);
# pixmatic-install quita las líneas // al leerlo. Aquí solo se valida igual
# que lo hará el instalador, para no generar una ISO con un fichero roto.
if [[ -n "${settings_file}" ]]; then
    msg2 "Installing settings.jsonc [$(layer_name "${settings_file}")]"
    grep -Ev '^[[:space:]]*//' "${settings_file}" | jq -e 'type == "object"' > /dev/null \
        || die "%s is not a JSON object once // lines are removed" "${settings_file}"
    install -Dm600 "${settings_file}" "${tree_dir}/archiso/airootfs/etc/pixmatic/settings.jsonc"
fi

# Los paquetes x86-64-v3 (repos $arch_v3 en el pacman.conf de build) ejecutan
# sus scriptlets y hooks en el host durante la build: tiene que soportar -v3.
if grep -q 'arch_v3' "${tree_dir}/archiso/pacman.conf" \
        && ! /lib/ld-linux-x86-64.so.2 --help | grep -q 'x86-64-v3 (supported'; then
    die "This host's CPU does not support x86-64-v3, required to build the ISO with -v3 packages"
fi

# 6. Funciones que sustituyen a las de upstream (se cargan al final de util-iso.sh)
printf '\nimport "%s"\n' "${pix_dir}/gen_iso_fn.sh" "${pix_dir}/trap_exit.sh" >> "${tree_dir}/util-iso.sh"
if [[ -n "${prepare_layer}" ]]; then
    printf '\nimport "%s"\n' "${prepare_layer}/prepare_profile.sh" >> "${tree_dir}/util-iso.sh"
fi

# 7. Build
msg "Running buildiso.sh -p ${buildiso_profile}"
cd "${tree_dir}"
# El resultado se comprueba por la ISO generada (el árbol es nuevo), no solo
# por el código de salida.
rc=0
./buildiso.sh "${buildiso_args[@]}" -p "${buildiso_profile}" || rc=$?

if [[ ! -f "${tree_dir}/out/${buildiso_profile}/${iso_name}.iso" ]]; then
    die "buildiso.sh did not produce ${iso_name}.iso (exit code ${rc})"
fi
# Con nombre fijo, la build nueva sustituye a la anterior; se borran antes sus
# ficheros para no dejar restos que ya no se generen (p. ej. un .sig viejo).
rm -f "${out_dir}/${iso_name}".*
mv "${tree_dir}/out/${buildiso_profile}"/* "${out_dir}/"
[[ -n "${SUDO_USER}" ]] && chown -R "${SUDO_USER}:" "${out_dir}"
msg "ISO in [${out_dir}]"

# 8. Volcado en la partición interna. Si falla o no se confirma, la ISO ya
# está en su sitio y se puede repetir solo este paso con write-partition.sh.
if [[ -n "${write_partition}" ]]; then
    "${pix_dir}/write-partition.sh" "${write_args[@]}" "${out_dir}/${iso_name}.iso"
fi
