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
#      y compila los paquetes propios que listen los packages.local de las
#      capas (packages/<nombre>/, o la receta de otro proyecto), en
#      /usr/local/share/pixmatic/packages/
#      y copia los ficheros de secretos de los secureboot.list,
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
# Se ejecuta sin sudo. Los pasos 1 a 7 van en un contenedor de Podman sin root
# (container/), en el que este mismo script se vuelve a ejecutar. En el
# anfitrión, con sudo, solo la huella del disco, la firma de la UKI
# (host-root.sh) y el volcado (decisiones §36).
#
# Formato de las capas: docs/build.md, sección «Perfiles y componentes».
#
# Uso: ./pixmatic_autoinstall/build.sh -P <perfil> [-u] [-k <dir>] [-d] [-i] [opciones de buildiso.sh salvo -p]

set -e

pix_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src_dir="$(dirname "${pix_dir}")"

source "${src_dir}/util-msg.sh"
import "${src_dir}/util.sh"

usage() {
    echo "Usage: ${0##*/} -P <profile> [-u] [-k <dir>] [-d] [-i] [buildiso.sh options except -p]"
    echo '    -P <profile>       profile from pixmatic_autoinstall/profiles/ (required)'
    echo '    -u                 do not sign the UKI of the ISO (signed by default with components/secureboot)'
    echo '    -k <dir>           secrets.luks and db.pem (default: pixmatic_autoinstall/secrets)'
    echo '    -d                 also write the installer to its internal partition'
    echo '    -i                 rebuild the container image first (updates its tools)'
    echo '    -c, -r, -w, -v     passed to buildiso.sh (see ./buildiso.sh -h)'
    echo '    -h                 This help'
    exit $1
}

# -P, -u, -k, -d y -i son nuestros; el resto se reenvía a buildiso.sh (mismas letras que su
# getopts, salvo -p, que lo fija este script).
pix_profile=""
keys_dir=""
pix_sign=1
write_partition=""
rebuild_image=""
write_args=()
buildiso_args=()
while getopts 'P:p:k:udicvhrw' arg; do
    case "${arg}" in
        P) pix_profile="${OPTARG}" ;;
        u) pix_sign=0 ;;
        k) keys_dir="${OPTARG}" ;;
        d) write_partition=1 ;;
        i) rebuild_image=1 ;;
        p) die "-p is set by build.sh; use -P <profile> to choose a pixmatic profile" ;;
        h) usage 0 ;;
        \?) usage 1 ;;
        *) buildiso_args+=("-${arg}") ;;
    esac
done
shift $((OPTIND - 1))
buildiso_args+=("$@")

[[ -n "${pix_profile}" ]] || { error "A profile is required (-P <profile>)"; usage 1; }
if [[ -n "${PIXMATIC_CONTAINER}" ]]; then
    [[ -z "${write_partition}" ]] || die "-d is not available inside the container"
else
    (( EUID != 0 )) || die "Run it without sudo: it asks for it when needed"
    type -P podman > /dev/null || die "podman not found"
fi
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

# Paquetes propios (packages.local): "nombre", con la receta en
# packages/<nombre>/, o "nombre=ruta", con la de otro proyecto (ruta relativa a
# la raíz del repo). El contenedor solo ve esa receta, montada en recipes_run.
recipes_run="/run/pixmatic/recipes"
local_pkgs=()
external_pkgs=()
declare -A local_recipes=()
for layer in "${layers[@]}"; do
    [[ -f "${layer}/packages.local" ]] || continue
    while read -r entry; do
        pkg="${entry%%=*}"
        valid_name "${pkg}" || die "Invalid local package name [%s]" "${pkg}"
        [[ -z "${local_recipes[${pkg}]}" ]] || die "Local package listed twice: [%s]" "${pkg}"
        if [[ "${entry}" != *=* ]]; then
            recipe="${pix_dir}/packages/${pkg}"
        elif [[ -n "${PIXMATIC_CONTAINER}" ]]; then
            recipe="${recipes_run}/${pkg}"
        else
            recipe="${src_dir}/${entry#*=}"
            external_pkgs+=("${pkg}")
        fi
        [[ -f "${recipe}/PKGBUILD" ]] || die "Local package not found: [%s]" "${recipe}/PKGBUILD"
        local_pkgs+=("${pkg}")
        local_recipes[${pkg}]="$(realpath "${recipe}")"
    done < <(list_entries "${layer}/packages.local")
done

# Secretos y certificado de Secure Boot (secureboot.list de las capas): se
# comprueban antes de construir.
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
[[ -n "${use_uki}" ]] || pix_sign=0
(( ! pix_sign )) || secureboot_files+=(secrets.luks db.pem)
if (( ${#secureboot_files[@]} )); then
    real_keys_dir="${pix_dir}/secrets"   # ignorado por Git
    [[ -n "${keys_dir}" ]] || keys_dir="${real_keys_dir}"
    for file in "${secureboot_files[@]}"; do
        [[ -s "${keys_dir}/${file}" ]] || die "[%s] not found (see -k)" "${keys_dir}/${file}"
    done
    keys_dir="$(realpath "${keys_dir}")"
    # Abierto con secrets.sh se copiaría a medio escribir, y no se podría firmar
    [[ ! -e /dev/mapper/pixmatic-secrets ]] || die "secrets.luks is open: close it with secrets.sh close"
    # La partición interna es la del equipo real: ahí solo vale la db real
    if [[ -n "${write_partition}" ]] && (( pix_sign )) \
            && ! cmp -s "${keys_dir}/db.pem" "${real_keys_dir}/db.pem"; then
        die "-d with keys other than %s: that installer would not boot" "${real_keys_dir}"
    fi
fi
if [[ -n "${use_uki}" && -n "${PIXMATIC_CONTAINER}" ]]; then
    type -P ukify > /dev/null || die "ukify not found: install systemd-ukify"
fi
# La firma y su comprobación se hacen en el anfitrión
if (( pix_sign )) && [[ -z "${PIXMATIC_CONTAINER}" ]]; then
    type -P sbverify > /dev/null || die "sbverify not found: install sbsigntools (or build with -u)"
fi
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

# En el anfitrión: ejecuta este script en el contenedor, y hace aquí lo que
# necesita root de verdad.
run_in_container() {
    local image old age created work name pid digest signed="" i path args mounts=()

    # to-host lo escribe el contenedor; from-host solo lo lee; private no lo ve
    [[ -d "${XDG_RUNTIME_DIR}" ]] || die "XDG_RUNTIME_DIR is not set"
    work="$(mktemp -d "${XDG_RUNTIME_DIR}/pixmatic-iso.XXXXXX")"
    name="${work##*/}"
    trap "podman rm -f -v -t 2 '${name}' &> /dev/null || true; rm -rf '${work}' \
        || podman unshare rm -rf '${work}'" EXIT
    trap 'exit 130' INT TERM HUP
    mkdir "${work}"/{to-host,from-host,private}

    if [[ -n "${use_uki}" ]]; then
        if [[ -f "${keys_dir}/disk.digest" ]]; then
            cp "${keys_dir}/disk.digest" "${work}/from-host/disk.digest"
        elif digest="$(sudo "${pix_dir}/host-root.sh" digest)"; then
            echo "${digest}" > "${work}/from-host/disk.digest"
        fi
    fi

    # La llave se pide ya, para que la build siga sola hasta el final
    if (( pix_sign )); then
        msg "Opening %s to sign the UKI at the end" "${keys_dir}/secrets.luks"
        sudo "${pix_dir}/host-root.sh" signer "${keys_dir}" "${work}/private" "$$" \
            || die "Could not open the signing key"
    fi

    # Imagen, con la huella de container/ en la etiqueta: si cambia, se rehace
    image="localhost/pixmatic-iso:$(cat "${pix_dir}"/container/* | sha256sum | cut -c1-12)"
    if [[ -n "${rebuild_image}" ]] || ! podman image exists "${image}"; then
        msg "Building the container image [${image}]"
        old="$(podman images -q localhost/pixmatic-iso | sort -u)"
        podman build --pull=always --no-cache -t "${image}" \
            -v /usr/share/pacman/keyrings:/run/host-keyrings:ro "${pix_dir}/container" \
            || die "Could not build the container image"
        # Las versiones anteriores ya no se usan
        [[ -z "${old}" ]] || podman rmi -f ${old} > /dev/null || warning "Could not remove the old image"
    fi
    created="$(podman image inspect --format '{{.Created.Unix}}' "${image}")"
    age=$(( ($(date +%s) - created) / 86400 ))
    (( age < 30 )) || warning "The container image is %s days old: -i updates it" "${age}"

    # Solo lo que necesita la build: ni .git, ni los demás secretos o perfiles
    for path in "${src_dir}"/*.sh "${src_dir}/archiso" "${pix_dir}"/*.sh \
            "${pix_dir}"/{components,packages} "${profile_dir}"; do
        mounts+=(-v "${path}:/repo/${path#"${src_dir}/"}:ro")
    done
    for path in "${external_pkgs[@]}"; do
        mounts+=(-v "${local_recipes[${path}]}:${recipes_run}/${path}:ro")
    done
    args=(-P "${pix_profile}")
    (( pix_sign )) || args+=(-u)
    if (( ${#secureboot_files[@]} )); then
        args+=(-k /run/pixmatic/keys)
        for path in $(printf '%s\n' "${secureboot_files[@]}" | sort -u); do
            mounts+=(-v "${keys_dir}/${path}:/run/pixmatic/keys/${path}:ro")
        done
    fi
    mkdir -p "${out_dir}"

    msg "Building in the container"
    # Root ficticio: sin privilegios en el anfitrión. SYS_ADMIN y /proc sin
    # máscara, para los montajes de pacstrap. En segundo plano, para atender la
    # firma mientras tanto.
    podman run --rm --name "${name}" --pull=never --userns=keep-id:uid=1000,gid=1000 --user 0:0 \
        --cap-add SYS_ADMIN --security-opt unmask=ALL --tz=local \
        --tmpfs /run --tmpfs /tmp:exec,mode=1777 -v /repo/build -e SUDO_USER=builder \
        "${mounts[@]}" -v "${out_dir}:/repo/out/pixmatic" \
        -v "${work}/to-host:/run/pixmatic/to-host" -v "${work}/from-host:/run/pixmatic/from-host:ro" \
        "${image}" /repo/pixmatic_autoinstall/build.sh "${args[@]}" "${buildiso_args[@]}" < /dev/null &
    pid=$!
    # components/secureboot/profiledef.append.sh deja la UKI y espera la firma
    while kill -0 "${pid}" 2> /dev/null; do
        if (( pix_sign )) && [[ -z "${signed}" && -e "${work}/to-host/unsigned.efi" ]]; then
            signed=1
            msg "Signing the UKI"
            # Copia privada, que el contenedor no puede cambiar
            cp -P "${work}/to-host/unsigned.efi" "${work}/private/unsigned.tmp"
            [[ -f "${work}/private/unsigned.tmp" && ! -L "${work}/private/unsigned.tmp" ]] \
                || die "The container did not leave a regular file to sign"
            mv "${work}/private/unsigned.tmp" "${work}/private/unsigned.efi"
            for (( i = 0; i < 60; i++ )); do
                [[ ! -e "${work}/private/signed.efi" && ! -e "${work}/private/failed" ]] || break
                sleep 0.5
            done
            [[ ! -e "${work}/private/failed" ]] || cat "${work}/private/failed" >&2
            [[ -e "${work}/private/signed.efi" ]] || die "Could not sign the UKI"
            cp "${work}/private/signed.efi" "${work}/from-host/signed.tmp"
            mv "${work}/from-host/signed.tmp" "${work}/from-host/signed.efi"
        fi
        sleep 0.5
    done
    wait "${pid}" || die "The build failed in the container"
    [[ -f "${out_dir}/${iso_name}.iso" && ! -L "${out_dir}/${iso_name}.iso" ]] \
        || die "The container did not leave [%s]" "${out_dir}/${iso_name}.iso"
    msg "ISO in [${out_dir}]"

    # 8. Volcado en la partición interna. Si falla, la ISO ya está en su sitio y
    # se puede repetir solo este paso con write-partition.sh.
    if [[ -n "${write_partition}" ]]; then
        (( pix_sign )) || write_args+=("-u")
        "${pix_dir}/write-partition.sh" "${write_args[@]}" "${out_dir}/${iso_name}.iso"
    fi
}
if [[ -z "${PIXMATIC_CONTAINER}" ]]; then
    run_in_container
    exit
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
# dueño de la receta, en un directorio temporal. Van a la ISO con nombre fijo, para
# que el instalador los instale con pacman -U.
build_local_package() {  # <nombre> <directorio de la receta>
    local name="$1" recipe="$2" owner tmp file pkg built=()
    owner="$(stat -c %U "${recipe}")"
    [[ "${owner}" != root ]] || die "%s belongs to root: makepkg needs a regular user" "${recipe}"
    tmp="$(mktemp -d)"
    # El makepkg.conf de CachyOS compila para la CPU que construye; la ISO se
    # instala en otro equipo
    cat > "${tmp}/makepkg.conf" <<'EOF'
source /etc/makepkg.conf
for _conf in /etc/makepkg.conf.d/*.conf; do
    [[ ! -r "${_conf}" ]] || source "${_conf}"
done
unset _conf
CFLAGS="${CFLAGS/-march=native/-march=x86-64-v3}"
CXXFLAGS="${CXXFLAGS/-march=native/-march=x86-64-v3}"
RUSTFLAGS="${RUSTFLAGS/target-cpu=native/target-cpu=x86-64-v3}"
EOF
    chmod 644 "${tmp}/makepkg.conf"
    chown "${owner}:" "${tmp}"
    msg2 "Building local package [${name}]"
    # HOME: cargo guarda ahí lo que descarga, y runuser deja el de root
    if ! (cd "${recipe}" && runuser -u "${owner}" -- env HOME="${tmp}" BUILDDIR="${tmp}/build" \
            PKGDEST="${tmp}" SRCDEST="${tmp}" LOGDEST="${tmp}" PKGEXT=.pkg.tar.zst \
            makepkg --config "${tmp}/makepkg.conf" -f --noconfirm); then
        rm -rf "${tmp}"
        die "makepkg failed for %s" "${name}"
    fi
    # Una receta puede dar varios paquetes: cada fichero lleva el nombre del suyo
    for file in "${tmp}"/*.pkg.tar.zst; do
        pkg="${file##*/}"
        pkg="${pkg%-*-*-*}"   # sin versión, revisión ni arquitectura
        [[ -f "${file}" && "${pkg}" != *-debug ]] || continue
        install -Dm644 "${file}" "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/packages/${pkg}.pkg.tar.zst"
        built+=("${pkg}")
    done
    [[ " ${built[*]} " == *" ${name} "* ]] || die "makepkg did not build %s" "${name}"
    rm -rf "${tmp}"
}
for pkg in "${local_pkgs[@]}"; do
    build_local_package "${pkg}" "${local_recipes[${pkg}]}"
done

# 3c. Secretos y certificado de Secure Boot
for file in $(printf '%s\n' "${secureboot_files[@]}" | sort -u); do
    msg2 "Installing [${file}] from [${keys_dir}]"
    install -Dm600 "${keys_dir}/${file}" "${tree_dir}/archiso/airootfs/usr/local/share/pixmatic/secureboot/${file}"
done

# 3d. Huella del disco del sistema (pixmatic-gate): el PIN solo vale con él. La
# calcula el anfitrión (host-root.sh); si el directorio de claves trae
# disk.digest (p. ej. el del disco de una VM de prueba), se usa ese. Sin huella,
# el live solo admite llaves.
if [[ -n "${use_uki}" ]]; then
    disk_digest="$(cat /run/pixmatic/from-host/disk.digest 2> /dev/null)" || disk_digest=""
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
    printf '\n# --- build.sh ---\npixmatic_build_dir=%q\npixmatic_sign=%q\n' \
        "${pix_build_dir}" "${pix_sign}" >> "${tree_dir}/archiso/profiledef.sh"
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
# sus scriptlets y hooks durante la build: esta CPU tiene que soportar -v3.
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
