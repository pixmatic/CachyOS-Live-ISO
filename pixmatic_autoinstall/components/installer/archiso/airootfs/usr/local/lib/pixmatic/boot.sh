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
# GUID nuevos. El disco del sistema se particiona una sola vez, fuera del
# instalador (decisiones §12): al reinstalar, el PARTUUID de la ESP no cambia
# y la entrada que ya existe se conserva.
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

# Gestor de arranque principal del equipo (independiente de este sistema,
# con su propia entrada para él): la entrada de la UKI va justo detrás de la
# suya en BootOrder, como arranque de emergencia (decisiones §12). Se busca
# por esta etiqueta, sin distinguir mayúsculas.
pixmatic_main_loader_label="rEFInd"

# Coloca Boot<n.º> justo detrás de la primera entrada de
# ${pixmatic_main_loader_label} de BootOrder. Si no hay ninguna, la pone la
# primera (para que el equipo arranque) y avisa.
pixmatic_boot_order() {  # <n.º de entrada>
    local bootnum="${1^^}" order main new
    order="$(efibootmgr | awk '/^BootOrder: / { print toupper($2) }')"
    main="$(efibootmgr | LABEL="${pixmatic_main_loader_label}" ORDER=",${order}," awk '
        /^Boot[0-9A-Fa-f]{4}[* ] / {
            name = substr($0, 11); sub(/\t.*/, "", name)
            n = toupper(substr($0, 5, 4))
            if (tolower(name) == tolower(ENVIRON["LABEL"]) && index(ENVIRON["ORDER"], "," n ","))
                print n
        }' | head -n1)"
    # BootOrder sin la entrada, y con ella detrás de la principal (o primera)
    new="$(BOOT="${bootnum}" MAIN="${main}" ORDER="${order}" awk 'BEGIN {
        n = split(ENVIRON["ORDER"], o, ",")
        out = ENVIRON["MAIN"] == "" ? ENVIRON["BOOT"] : ""
        for (i = 1; i <= n; i++) {
            if (o[i] == "" || o[i] == ENVIRON["BOOT"]) continue
            out = out (out == "" ? "" : ",") o[i]
            if (o[i] == ENVIRON["MAIN"]) out = out "," ENVIRON["BOOT"]
        }
        print out
    }')"
    if [[ -z ${main} ]]; then
        echo "WARNING: no UEFI entry \"${pixmatic_main_loader_label}\" in BootOrder: Boot${bootnum} goes first"
    fi
    if [[ ${new} != "${order}" ]]; then
        efibootmgr -q -o "${new}"
    fi
    echo "BootOrder: ${new}"
}

# Deja una única entrada UEFI ${pixmatic_boot_label}, activa y en BootOrder,
# que arranca la UKI de la ESP dada. Si ya hay una así (mismo PARTUUID y misma
# UKI; p. ej. al regenerar el arranque o al reinstalar), se conserva con su
# número. Las demás con esa etiqueta, sin distinguir mayúsculas como Limine
# (otra ESP u otra UKI, inactivas o repetidas), se borran, porque tiene que
# ser única. Si no queda ninguna, se crea. En los dos casos queda en
# BootOrder justo detrás de ${pixmatic_main_loader_label}
# (pixmatic_boot_order). Sin argumentos: sin Secure Boot, systemd-stub
# usaría los argumentos de la entrada en lugar de la cmdline de la UKI. La UKI, relativa a la ESP, es $3 o, si no se pasa, ${pixmatic_uki}
# (el rescate pasa la del preset del sistema, que en instalaciones antiguas
# está en EFI/Linux/).
pixmatic_boot_entry() {  # <disco> <número de partición de la ESP> [UKI]
    # efibootmgr --disk con la ruta real (el disco llega como /dev/disk/by-id/…)
    local disk part="$2" uki="${3:-${pixmatic_uki}}"
    disk="$(readlink -f "$1")"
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
        kept="$(efibootmgr | LABEL="${pixmatic_boot_label}" GUID="${partuuid}" awk '
            /^Boot[0-9A-Fa-f]{4}[* ] / {
                name = substr($0, 11); sub(/\t.*/, "", name)
                if (tolower(name) == tolower(ENVIRON["LABEL"]) \
                    && index(tolower($0), "gpt," tolower(ENVIRON["GUID"]) ","))
                    { print substr($0, 5, 4); exit }
            }')"
        [[ -n ${kept} ]] || { echo "ERROR: the new UEFI entry is not listed by efibootmgr" >&2; return 1; }
        echo "UEFI entry Boot${kept} (${pixmatic_boot_label}) created"
    fi
    # Limine no la vería fuera de BootOrder; y va detrás del gestor principal
    pixmatic_boot_order "${kept}"
}
