# shellcheck shell=bash
#
# Clave db de Secure Boot en el live (decisiones §18). Lo usan
# pixmatic-install y pixmatic-rescue. Se carga con ".", no se ejecuta;
# necesita pixmatic_luks_open (disk.sh).
#
# build.sh deja aquí db.luks (LUKS2 en un fichero, con la clave privada) y
# db.pem (el certificado). La clave sin cifrar solo pasa por /run.

pixmatic_sb_dir="/usr/local/share/pixmatic/secureboot"
pixmatic_sb_run="/run/pixmatic-secureboot"   # tmpfs, solo root
_pixmatic_sb_mapper="pixmatic-db"

# Borra la clave de /run y cierra db.luks. Se puede llamar siempre.
pixmatic_sb_cleanup() {
    if mountpoint -q "${pixmatic_sb_run}/mnt"; then
        umount "${pixmatic_sb_run}/mnt" || return 1   # sin esto, rm entraría en el montaje
    fi
    [[ ! -e /dev/mapper/${_pixmatic_sb_mapper} ]] || cryptsetup close "${_pixmatic_sb_mapper}" || return 1
    rm -rf "${pixmatic_sb_run}"
}

# Abre db.luks (llave FIDO2), comprueba que la clave corresponde a db.pem y
# deja db.key y db.pem en ${pixmatic_sb_run}. Cierra db.luks al acabar. Quien
# la llama tiene que tener pixmatic_sb_cleanup en un trap EXIT.
pixmatic_sb_load() {
    local src="${pixmatic_sb_run}/mnt/keys/db" pub
    pixmatic_sb_cleanup || return 1
    install -d -m700 "${pixmatic_sb_run}" "${pixmatic_sb_run}/mnt" || return 1
    pixmatic_luks_open "${pixmatic_sb_dir}/db.luks" "${_pixmatic_sb_mapper}" --readonly \
        || { echo "ERROR: could not open the Secure Boot key (db.luks)" >&2; return 1; }
    mount -o ro,nosuid,nodev,noexec "/dev/mapper/${_pixmatic_sb_mapper}" "${pixmatic_sb_run}/mnt" || return 1
    install -m600 "${src}/db.key" "${pixmatic_sb_run}/db.key" || return 1
    install -m600 "${pixmatic_sb_dir}/db.pem" "${pixmatic_sb_run}/db.pem" || return 1
    umount "${pixmatic_sb_run}/mnt" || return 1
    cryptsetup close "${_pixmatic_sb_mapper}" || return 1
    pub="$(openssl pkey -in "${pixmatic_sb_run}/db.key" -pubout)" || return 1
    [[ -n ${pub} && ${pub} == "$(openssl x509 -in "${pixmatic_sb_run}/db.pem" -noout -pubkey)" ]] \
        || { echo "ERROR: db.key does not match db.pem" >&2; return 1; }
}

# La UKI <fichero> está firmada con nuestra db
pixmatic_sb_verify() {  # <fichero>
    sbverify --cert "${pixmatic_sb_dir}/db.pem" "$1"
}

# Estado de Secure Boot en este arranque: "disabled", "enforced" o
# "unenforced". SecureBoot=1 no basta: con el preset "Hardware/OS
# Compatibility" de MSI también vale 1 y arranca lo que no está firmado
# (decisiones §18). "enforced" exige que el firmware haya medido en el PCR 7
# que validó algo con nuestra db: rEFInd o la UKI del live.
pixmatic_sb_state() {
    local vars="/sys/firmware/efi/efivars" cert db before owner size event log
    local guid_db="d719b2cb-3d3a-4596-a3bc-dad00e67656f"
    # Los 4 primeros bytes de efivarfs son los atributos
    [[ $(od -An -tu1 -j4 "${vars}/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" 2> /dev/null | tr -d ' ') == 1 ]] \
        || { echo disabled; return 0; }
    # Evento esperado: UEFI_VARIABLE_DATA con la entrada de nuestra db
    # (propietario y certificado), tal como está en la NVRAM
    cert="$(openssl x509 -in "${pixmatic_sb_dir}/db.pem" -outform DER | od -An -v -tx1 | tr -d ' \n')"
    db="$(od -An -v -tx1 -j4 "${vars}/db-${guid_db}" | tr -d ' \n')"
    before="${db%%"${cert}"*}"
    if [[ -n ${cert} && ${before} != "${db}" && ${#before} -ge 32 ]]; then
        owner="${before: -32}"
        size="$(printf '%016x' $(( (${#owner} + ${#cert}) / 2 )))"
        event="cbb219d73a3d9645a3bcdad00e67656f"   # guid_db en binario
        event+="0200000000000000"                   # longitud de "db"
        event+="${size:14:2}${size:12:2}${size:10:2}${size:8:2}${size:6:2}${size:4:2}${size:2:2}${size:0:2}"
        event+="64006200${owner}${cert}"
        event="$(printf '%b' "$(sed 's/../\\x&/g' <<< "${event}")" | sha256sum | cut -d' ' -f1)"
        # match: el registro cuadra con el valor real del PCR
        log="$(/usr/lib/systemd/systemd-pcrlock log --json=short 2> /dev/null)"
        if jq -e --arg d "${event}" \
                '[.log[] | select(.pcr == 7)] | all(.match) and any(.event == "efi-variable-authority" and .sha256 == $d)' \
                <<< "${log}" &> /dev/null; then
            echo enforced
            return 0
        fi
    fi
    echo unenforced
}
