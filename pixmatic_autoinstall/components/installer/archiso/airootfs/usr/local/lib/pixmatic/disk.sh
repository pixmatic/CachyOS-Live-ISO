# shellcheck shell=bash
#
# Disco del sistema instalado (decisiones §12): preparado aparte, una sola
# vez, por un script externo (GPT con ESP y raíz LUKS2 con sus métodos de
# desbloqueo). Ni el instalador ni el rescate particionan. El instalador solo
# formatea la ESP y el contenido del LUKS, y borra de la cabecera LUKS el PIN
# del TPM anterior; el rescate no toca la cabecera.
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

# Nombre del LUKS2 del sistema abierto en el live, el que usa gpt-auto. Lo deja
# abierto pixmatic-gate al autenticarse; pixmatic-install y pixmatic-rescue lo
# aprovechan
pixmatic_root_mapper="root"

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
# pixmatic_luks. No escribe nada. No exige un PIN inscrito (token TPM2):
# se asocia desde CachyOS ya arrancado, si se quiere (decisiones §19). Se lee del disco
# con blkid -p, no de la caché de udev (lsblk puede mostrar datos viejos
# tras reparticionar).
pixmatic_disk_check() {  # <disco>
    local disk="$1" esp luks meta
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
    # TRIM a través de dm-crypt (decisiones §4): lo guarda la cabecera
    jq -e '.config.flags // [] | index("allow-discards")' <<< "${meta}" > /dev/null \
        || { _pixmatic_bad "the LUKS2 header lacks the allow-discards flag"; return 1; }
    pixmatic_esp="${esp}"
    pixmatic_luks="${luks}"
}

# Huella de la clave maestra de un LUKS2 (partición o copia de su cabecera): el
# "digest" con el que cryptsetup comprueba cualquier credencial. No es secreto,
# y copiarlo a otra cabecera no sirve sin la clave maestra. No cambia al
# inscribir o borrar credenciales, solo al rehacer el LUKS2. Se exige que haya
# un solo digest y un solo segmento, para que no quede otro sin comprobar.
pixmatic_luks_digest() {  # <partición o fichero>
    local meta digest
    meta="$(cryptsetup luksDump --dump-json-metadata "$1")" || return 1
    digest="$(jq -ecS 'if (.digests | length) == 1 and (.segments | length) == 1
                          and .digests["0"].segments == ["0"] and .segments["0"].type == "crypt"
                       then .digests["0"] | {type, hash, iterations, salt, digest}
                       else error("unexpected LUKS2 digests or segments") end' <<< "${meta}")" || return 1
    sha256sum <<< "${digest}" | cut -d' ' -f1
}

# El LUKS2 <partición> está abierto como /dev/mapper/${pixmatic_root_mapper}
pixmatic_luks_is_open() {  # <partición>
    [[ $(lsblk -lnpo NAME,TYPE "$1" | awk '$2 == "crypt" { print $1 }') == "/dev/mapper/${pixmatic_root_mapper}" ]]
}

# El PIN del TPM2 puede abrir <partición o cabecera> desde el live: hay token
# TPM2 y ninguno está ligado a PCR. Los del live nunca son los de CachyOS
# (decisiones §18): con el PIN ligado, ni el correcto abriría.
pixmatic_tpm2_usable() {  # <partición o fichero>
    cryptsetup luksDump --dump-json-metadata "$1" \
        | jq -e '[.tokens[] | select(.type == "systemd-tpm2")]
                 | length > 0 and all(.[]; ((.["tpm2-pcrs"] // []) + (.tpm2_pubkey_pcrs // [])) == []
                                           and (.tpm2_pcrlock // false) == false)' > /dev/null
}

# Abre el LUKS2 <partición> como /dev/mapper/<nombre>, siempre con
# intervención del usuario: TPM2 + PIN, salvo si está ligado a PCR;
# si falla, una llave FIDO2 (PIN y toque); si falla, la clave de recuperación, solo si hay una inscrita (el
# script de preparación ya no la crea, decisiones §17). Las opciones persistentes de la
# cabecera (allow-discards, sin workqueues) se aplican solas. --token-only
# con --token-type: cryptsetup pide el PIN de ese tipo de token y no pasa a
# pedir la frase; cada tipo se prueba aparte para que el PIN del TPM no se
# envíe a una llave FIDO2 (gastaría sus intentos). Vale también para un LUKS2
# en un fichero (secrets.luks, secureboot.sh); si no tiene ningún token (claves de
# prueba), pide la frase. Las opciones extra se pasan a "cryptsetup open".
pixmatic_luks_open() {  # <partición o fichero> <nombre> [opciones de cryptsetup]
    local part="$1" name="$2" types
    shift 2
    types=" $(cryptsetup luksDump --dump-json-metadata "${part}" \
        | jq -r '[.tokens[].type] | unique | join(" ")') "
    if [[ ${types} == *" systemd-tpm2 "* ]] && ! pixmatic_tpm2_usable "${part}"; then
        echo "The TPM2 PIN of ${part} is bound to the PCRs of the installed system: it does not work here"
    elif [[ ${types} == *" systemd-tpm2 "* ]]; then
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
