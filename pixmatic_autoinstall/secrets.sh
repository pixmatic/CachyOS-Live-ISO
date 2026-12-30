#!/bin/bash
#
# Mete y saca secretos de secrets/secrets.luks, que solo abren las llaves FIDO2
# (secrets-keys.sh). Dentro hay un ext4 pequeño, con un directorio por uso.
#
# Uso (como usuario normal; pide sudo para abrir y montar):
#   ./pixmatic_autoinstall/secrets.sh format    crea el ext4, una sola vez
#   ./pixmatic_autoinstall/secrets.sh open      lo abre en /run/pixmatic-secrets
#   ./pixmatic_autoinstall/secrets.sh add-p12 <fichero.p12> <nombre>
#                             con el contenedor abierto, guarda el certificado en
#                             certificates/<nombre>.p12, sin contraseña. El
#                             original no se toca
#   ./pixmatic_autoinstall/secrets.sh close     lo desmonta y lo cierra
#
# Mientras está abierto, cualquier programa del usuario puede leerlo.

set -Eeuo pipefail
umask 077

img="$(dirname "$(realpath "$0")")/secrets/secrets.luks"
mapper="pixmatic-secrets"
dev="/dev/mapper/${mapper}"
mnt="/run/pixmatic-secrets"

die() { echo "ERROR: $*" >&2; exit 1; }
trap 'echo "ERROR: línea ${LINENO}: ${BASH_COMMAND}" >&2' ERR

(( EUID != 0 )) || die "ejecútalo sin sudo: lo pide cuando hace falta"
[[ -f ${img} ]] || die "falta ${img}"

unlock() {
    local n
    [[ ! -e ${dev} ]] || die "ya está abierto: ciérralo con close"
    n="$(fido2-token -L | wc -l)"
    (( n == 1 )) || die "tiene que haber UNA llave FIDO2 conectada (hay ${n})"
    echo "Escribe el PIN de la llave y tócala cuando parpadee."
    sudo cryptsetup open --token-only --token-type systemd-fido2 "${img}" "${mapper}"
}

close_box() {
    ! mountpoint -q "${mnt}" || sudo umount "${mnt}"
    [[ ! -d ${mnt} ]] || sudo rmdir "${mnt}"
    [[ ! -e ${dev} ]] || sudo cryptsetup close "${mapper}"
}

fs_type() { sudo blkid -p -s TYPE -o value "${dev}" || true; }

format() {
    local type
    unlock
    trap close_box EXIT
    type="$(fs_type)"
    [[ -z ${type} ]] || die "ya tiene un sistema de ficheros (${type}); no se toca"
    # Sin diario ni espacio reservado: son 16 MiB
    sudo mkfs.ext4 -q -O ^has_journal -m 0 -L pixmatic-sec -E "root_owner=${UID}:$(id -g)" "${dev}"
    echo "Listo: ${img} tiene un ext4 vacío"
}

open_box() {
    unlock
    trap close_box EXIT
    [[ $(fs_type) == ext4 ]] || die "no tiene sistema de ficheros: usa format"
    sudo mkdir -m700 "${mnt}"
    sudo mount -t ext4 -o nosuid,nodev,noexec,noatime "${dev}" "${mnt}"
    chmod 700 "${mnt}"
    trap - EXIT
    echo "Abierto en ${mnt}. Al terminar: ${0##*/} close"
}

add_p12() {  # <fichero.p12> <nombre>
    local src="$1" dest="${mnt}/certificates/$2.p12"
    mountpoint -q "${mnt}" || die "no está abierto: usa open"
    [[ -f ${src} ]] || die "no existe ${src}"
    [[ $2 =~ ^[A-Za-z0-9_-]+$ ]] || die "nombre: solo letras sin acentos, números, - y _"
    [[ ! -e ${dest} ]] || die "ya existe ${dest}: bórralo antes para sustituirlo"
    [[ $(stat -f -c %T "${XDG_RUNTIME_DIR:-/}") == tmpfs ]] || die "XDG_RUNTIME_DIR no es un tmpfs"
    work="$(mktemp -d "${XDG_RUNTIME_DIR}/pixmatic-secrets.XXXXXX")"
    trap 'rm -rf "${work}"' EXIT

    # -legacy: los .p12 antiguos usan RC2 o 3DES
    echo "Contraseña actual de ${src}:"
    openssl pkcs12 -legacy -in "${src}" -noenc -out "${work}/pem"
    openssl pkcs12 -export -in "${work}/pem" -passout pass: -out "${work}/p12"
    # El resultado se abre sin contraseña y tiene la clave de su certificado
    openssl pkcs12 -in "${work}/p12" -passin pass: -noenc -nocerts 2> /dev/null \
        | openssl pkey -pubout -out "${work}/key.pub"
    openssl pkcs12 -in "${work}/p12" -passin pass: -clcerts -nokeys -out "${work}/cert"
    openssl x509 -in "${work}/cert" -noout -pubkey | cmp -s - "${work}/key.pub" \
        || die "la clave no corresponde al certificado"

    mkdir -p "${dest%/*}"
    cp "${work}/p12" "${dest}"
    sync -f "${dest}"
    echo "Guardado en ${dest}:"
    openssl x509 -in "${work}/cert" -noout -enddate
    openssl pkey -pubin -in "${work}/key.pub" -noout -text | head -n 1
}

case "${1:-} $#" in
    "format 1") format ;;
    "open 1") open_box ;;
    "add-p12 3") add_p12 "$2" "$3" ;;
    "close 1") close_box; echo "Cerrado" ;;
    *) echo "Uso: ${0##*/} format | open | add-p12 <fichero.p12> <nombre> | close" >&2; exit 1 ;;
esac
