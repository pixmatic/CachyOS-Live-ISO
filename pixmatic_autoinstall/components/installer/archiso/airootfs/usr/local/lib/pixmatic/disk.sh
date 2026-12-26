# shellcheck shell=bash
#
# Disco del sistema instalado (decisiones §12): preparado aparte, una sola
# vez, por un script externo (GPT con ESP y raíz LUKS2 con sus métodos de
# desbloqueo). Ni el instalador ni el rescate particionan ni tocan la
# cabecera LUKS: el instalador solo formatea la ESP y el contenido del LUKS.
# Lo usan pixmatic-install, pixmatic-rescue y pixmatic-menu. Se carga con
# ".", no se ejecuta.

# Tipos GPT de la Discoverable Partitions Specification: ESP y raíz x86-64
# (gpt-auto monta la ESP en /boot y desbloquea y monta la raíz sin fstab ni
# root= en la cmdline)
pixmatic_esp_type="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
pixmatic_root_type="4f68bce3-e8cd-4db1-96e7-fbcaf984b709"
# Etiqueta de la cabecera LUKS2 que pone el script de preparación
pixmatic_luks_label="cachyos-luks"

# GUID de la GPT del disco del sistema: lo fija el script de preparación
# (DISK_GUID), así que no cambia al regenerar el disco (decisiones §16)
pixmatic_disk_guid="470d4069-e7a4-4378-83f9-86418b5e8176"

# Las dos particiones del disco preparado (las rellena pixmatic_disk_check):
# ESP = partición 1, LUKS2 = partición 2
pixmatic_esp=""
pixmatic_luks=""

# Dispositivo (/dev/nvmeXnY, que cambia entre arranques) del disco con el GUID
# ${pixmatic_disk_guid}, leído de cada disco con blkid -p, no de la caché de
# udev. Sale con error si no hay ninguno o si hay varios (un clon).
pixmatic_find_disk() {
    local dev found=()
    while read -r dev; do
        [[ $(blkid -p -o value -s PTUUID "${dev}" 2> /dev/null || true) != "${pixmatic_disk_guid}" ]] \
            || found+=("${dev}")
    done < <(lsblk -dnpo NAME,TYPE | awk '$2 == "disk" { print $1 }')
    case ${#found[@]} in
        1) echo "${found[0]}" ;;
        0) echo "ERROR: no disk with GPT GUID ${pixmatic_disk_guid}" >&2
           echo "       Prepare the disk first (GPT, ESP and LUKS2) with the disk setup script." >&2
           return 1 ;;
        *) echo "ERROR: several disks with GPT GUID ${pixmatic_disk_guid}: ${found[*]}" >&2; return 1 ;;
    esac
}

_pixmatic_bad() {  # <mensaje>: error de un disco sin preparar (usa ${disk})
    echo "ERROR: ${disk}: $*" >&2
    echo "       Prepare the disk first (GPT, ESP and LUKS2) with the disk setup script." >&2
}

# Comprueba que <disco> es el disco preparado y fija pixmatic_esp y
# pixmatic_luks. No escribe nada. Con "tpm2-optional" no exige el token
# TPM2 (para volver a inscribirlo: pixmatic-rescue tpm). Se lee del disco
# con blkid -p, no de la caché de udev (lsblk puede mostrar datos viejos
# tras reparticionar).
pixmatic_disk_check() {  # <disco> [tpm2-optional]
    local disk="$1" esp luks meta tpm2_optional=false
    [[ ${2:-} == tpm2-optional ]] && tpm2_optional=true
    pixmatic_esp="" pixmatic_luks=""
    [[ -b ${disk} && $(lsblk -dno TYPE "${disk}") == disk ]] \
        || { echo "ERROR: ${disk}: not found or not a disk" >&2; return 1; }
    esp="$(lsblk -lnpo NAME,PARTN "${disk}" | awk '$2 == 1 { print $1 }')"
    luks="$(lsblk -lnpo NAME,PARTN "${disk}" | awk '$2 == 2 { print $1 }')"
    [[ -b ${esp} && $(blkid -p -o value -s PART_ENTRY_TYPE "${esp}" || true) == "${pixmatic_esp_type}" ]] \
        || { _pixmatic_bad "partition 1 is not an EFI System Partition"; return 1; }
    [[ -b ${luks} && $(blkid -p -o value -s PART_ENTRY_TYPE "${luks}" || true) == "${pixmatic_root_type}" ]] \
        || { _pixmatic_bad "partition 2 is not a Linux root (x86-64) partition"; return 1; }
    cryptsetup isLuks --type luks2 "${luks}" \
        || { _pixmatic_bad "partition 2 is not LUKS2"; return 1; }
    [[ $(blkid -p -o value -s LABEL "${luks}" || true) == "${pixmatic_luks_label}" ]] \
        || { _pixmatic_bad "LUKS2 label is not ${pixmatic_luks_label}"; return 1; }
    meta="$(cryptsetup luksDump --dump-json-metadata "${luks}")"
    [[ ${tpm2_optional} == true ]] \
        || jq -e 'any(.tokens[]; .type == "systemd-tpm2" and .["tpm2-pin"] == true)' <<< "${meta}" > /dev/null \
        || { _pixmatic_bad "no TPM2 token with PIN in the LUKS2 header"; return 1; }
    # TRIM a través de dm-crypt (decisiones §4): lo guarda la cabecera
    jq -e '.config.flags // [] | index("allow-discards")' <<< "${meta}" > /dev/null \
        || { _pixmatic_bad "the LUKS2 header lacks the allow-discards flag"; return 1; }
    pixmatic_esp="${esp}"
    pixmatic_luks="${luks}"
}

# Abre el LUKS2 <partición> como /dev/mapper/<nombre>, siempre con
# intervención del usuario: TPM2 + PIN; si falla, una llave FIDO2 (PIN y
# toque); si falla, la clave de recuperación, solo si hay una inscrita (el
# script de preparación ya no la crea, decisiones §17). Las opciones persistentes de la
# cabecera (allow-discards, sin workqueues) se aplican solas. --token-only
# con --token-type: cryptsetup pide el PIN de ese tipo de token y no pasa a
# pedir la frase; cada tipo se prueba aparte para que el PIN del TPM no se
# envíe a una llave FIDO2 (gastaría sus intentos). Vale también para un LUKS2
# en un fichero (db.luks, secureboot.sh); si no tiene ningún token (claves de
# prueba), pide la frase. Las opciones extra se pasan a "cryptsetup open".
pixmatic_luks_open() {  # <partición o fichero> <nombre> [opciones de cryptsetup]
    local part="$1" name="$2" types
    shift 2
    types=" $(cryptsetup luksDump --dump-json-metadata "${part}" \
        | jq -r '[.tokens[].type] | unique | join(" ")') "
    if [[ ${types} == *" systemd-tpm2 "* ]]; then
        echo "Unlocking ${part} with the TPM2: enter the PIN"
        cryptsetup open "$@" --token-only --token-type systemd-tpm2 "${part}" "${name}" && return 0
        echo "WARNING: TPM2 unlock failed"
    fi
    if [[ ${types} == *" systemd-fido2 "* ]]; then
        echo "Unlocking ${part} with a FIDO2 key: connect ONE key, enter its PIN and touch it"
        cryptsetup open "$@" --token-only --token-type systemd-fido2 "${part}" "${name}" && return 0
        echo "WARNING: FIDO2 unlock failed"
    fi
    [[ ${types} == *" systemd-recovery "* || -z ${types// /} ]] || return 1
    # Sin preferencia de token, cryptsetup solo prueba los que no piden PIN
    # (ninguno) y después pide la frase: la clave de recuperación vale como tal
    echo "Unlocking ${part} with the recovery key or passphrase"
    cryptsetup open "$@" "${part}" "${name}"
}
