#!/bin/bash
#
# Vuelca el instalador en una partición ya creada de un disco interno, en
# lugar de grabarlo en un USB. La partición la reserva y la arranca el
# proyecto refind_boot (rEFInd, por PARTUUID): aquí solo se escribe su
# contenido; no se crean particiones ni ESP, ni se tocan la GPT, la NVRAM o
# rEFInd (docs/decisiones.md §14).
#
# No se vuelca la ISO entera (quedaría una GPT anidada en la partición), sino
# solo su partición 1: un iso9660 autónomo (mkarchiso usa -partition_offset)
# con systemd-boot, kernel, initramfs y airootfs.
#
# Destino: PIXMATIC_INSTALLER_PART en pixmatic_autoinstall/.env.
#
# Uso: sudo ./pixmatic_autoinstall/write-partition.sh [-y] <iso>
#      sudo ./pixmatic_autoinstall/write-partition.sh -c

set -e

pix_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
src_dir="$(dirname "${pix_dir}")"

source "${src_dir}/util-msg.sh"
import "${src_dir}/util.sh"

usage() {
    echo "Usage: ${0##*/} [-y] <iso>"
    echo "       ${0##*/} -c"
    echo '    -y                 Do not ask for confirmation'
    echo '    -c                 Only check the target partition; write nothing'
    echo '    -h                 This help'
    exit $1
}

# GUID de tipo "Linux filesystem" (8300 en sgdisk)
linux_fs_type="0fc63daf-8483-4772-8e79-3d69d8477de4"

assume_yes=""
check_only=""
while getopts 'ych' arg; do
    case "${arg}" in
        y) assume_yes=1 ;;
        c) check_only=1 ;;
        h) usage 0 ;;
        *) usage 1 ;;
    esac
done
iso="${@:OPTIND:1}"
if [[ -n "${check_only}" ]]; then
    (( $# < OPTIND )) || usage 1
else
    (( $# == OPTIND )) || usage 1
fi

check_root "${BASH_SOURCE[0]}" "$@"

# 1. Destino. Se lee el .env sin ejecutarlo, como hace el instalador.
part=""
if [[ -f "${pix_dir}/.env" ]]; then
    part="$(sed -nE 's/^[[:space:]]*PIXMATIC_INSTALLER_PART=["'\'']?([^"'\'']*)["'\'']?[[:space:]]*$/\1/p' \
        "${pix_dir}/.env" | tail -n1)"
fi
[[ -n "${part}" ]] || die "No PIXMATIC_INSTALLER_PART in %s (see .env.example)" "${pix_dir}/.env"
[[ "${part}" =~ ^/dev/disk/by-partuuid/([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12})$ ]] \
    || die "PIXMATIC_INSTALLER_PART must be /dev/disk/by-partuuid/<lowercase GPT PARTUUID>: [%s]" "${part}"
partuuid="${BASH_REMATCH[1]}"
[[ -b "${part}" ]] || die "Partition not found: [%s]" "${part}"

dev="$(readlink -f "${part}")"
[[ -r "/sys/class/block/${dev##*/}/partition" ]] || die "Not a partition: [%s]" "${dev}"
partn="$(< "/sys/class/block/${dev##*/}/partition")"
disk="/dev/$(lsblk -dnro PKNAME "${dev}")"

# PARTUUID y tipo, leídos de la GPT del disco (no de la caché de udev)
gpt_partuuid() {
    sfdisk --part-uuid "${disk}" "${partn}" | tr '[:upper:]' '[:lower:]'
}

[[ "$(gpt_partuuid)" == "${partuuid}" ]] || die "The GPT of %s does not have PARTUUID %s in partition %s" "${disk}" "${partuuid}" "${partn}"
part_type="$(sfdisk --part-type "${disk}" "${partn}" | tr '[:upper:]' '[:lower:]')"
[[ "${part_type}" == "${linux_fs_type}" ]] \
    || die "%s is not of type Linux filesystem (8300): [%s]" "${dev}" "${part_type}"

# En uso: montada, swap, o con algo encima (md, dm)
[[ -z "$(lsblk -dnro MOUNTPOINTS "${dev}")" ]] || die "%s is mounted" "${dev}"
[[ -z "$(ls -A "/sys/class/block/${dev##*/}/holders")" ]] || die "%s is in use by another device" "${dev}"

# Solo se sobrescribe una partición vacía o con un instalador anterior.
# blkid: 0 = reconocido, 2 = nada, otro = ambiguo o error.
rc=0
content="$(blkid -p -s TYPE -o value "${dev}")" || rc=$?
case "${rc}:${content}" in
    2:|0:|0:iso9660) ;;
    *) die "%s has unexpected content [%s] (blkid exit code %s); wipe it by hand if it is really the target" \
        "${dev}" "${content}" "${rc}" ;;
esac

dev_size="$(blockdev --getsize64 "${dev}")"
if [[ -n "${check_only}" ]]; then
    msg2 "Installer partition OK: ${dev} (${content:-empty})"
    exit 0
fi

# 2. Partición 1 de la ISO (inicio y tamaño, en sectores de 512 bytes)
[[ -f "${iso}" ]] || die "ISO not found: [%s]" "${iso}"
read -r start sectors < <(sfdisk -J "${iso}" \
    | jq -r '.partitiontable | select(.sectorsize == 512) | .partitions[0] | "\(.start) \(.size)"') \
    || die "Could not read the partition table of [%s]" "${iso}"
[[ "${start}" =~ ^[0-9]+$ && "${sectors}" =~ ^[0-9]+$ ]] || die "[%s] has no partition 1" "${iso}"
offset=$(( start * 512 ))
size=$(( sectors * 512 ))

[[ "$(blkid -p -O "${offset}" -S "${size}" -s TYPE -o value "${iso}")" == "iso9660" ]] \
    || die "Partition 1 of [%s] is not a standalone iso9660 file system" "${iso}"
iso_uuid="$(blkid -p -O "${offset}" -S "${size}" -s UUID -o value "${iso}")"
# El cargador que encadena rEFInd
bsdtar -tf "${iso}" EFI/BOOT/BOOTx64.EFI > /dev/null || die "[%s] has no /EFI/BOOT/BOOTx64.EFI" "${iso}"
(( size <= dev_size )) || die "The installer (%s bytes) does not fit in %s (%s bytes)" "${size}" "${dev}" "${dev_size}"

# 3. Confirmación
msg "Writing the installer to an internal partition"
plain "Source: %s, partition 1 (%s MiB, %s)" "${iso}" "$(( size / 1048576 ))" "${iso_uuid}"
plain "Target: %s, partition %s of %s (%s MiB)" "${dev}" "${partn}" \
    "$(lsblk -dno MODEL,SERIAL "${disk}")" "$(( dev_size / 1048576 ))"
plain "PARTUUID: %s; current content: %s" "${partuuid}" "${content:-empty}"
if [[ -z "${assume_yes}" ]]; then
    answer=""
    read -rp "The content of ${dev} will be erased. Type 'yes' to continue: " answer || true
    [[ "${answer}" == "yes" ]] || die "Not confirmed: nothing has been written"
fi

# 4. Borrado, volcado y verificación. -f: sin él, blkdiscard se niega si hay
# un sistema de ficheros (el instalador anterior, ya comprobado arriba).
msg2 "Discarding ${dev}"
blkdiscard -f "${dev}"
msg2 "Writing"
dd if="${iso}" of="${dev}" bs=4M skip="${offset}" count="${size}" \
    iflag=skip_bytes,count_bytes,fullblock oflag=direct conv=fsync,nocreat status=progress
msg2 "Verifying"
blockdev --flushbufs "${dev}"
cmp -n "${size}" -i "${offset}:0" "${iso}" "${dev}" || die "%s does not match the ISO" "${dev}"
[[ "$(blkid -p -s UUID -o value "${dev}")" == "${iso_uuid}" ]] || die "Unexpected iso9660 UUID in %s" "${dev}"
[[ "$(gpt_partuuid)" == "${partuuid}" ]] || die "The PARTUUID of %s has changed" "${dev}"

msg "Installer written to %s (PARTUUID %s)" "${dev}" "${partuuid}"
