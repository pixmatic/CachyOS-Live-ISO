
# Arranque con una sola UKI (kernel + microcódigo + initramfs + cmdline) y
# squashfs verificado por su initramfs (decisiones §18). mkarchiso carga este
# fichero después de definir sus funciones, así que aquí se le puede añadir un
# modo de arranque sin parchearlo. Usa funciones y variables internas de
# mkarchiso (archiso 92): revisar al actualizarlo.
#
# build.sh define antes, en este mismo fichero:
#   pixmatic_dir        pixmatic_autoinstall/
#   pixmatic_build_dir  directorio en /run con cms.crt y cms.key, la clave de un
#                       solo uso de esta build que firma el squashfs
#   pixmatic_keys_dir   directorio con secrets.luks y db.pem
#   pixmatic_sign       1 = firmar la UKI con la db; 0 con build.sh -u
bootmodes=('uefi.pixmatic-uki')
# Con esto mkarchiso mete cms.crt en el initramfs (/codesign.crt) y firma
# airootfs.sfs (airootfs.sfs.cms.sig)
cert_list=("${pixmatic_build_dir}/cms.crt" "${pixmatic_build_dir}/cms.key")

_validate_requirements_bootmode_uefi.pixmatic-uki() {
    local cmd cmds=(ukify lsinitcpio unsquashfs)
    _validate_common_requirements_bootmode_uefi
    (( ! pixmatic_sign )) || cmds+=(sbverify cryptsetup jq)
    for cmd in "${cmds[@]}"; do
        if ! command -v "${cmd}" &> /dev/null; then
            (( validation_error=validation_error+1 ))
            _msg_error "Validating '${bootmode}': ${cmd} is not available on this host!" 0
        fi
    done
    if [[ ! -s "${profile}/efiboot/cmdline" ]]; then
        (( validation_error=validation_error+1 ))
        _msg_error "Validating '${bootmode}': '${profile}/efiboot/cmdline' is missing!" 0
    fi
}

# Monta la UKI, sin firmar, en ${work_dir}/pixmatic-uki. Se firma al final.
_make_bootmode_uefi.pixmatic-uki() {
    local dir="${work_dir}/pixmatic-uki" kernel=() initrd=() cmdline
    _msg_info "Building the UKI..."
    rm -rf -- "${dir}"
    install -d -m 0755 -- "${dir}/initramfs"

    kernel=("${boot_dir}/vmlinuz-"*)
    initrd=("${boot_dir}/initramfs-"*".img")
    [[ ${#kernel[@]} -eq 1 && -f "${kernel[0]}" && ${#initrd[@]} -eq 1 && -f "${initrd[0]}" ]] \
        || _msg_error "Expected one kernel and one initramfs in '${boot_dir}'" 1
    (( ! need_external_ucodes )) || _msg_error "The initramfs has no microcode (mkinitcpio 'microcode' hook)" 1

    # Sin esto la ISO no arrancaría, o daría una consola al fallar
    (cd -- "${dir}/initramfs" && lsinitcpio -x "${initrd[0]}" > /dev/null)
    cmp -- "${cert_list[0]}" "${dir}/initramfs/codesign.crt" \
        || _msg_error "The initramfs does not have this build's certificate" 1
    [[ -x "${dir}/initramfs/hooks/pixmatic_failclosed" ]] \
        && grep -Eq "^EARLYHOOKS=[\"']pixmatic_failclosed( |[\"'])" "${dir}/initramfs/config" \
        || _msg_error "pixmatic_failclosed is not the first hook of the initramfs" 1
    rm -rf -- "${dir}/initramfs"

    # Mismas variables que mkarchiso en las entradas de systemd-boot
    cmdline="$(sed "/^[[:space:]]*#/d
                    s|%ARCHISO_LABEL%|${iso_label}|g
                    s|%ARCHISO_UUID%|${iso_uuid}|g
                    s|%INSTALL_DIR%|${install_dir}|g
                    s|%ARCH%|${arch}|g" "${profile}/efiboot/cmdline" | tr -s '[:space:]' ' ')"
    # import_credentials=no: systemd no acepta credenciales del firmware (SMBIOS,
    # fw_cfg), que pueden cambiar contraseñas o añadir unidades
    cmdline="${cmdline% } cms_verify=y systemd.import_credentials=no"
    [[ "${cmdline}" != *%* ]] || _msg_error "Unknown variable in the cmdline: ${cmdline}" 1
    _msg_info "UKI cmdline: ${cmdline}"

    ukify build \
        --stub="${pacstrap_dir}/usr/lib/systemd/boot/efi/linux${uefi_arch[$arch]}.efi.stub" \
        --linux="${kernel[0]}" \
        --initrd="${initrd[0]}" \
        --cmdline="${cmdline}" \
        --os-release="@${pacstrap_dir}/usr/lib/os-release" \
        --output="${dir}/unsigned.efi"
}

# mkarchiso la llama al empezar a crear la imagen iso9660, con el squashfs ya
# hecho y firmado: es el último paso, así que secrets.luks se abre solo un momento.
_add_xorrisofs_options_uefi.pixmatic-uki() {
    _pixmatic_check_airootfs
    _pixmatic_install_uki
    _add_common_xorrisofs_options_uefi
}

_pixmatic_check_airootfs() {
    local sfs="${isofs_dir}/${install_dir}/${arch}/airootfs.sfs" files f
    _msg_info "Verifying the signature of the squashfs..."
    # La misma orden que el hook archiso (_verify_cms_signature)
    openssl cms -verify -binary -noattr -nointern -purpose any -inform DER \
        -in "${sfs}.cms.sig" -content "${sfs}" -out /dev/null \
        -certfile "${cert_list[0]}" -CAfile "${cert_list[0]}" \
        || _msg_error "The squashfs signature is not valid" 1
    files="$(unsquashfs -l -d '' "${sfs}")"
    ! grep -E '/(db|KEK|PK|cms)\.key$|/kek\.luks$|\.p12$' <<< "${files}" \
        || _msg_error "Private keys in the squashfs (see above)" 1
    # Firmada, la ISO vale en el equipo hasta revocarla: nunca sin autenticación
    if (( pixmatic_sign )); then
        for f in /usr/local/bin/pixmatic-gate /etc/systemd/system/pixmatic-gate.service \
                 /etc/systemd/system/{getty@,autovt@,serial-getty@,console-getty,sshd,emergency,rescue}.service.d/10-pixmatic-gate.conf; do
            grep -qxF -- "${f}" <<< "${files}" \
                || _msg_error "Refusing to sign: the live system has no authentication (${f} is missing)" 1
        done
    fi
}

_pixmatic_install_uki() {
    local uki="${work_dir}/pixmatic-uki/unsigned.efi" efi
    local signed="${work_dir}/pixmatic-uki/signed.efi"

    if (( pixmatic_sign )); then
        # Funciones del live: abren secrets.luks y comprueban la clave
        . "${pixmatic_dir}/components/installer/archiso/airootfs/usr/local/lib/pixmatic/disk.sh"
        . "${pixmatic_dir}/components/installer/archiso/airootfs/usr/local/lib/pixmatic/secureboot.sh"
        pixmatic_sb_dir="${pixmatic_keys_dir}"
        trap 'pixmatic_sb_cleanup || true' EXIT
        _msg_info "Signing the UKI: opening ${pixmatic_keys_dir}/secrets.luks..."
        pixmatic_sb_load || _msg_error "No Secure Boot signing key" 1
        /usr/lib/systemd/systemd-sbsign sign --private-key "${pixmatic_sb_run}/db.key" \
            --certificate "${pixmatic_sb_run}/db.pem" --output "${signed}" "${uki}" \
            || _msg_error "Could not sign the UKI" 1
        pixmatic_sb_cleanup
        pixmatic_sb_verify "${signed}" || _msg_error "The UKI signature is not valid" 1
        uki="${signed}"
    else
        _msg_warning "The UKI is NOT signed: this ISO does not boot with Secure Boot enabled"
    fi

    # El kernel y el initramfs sueltos sobran: van dentro de la UKI
    rm -rf -- "${isofs_dir:?}/${install_dir}/boot"
    install -d -m 0755 -- "${isofs_dir}/EFI/BOOT"
    install -m 0644 -- "${uki}" "${isofs_dir}/EFI/BOOT/BOOT${uefi_arch[$arch]}.EFI"
    efi="$(cd -- "${isofs_dir}" && find . -type f -iname '*.efi')"
    [[ "${efi}" == "./EFI/BOOT/BOOT${uefi_arch[$arch]}.EFI" ]] \
        || _msg_error "Unexpected EFI binaries in the ISO: ${efi}" 1

    # La misma UKI en la partición EFI (El Torito y USB), para probar en VM
    efiboot_files=("${isofs_dir}/EFI/")
    _make_efibootimg
    mcopy -s -i "${efibootimg}" "${isofs_dir}/EFI" '::/'
}

# Autenticación del live. La huella del disco la deja build.sh
file_permissions["/usr/local/bin/pixmatic-gate"]="0:0:755"
file_permissions["/usr/local/share/pixmatic/secureboot"]="0:0:700"
