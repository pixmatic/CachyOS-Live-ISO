# shellcheck shell=bash
#
# Arranque del sistema instalado (decisiones §9): una UKI en la ESP, cargada
# directamente por el firmware desde una entrada UEFI. Lo usan pixmatic-install
# (al instalar) y pixmatic-rescue (al regenerar el arranque desde el live), así
# que la entrada sale siempre igual. Se carga con ".", no se ejecuta.
#
# Una entrada UEFI creada con efibootmgr identifica la ESP por el GUID de su
# partición, no por el número de disco: "HD(<n.º>,GPT,<PARTUUID>,<inicio>,
# <tamaño>)/\EFI\...". El orden en que el firmware (o Linux) enumere los
# discos no le afecta; reparticionar sí, porque las particiones nuevas tienen
# GUID nuevos.
#
# En las tuberías, awk y no grep: grep sale con 1 si no queda ninguna línea
# y, con pipefail y errtrace, la trampa ERR lo mostraría como error. Los
# valores van a awk por el entorno: awk -v interpretaría las barras
# invertidas de las rutas UEFI.

# UKI que genera mkinitcpio con el preset que escribe pixmatic-install
# (default_uki), relativa a la ESP: la ruta de arranque por defecto
# (removable), que el firmware encuentra aunque pierda la entrada UEFI.
pixmatic_uki="EFI/BOOT/BOOTX64.EFI"
# Nombre de la entrada UEFI. Provisional, para las pruebas: el gestor de
# arranque del equipo de pruebas la arranca por este nombre (Limine,
# protocolo efi_boot_entry, common/protos/efi_boot_entry.c), así que tiene
# que ser único. Limine solo busca entre las entradas de BootOrder, en su
# orden, compara el nombre sin distinguir mayúsculas (ASCII), no mira si la
# entrada está activa y, si hay varias, arranca la primera.
pixmatic_boot_label="CachyOS Prueba"

# Borra las entradas UEFI que apuntan a alguna de las particiones dadas, se
# llamen como se llamen. pixmatic-install la llama al reparticionar con los
# PARTUUID que tenía el disco: esas entradas eran del sistema que se acaba de
# sobrescribir y ya no pueden arrancar nada. Sin argumentos no hace nada.
pixmatic_boot_remove_partuuids() {  # <PARTUUID>...
    local bootnum line
    (($#)) || return 0
    while IFS=$'\t' read -r bootnum line; do
        echo "Removing UEFI entry of an erased partition: ${line}"
        efibootmgr -q -b "${bootnum}" -B
    done < <(efibootmgr | GUIDS="$*" awk '
        BEGIN { n = split(tolower(ENVIRON["GUIDS"]), guid, " ") }
        /^Boot[0-9A-Fa-f]{4}[* ] / {
            l = tolower($0)
            for (i = 1; i <= n; i++)
                if (index(l, "gpt," guid[i] ",")) { print substr($0, 5, 4) "\t" $0; break }
        }')
}

# Deja una única entrada UEFI ${pixmatic_boot_label}, activa y en BootOrder,
# que arranca la UKI de la ESP dada. Si ya hay una así (mismo PARTUUID y misma
# UKI; p. ej. al regenerar el arranque), se conserva con su número y su
# posición en BootOrder (si no está en BootOrder, se añade la primera). Las
# demás con esa etiqueta, sin distinguir mayúsculas como Limine (otra ESP u
# otra UKI, inactivas o repetidas), se borran, porque tiene que ser única. Si
# no queda ninguna, se crea, primera en BootOrder. Sin argumentos: sin Secure Boot,
# systemd-stub usaría los argumentos de la entrada en lugar de la cmdline de
# la UKI. La UKI, relativa a la ESP, es $3 o, si no se pasa, ${pixmatic_uki}
# (el rescate pasa la del preset del sistema, que en instalaciones antiguas
# está en EFI/Linux/).
pixmatic_boot_entry() {  # <disco> <número de partición de la ESP> [UKI]
    local disk="$1" part="$2" uki="${3:-${pixmatic_uki}}"
    local loader="\\${uki//\//\\}" esp partuuid action bootnum kept=""
    esp="$(lsblk -lnpo NAME,PARTN "${disk}" | awk -v n="${part}" '$2 == n { print $1 }')"
    partuuid="$(lsblk -dno PARTUUID "${esp}" 2> /dev/null || true)"
    if [[ -z ${partuuid} ]]; then
        echo "ERROR: partition ${part} of ${disk} not found or without PARTUUID" >&2
        return 1
    fi
    # Líneas "Boot0003* <etiqueta><TAB>HD(...)/\EFI\...": "*" si está activa,
    # espacio si no; el firmware puede pasar la ruta a mayúsculas y añadir
    # datos opcionales tras ella
    while read -r action bootnum; do
        if [[ ${action} == keep ]]; then
            kept="${bootnum}"
            echo "UEFI entry Boot${bootnum} (${pixmatic_boot_label}) already boots ${loader}: kept"
        else
            efibootmgr -q -b "${bootnum}" -B
        fi
    done < <(efibootmgr | LABEL="${pixmatic_boot_label}" GUID="${partuuid}" LOADER="${loader}" awk '
        /^Boot[0-9A-Fa-f]{4}[* ] / {
            name = substr($0, 11); sub(/\t.*/, "", name)
            if (tolower(name) != tolower(ENVIRON["LABEL"])) next
            l = tolower($0)
            same = substr($0, 9, 1) == "*" \
                && index(l, "gpt," tolower(ENVIRON["GUID"]) ",") \
                && index(l, ")/" tolower(ENVIRON["LOADER"]))
            print (same && !kept ? "keep" : "delete"), substr($0, 5, 4)
            if (same) kept = 1
        }')
    if [[ -z ${kept} ]]; then
        efibootmgr -q --create --disk "${disk}" --part "${part}" \
            --label "${pixmatic_boot_label}" --loader "${loader}"
    else
        # Limine no la vería fuera de BootOrder
        local order
        order="$(efibootmgr | awk '/^BootOrder: / { print $2 }')"
        if [[ ,${order^^}, != *,${kept^^},* ]]; then
            echo "Adding Boot${kept} to BootOrder"
            efibootmgr -q -o "${kept}${order:+,${order}}"
        fi
    fi
}
