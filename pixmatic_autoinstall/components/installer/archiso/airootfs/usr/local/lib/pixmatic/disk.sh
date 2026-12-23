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

# Las dos particiones del disco preparado (las rellena pixmatic_disk_check):
# ESP = partición 1, LUKS2 = partición 2, por sus enlaces by-id
pixmatic_esp=""
pixmatic_luks=""

# Fichero local con el disco del equipo (no va en el repo, que es público):
# copia de pixmatic_autoinstall/.env que build.sh mete en la ISO. Formato
# en pixmatic_autoinstall/.env.example.
pixmatic_env="/etc/pixmatic/pixmatic.env"

# Valor de PIXMATIC_DISK en ${pixmatic_env} (o $1). Se lee sin ejecutar el
# fichero (no se carga con "."); vale con o sin comillas. Sale con error si
# falta el fichero o la variable.
pixmatic_config_disk() {  # [fichero .env]
    local env="${1:-${pixmatic_env}}" disk
    disk="$(sed -nE 's/^[[:space:]]*PIXMATIC_DISK=["'\'']?([^"'\'']*)["'\'']?[[:space:]]*$/\1/p' \
        "${env}" 2> /dev/null | tail -n1)"
    [[ -n ${disk} ]] || { echo "ERROR: ${env}: missing or without PIXMATIC_DISK" >&2; return 1; }
    echo "${disk}"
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
pixmatic_disk_check() {  # <disco by-id> [tpm2-optional]
    local disk="$1" esp="$1-part1" luks="$1-part2" meta tpm2_optional=false
    [[ ${2:-} == tpm2-optional ]] && tpm2_optional=true
    pixmatic_esp="" pixmatic_luks=""
    # Siempre por id: /dev/nvmeXnY cambia entre arranques
    [[ ${disk} == /dev/disk/by-id/* ]] \
        || { echo "ERROR: ${disk}: PIXMATIC_DISK must be a /dev/disk/by-id/ path" >&2; return 1; }
    [[ -b ${disk} && $(lsblk -dno TYPE "${disk}") == disk ]] \
        || { echo "ERROR: ${disk}: not found or not a disk" >&2; return 1; }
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
        || jq -e '[.tokens[].type] | index("systemd-tpm2")' <<< "${meta}" > /dev/null \
        || { _pixmatic_bad "no TPM2 token in the LUKS2 header"; return 1; }
    # TRIM a través de dm-crypt (decisiones §4): lo guarda la cabecera
    jq -e '.config.flags // [] | index("allow-discards")' <<< "${meta}" > /dev/null \
        || { _pixmatic_bad "the LUKS2 header lacks the allow-discards flag"; return 1; }
    pixmatic_esp="${esp}"
    pixmatic_luks="${luks}"
}

# Abre el LUKS2 <partición> como /dev/mapper/<nombre>, siempre con
# intervención del usuario: TPM2 + PIN; si falla, una llave FIDO2 (PIN y
# toque); si falla, la clave de recuperación. Las opciones persistentes de la
# cabecera (allow-discards, sin workqueues) se aplican solas. --token-only
# con --token-type: cryptsetup pide el PIN de ese tipo de token y no pasa a
# pedir la frase; cada tipo se prueba aparte para que el PIN del TPM no se
# envíe a una llave FIDO2 (gastaría sus intentos).
pixmatic_luks_open() {  # <partición> <nombre>
    local part="$1" name="$2" types
    types=" $(cryptsetup luksDump --dump-json-metadata "${part}" \
        | jq -r '[.tokens[].type] | unique | join(" ")') "
    if [[ ${types} == *" systemd-tpm2 "* ]]; then
        echo "Unlocking ${part} with the TPM2: enter the PIN"
        cryptsetup open --token-only --token-type systemd-tpm2 "${part}" "${name}" && return 0
        echo "WARNING: TPM2 unlock failed"
    fi
    if [[ ${types} == *" systemd-fido2 "* ]]; then
        echo "Unlocking ${part} with a FIDO2 key: connect ONE key, enter its PIN and touch it"
        cryptsetup open --token-only --token-type systemd-fido2 "${part}" "${name}" && return 0
        echo "WARNING: FIDO2 unlock failed"
    fi
    # Sin preferencia de token, cryptsetup solo prueba los que no piden PIN
    # (ninguno) y después pide la frase: la clave de recuperación vale como tal
    echo "Unlocking ${part} with the recovery key"
    cryptsetup open "${part}" "${name}"
}
