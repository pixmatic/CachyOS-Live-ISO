# shellcheck shell=bash
#
# Secretos en el live: la clave db de Secure Boot (decisiones §18), las claves de
# chezmoi (§26), los certificados (§35) y la clave de la RAID (§46). Lo usan
# pixmatic-install, pixmatic-rescue, pixmatic-menu y pixmatic-gate. Se carga con ".", no se ejecuta;
# necesita pixmatic_luks_open (disk.sh).
#
# build.sh deja aquí secrets.luks (LUKS2 en un fichero, con todos los secretos;
# secrets.sh) y db.pem (el certificado). Sin cifrar, solo pasan por /run.

pixmatic_sb_dir="/usr/local/share/pixmatic/secureboot"
pixmatic_sb_run="/run/pixmatic-secureboot"   # tmpfs, solo root
# secrets.luks abierto. Lo deja así pixmatic-gate si se entra con una llave, para que el
# instalador no la vuelva a pedir
pixmatic_sb_mapper="pixmatic-secrets"

# Borra los secretos de /run. Se puede llamar siempre.
_pixmatic_sb_wipe() {
    if mountpoint -q "${pixmatic_sb_run}/mnt"; then
        umount "${pixmatic_sb_run}/mnt" || return 1   # sin esto, rm entraría en el montaje
    fi
    rm -rf "${pixmatic_sb_run}"
}

# Borra los secretos de /run y cierra secrets.luks. Se puede llamar siempre.
pixmatic_sb_cleanup() {
    _pixmatic_sb_wipe || return 1
    [[ ! -e /dev/mapper/${pixmatic_sb_mapper} ]] || cryptsetup close "${pixmatic_sb_mapper}"
}

# Abre secrets.luks (llave FIDO2), si no lo está ya, comprueba que la clave corresponde a
# db.pem y deja db.key y db.pem en ${pixmatic_sb_run}, y en subdirectorios suyos, los
# ficheros de los otros directorios que se pidan (si existen: comprobarlo es cosa
# de quien la llama). Cierra secrets.luks al acabar. Quien la llama tiene que
# tener pixmatic_sb_cleanup en un trap EXIT.
pixmatic_sb_load() {  # [directorio...]
    local src="${pixmatic_sb_run}/mnt" pub dir
    _pixmatic_sb_wipe || return 1
    install -d -m700 "${pixmatic_sb_run}" "${pixmatic_sb_run}/mnt" || return 1
    [[ -e /dev/mapper/${pixmatic_sb_mapper} ]] \
        || pixmatic_luks_open "${pixmatic_sb_dir}/secrets.luks" "${pixmatic_sb_mapper}" --readonly \
        || { echo "ERROR: could not open the secrets (secrets.luks)" >&2; return 1; }
    mount -o ro,nosuid,nodev,noexec "/dev/mapper/${pixmatic_sb_mapper}" "${pixmatic_sb_run}/mnt" || return 1
    install -m600 "${src}/secureboot/db.key" "${pixmatic_sb_run}/db.key" || return 1
    for dir in "$@"; do
        [[ -d ${src}/${dir} ]] || continue
        install -d -m700 "${pixmatic_sb_run}/${dir}" || return 1
        find "${src}/${dir}" -maxdepth 1 -type f \
            -exec install -m600 -t "${pixmatic_sb_run}/${dir}" {} + || return 1
    done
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
