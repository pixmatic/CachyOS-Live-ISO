#!/bin/bash
#
# Inscribe las llaves FIDO2 en secrets/secrets.luks, con PIN y toque, y al final
# borra la contraseña temporal con la que se creó. Desde entonces solo lo abren
# las llaves. Si se interrumpe, se puede repetir: sigue con las que falten.
#
# Uso (como usuario normal): ./pixmatic_autoinstall/secrets-keys.sh [llaves]   por defecto, 3
#
# La contraseña temporal está en un tmpfs, nunca en el disco: con ella y una copia
# antigua del contenedor se podría abrir también el definitivo. Si se reinicia
# antes de terminar, se pierde, y hay que volver a crear el contenedor (vacío).

set -Eeuo pipefail
umask 077

img="$(dirname "$(realpath "$0")")/secrets/secrets.luks"
temp="${XDG_RUNTIME_DIR:?}/pixmatic-secrets.key"
keys="${1:-3}"

die() { echo "ERROR: $*" >&2; exit 1; }
trap 'echo "ERROR: línea ${LINENO}: ${BASH_COMMAND}" >&2' ERR

(( EUID != 0 )) || die "ejecútalo sin sudo"
[[ $# -le 1 && ${keys} =~ ^[1-7]$ ]] || die "número de llaves: de 1 a 7"
for cmd in cryptsetup systemd-cryptenroll fido2-token fido2-assert jq; do
    type -P "${cmd}" > /dev/null || die "falta ${cmd}"
done
[[ -f ${img} ]] || die "falta ${img}"
[[ -s ${temp} ]] || die "falta la contraseña temporal (${temp}): ya se terminó, o se ha reiniciado"
cryptsetup open --test-passphrase --key-file "${temp}" "${img}" || die "la contraseña temporal no abre ${img}"

header() { cryptsetup luksDump --dump-json-metadata "${img}"; }
count() { header | jq '.tokens | length'; }

one_key() {
    local n
    n="$(fido2-token -L | wc -l)"
    (( n == 1 )) || { echo "Tiene que haber UNA llave FIDO2 conectada (hay ${n})."; return 1; }
}

# La llave conectada ya está inscrita. Le pregunta por cada credencial, sin PIN ni toque.
enrolled() {
    local dev cred
    dev="$(fido2-token -L | cut -d: -f1)"
    while read -r cred; do
        ! printf '%s\n%s\n%s\n' "$(head -c 32 /dev/urandom | base64)" io.systemd.cryptsetup "${cred}" \
            | fido2-assert -G -t up=false "${dev}" &> /dev/null || return 0
    done < <(header | jq -r '.tokens[]["fido2-credential"]')
    return 1
}

while (( $(count) < keys )); do
    printf '\n==> Llave %s de %s\n' "$(( $(count) + 1 ))" "${keys}"
    read -rp "Conecta SOLO esa llave y pulsa Intro: "
    one_key || continue
    ! enrolled || { echo "Esa llave ya está inscrita: conecta otra."; continue; }
    echo "Inscripción: escribe el PIN de la llave y tócala cada vez que parpadee."
    systemd-cryptenroll --unlock-key-file="${temp}" --fido2-device=auto \
        --fido2-with-client-pin=yes --fido2-with-user-presence=yes "${img}"
    echo "Comprobación: otra vez el PIN y un toque."
    cryptsetup open --test-passphrase --token-only \
        --token-id "$(header | jq -r '.tokens | keys | map(tonumber) | max')" "${img}"
    echo "Abre bien."
done

printf '\n==> Borrando la contraseña temporal\n'
# Antes, que cada llave tenga su ranura, con PIN y toque obligatorios, y que solo sobre la temporal
header | jq -e --argjson n "${keys}" '
    ([.tokens[].keyslots[]] | unique) as $slots
    | (.tokens | length) == $n and ($slots | length) == $n
      and ((.keyslots | keys) - $slots | length) == 1
      and all(.tokens[]; .type == "systemd-fido2"
          and .["fido2-clientPin-required"] and .["fido2-up-required"])' > /dev/null \
    || die "el contenedor tiene ranuras o tokens inesperados: no se borra nada"
cryptsetup luksRemoveKey -q "${img}" "${temp}"
rm "${temp}"
echo "Listo: ${img} solo se abre con las ${keys} llaves."
