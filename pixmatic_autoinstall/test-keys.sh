#!/bin/bash
#
# Crea claves de Secure Boot DE PRUEBA para probar la ISO en una VM (build.sh
# -k <dir>), con la misma forma que pixmatic_autoinstall/secrets: secrets.luks y
# db.pem. secrets.luks se abre con una frase, sin llaves FIDO2. Nunca inscribirlas
# en el equipo real. No lleva claves de chezmoi ni certificados: para instalar
# con él, quitar chezmoi_repo y restore_home de settings.jsonc. La clave de la
# RAID es inventada: el instalador la exige, pero no abre nada.
#
# db.cer es el certificado en DER, para inscribirlo como PK, KEK y db en el menú
# del firmware de la VM (OVMF con Secure Boot).
#
# Uso: sudo ./pixmatic_autoinstall/test-keys.sh <dir>   (no debe existir)

set -euo pipefail

(( EUID == 0 && $# == 1 )) || { echo "Usage: sudo ${0##*/} <new directory>" >&2; exit 1; }
out="$1"
[[ ! -e "${out}" ]] || { echo "ERROR: ${out} already exists" >&2; exit 1; }

mapper="pixmatic-testkeys"
work="$(mktemp -d /run/pixmatic-testkeys.XXXXXX)"
cleanup() {
    ! mountpoint -q "${work}/mnt" || umount "${work}/mnt"
    [[ ! -e /dev/mapper/${mapper} ]] || cryptsetup close "${mapper}"
    rm -rf "${work}"
}
trap cleanup EXIT

mkdir -p "${work}/mnt" "${out}"
openssl req -x509 -newkey rsa:2048 -noenc -subj "/CN=pixmatic TEST db - do not trust" -days 3650 \
    -keyout "${work}/db.key" -out "${out}/db.pem" 2> /dev/null
openssl x509 -in "${out}/db.pem" -outform DER -out "${out}/db.cer"

truncate -s 20M "${out}/secrets.luks"
echo "Choose a passphrase for the test secrets.luks"
cryptsetup luksFormat -q --verify-passphrase --type luks2 --pbkdf pbkdf2 --label secrets-test "${out}/secrets.luks"
echo "Enter it again to open it"
cryptsetup open "${out}/secrets.luks" "${mapper}"
mkfs.ext4 -q "/dev/mapper/${mapper}"
mount "/dev/mapper/${mapper}" "${work}/mnt"
install -d -m700 "${work}/mnt/secureboot"
install -m600 "${work}/db.key" "${out}/db.pem" "${work}/mnt/secureboot/"
install -d -m700 "${work}/mnt/raid"
(umask 077; head -c 64 /dev/urandom > "${work}/mnt/raid/raid0.key")
cleanup
trap - EXIT

[[ -z "${SUDO_USER:-}" ]] || chown -R "${SUDO_USER}:" "${out}"
echo "Test keys in ${out}. Build with: build.sh -P cli -k ${out}"
