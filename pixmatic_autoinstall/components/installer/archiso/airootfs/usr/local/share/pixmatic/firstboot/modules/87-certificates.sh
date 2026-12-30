# Certificados personales (decisiones §35). El instalador los ha dejado en
# /var/lib/pixmatic/certificates y, solo si hay alguno, ha instalado pixmatic-certs.
# Firefox carga el módulo por su política (/etc/firefox/policies, del paquete).
installed pixmatic-certs || return 0
enable_unit pixmatic-certs.socket

# Chromium solo mira el almacén NSS del usuario. Ahí va el módulo, no las claves.
if installed chromium; then
    nssdb="${home}/.local/share/pki/nssdb"
    as_user mkdir -p "${home}/.local/share"
    as_user mkdir -p -m700 "${home}/.local/share/pki" "${nssdb}"
    [[ -e ${nssdb}/cert9.db ]] || as_user certutil -N -d "sql:${nssdb}" --empty-password
    as_user modutil -dbdir "sql:${nssdb}" -add pixmatic -force \
        -libfile /usr/lib/pixmatic/pixmatic-pkcs11.so < /dev/null
    grep -q '^library=/usr/lib/pixmatic/pixmatic-pkcs11.so' "${nssdb}/pkcs11.txt" \
        || die "the PKCS#11 module is not in ${nssdb}"
fi
