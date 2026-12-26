
# iso_name se mantiene: run_build() espera la ISO como cachyos-<fecha>-x86_64.iso
iso_publisher="pixmatic <https://github.com/pixmatic/CachyOS-Live-ISO>"
iso_application="CachyOS pixmatic autoinstall"

# Solo UEFI: bootmodes lo pone el componente secureboot (una UKI, con la
# cmdline de archiso/efiboot/cmdline). Sin GRUB ni syslinux: no arranca en BIOS.

# Ficheros eliminados por remove.list
for _f in calamares-online.sh pkexec-wrapper prepare-live-desktop.sh \
          remove-nvidia; do
  unset "file_permissions[/usr/local/bin/${_f}]"
done
unset _f
