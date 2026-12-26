# shellcheck shell=bash
#
# Clave db de Secure Boot en el live (decisiones §18). Lo usan
# pixmatic-install, pixmatic-rescue, pixmatic-menu y pixmatic-gate. Se carga con ".", no se ejecuta;
# necesita pixmatic_luks_open (disk.sh).
#
# build.sh deja aquí db.luks (LUKS2 en un fichero, con la clave privada) y
# db.pem (el certificado). La clave sin cifrar solo pasa por /run.

pixmatic_sb_dir="/usr/local/share/pixmatic/secureboot"
pixmatic_sb_run="/run/pixmatic-secureboot"   # tmpfs, solo root
# db.luks abierto. Lo deja así pixmatic-gate si se entra con una llave, para que el
# instalador no la vuelva a pedir
pixmatic_sb_mapper="pixmatic-db"

# Borra la clave de /run. Se puede llamar siempre.
_pixmatic_sb_wipe() {
    if mountpoint -q "${pixmatic_sb_run}/mnt"; then
        umount "${pixmatic_sb_run}/mnt" || return 1   # sin esto, rm entraría en el montaje
    fi
    rm -rf "${pixmatic_sb_run}"
}

# Borra la clave de /run y cierra db.luks. Se puede llamar siempre.
pixmatic_sb_cleanup() {
    _pixmatic_sb_wipe || return 1
    [[ ! -e /dev/mapper/${pixmatic_sb_mapper} ]] || cryptsetup close "${pixmatic_sb_mapper}"
}

# Abre db.luks (llave FIDO2), si no lo está ya, comprueba que la clave corresponde a db.pem y
# deja db.key y db.pem en ${pixmatic_sb_run}. Cierra db.luks al acabar. Quien
# la llama tiene que tener pixmatic_sb_cleanup en un trap EXIT.
pixmatic_sb_load() {
    local src="${pixmatic_sb_run}/mnt/keys/db" pub
    _pixmatic_sb_wipe || return 1
    install -d -m700 "${pixmatic_sb_run}" "${pixmatic_sb_run}/mnt" || return 1
    [[ -e /dev/mapper/${pixmatic_sb_mapper} ]] \
        || pixmatic_luks_open "${pixmatic_sb_dir}/db.luks" "${pixmatic_sb_mapper}" --readonly \
        || { echo "ERROR: could not open the Secure Boot key (db.luks)" >&2; return 1; }
    mount -o ro,nosuid,nodev,noexec "/dev/mapper/${pixmatic_sb_mapper}" "${pixmatic_sb_run}/mnt" || return 1
    install -m600 "${src}/db.key" "${pixmatic_sb_run}/db.key" || return 1
    install -m600 "${pixmatic_sb_dir}/db.pem" "${pixmatic_sb_run}/db.pem" || return 1
    umount "${pixmatic_sb_run}/mnt" || return 1
    cryptsetup close "${pixmatic_sb_mapper}" || return 1
    pub="$(openssl pkey -in "${pixmatic_sb_run}/db.key" -pubout)" || return 1
    [[ -n ${pub} && ${pub} == "$(openssl x509 -in "${pixmatic_sb_run}/db.pem" -noout -pubkey)" ]] \
        || { echo "ERROR: db.key does not match db.pem" >&2; return 1; }
}

# La UKI <fichero> está firmada con nuestra db
pixmatic_sb_verify() {  # <fichero>
    sbverify --cert "${pixmatic_sb_dir}/db.pem" "$1"
}
