#!/bin/bash
#
# Lo que build.sh necesita hacer como root en el anfitrión, fuera del
# contenedor de build. No se usa a mano.
#
#   host-root.sh digest                       huella del disco del sistema
#   host-root.sh signer <claves> <dir> <pid>  abre <claves>/secrets.luks (llave
#       FIDO2) y vuelve, dejando un proceso con la clave db en /run. Ese proceso
#       espera a <dir>/unsigned.efi, deja signed.efi (o failed, con el error) y
#       borra la clave. También la borra si desaparecen <dir> o el proceso <pid>

set -euo pipefail

self="$(realpath "$0")"
lib_dir="$(dirname "${self}")/components/installer/archiso/airootfs/usr/local/lib/pixmatic"
(( EUID == 0 )) || { echo "ERROR: ${0##*/} must run as root" >&2; exit 1; }
# Funciones del live: disco, y abrir secrets.luks y comprobar la clave
. "${lib_dir}/disk.sh"
. "${lib_dir}/secureboot.sh"

# <dir> es del usuario: se lee y se escribe como él, para que un enlace no lleve
# a root a otro sitio
as_caller() { setpriv --reuid="${SUDO_UID:?}" --regid="${SUDO_GID:?}" --clear-groups -- "$@"; }
put() { as_caller bash -c 'cat > "$1.tmp" && mv "$1.tmp" "$1"' _ "$1"; }  # <fichero>, por stdin

sign() {  # <dir>
    as_caller cat "$1/unsigned.efi" > "${pixmatic_sb_run}/unsigned.efi" \
        && /usr/lib/systemd/systemd-sbsign sign --private-key "${pixmatic_sb_run}/db.key" \
            --certificate "${pixmatic_sb_run}/db.pem" --output "${pixmatic_sb_run}/signed.efi" \
            "${pixmatic_sb_run}/unsigned.efi" \
        && pixmatic_sb_verify "${pixmatic_sb_run}/signed.efi"
}

case "${1:-} $#" in
    "digest 1")
        disk="$(pixmatic_find_disk)"
        pixmatic_disk_check "${disk}" tpm2-optional
        pixmatic_luks_digest "${pixmatic_luks}"
        ;;
    "signer 4")
        pixmatic_sb_dir="$2"
        # Lo hereda el proceso que espera: una sola build firmando a la vez
        exec 9> "${pixmatic_sb_run}.lock"
        flock -n 9 || { echo "ERROR: another build is using the signing key" >&2; exit 1; }
        trap 'pixmatic_sb_cleanup || true' EXIT
        trap 'exit 1' INT TERM HUP
        pixmatic_sb_load || { echo "ERROR: no Secure Boot signing key" >&2; exit 1; }
        # Otra sesión: ni Ctrl-C ni el cierre del terminal le impiden borrar la clave
        setsid --fork "${self}" wait-uki "$2" "$3" "$4" < /dev/null &> /dev/null
        trap - EXIT
        ;;
    "wait-uki 4")
        pixmatic_sb_dir="$2"
        trap 'pixmatic_sb_cleanup || true' EXIT
        trap 'exit 1' INT TERM HUP
        while [[ -d "$3" ]] && kill -0 "$4" 2> /dev/null; do
            if [[ -e "$3/unsigned.efi" ]]; then
                if log="$(sign "$3" 2>&1)"; then
                    put "$3/signed.efi" < "${pixmatic_sb_run}/signed.efi"
                else
                    put "$3/failed" <<< "${log}"
                fi
                break
            fi
            sleep 0.5
        done
        ;;
    *) echo "Usage: ${0##*/} digest | signer <keys dir> <exchange dir> <pid>" >&2; exit 1 ;;
esac
