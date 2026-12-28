#!/bin/bash
#
# Clave de age con la que chezmoi cifra los secretos del repo de dotfiles
# (decisiones §26). Se crea una sola vez y se guarda en chezmoi.luks: LUKS2 en
# un fichero que solo abren las llaves FIDO2, con PIN y toque. Va en Git y en la
# ISO: sin contraseña ni clave de recuperación, no hay nada que adivinar.
#
# Uso (como usuario normal; pide sudo para abrir el contenedor):
#   ./pixmatic_autoinstall/chezmoi-key.sh create [llaves]   por defecto, 3
#   ./pixmatic_autoinstall/chezmoi-key.sh check             lo abre con una llave
#                                       y comprueba que cifra y descifra
#   ./pixmatic_autoinstall/chezmoi-key.sh restore           lo mismo, y deja la
#                                       clave en ~/.config/chezmoi/key.txt
#   ./pixmatic_autoinstall/chezmoi-key.sh deploy-key        crea la clave SSH con la
#                                       que el primer arranque clona los dotfiles,
#                                       la mete en el contenedor y registra la
#                                       pública en GitHub (gh), de solo lectura
#
# Deja dos ficheros, los dos para Git:
#   chezmoi.luks   las claves privadas, sin sistema de ficheros: la de age en los
#                  primeros 4096 bytes del volumen y la de SSH en los siguientes,
#                  rellenas con ceros
#   chezmoi.pub    la clave pública, para la configuración de chezmoi
#
# La clave sin cifrar solo pasa por un tmpfs (salvo con restore), y nunca se muestra.

set -Eeuo pipefail
umask 077

out="$(dirname "$(realpath "$0")")/components/installer/archiso/airootfs/usr/local/share/pixmatic/chezmoi"
mapper="pixmatic-chezmoi"
dotfiles="pixmatic/dotfiles"
deploy_title="pixmatic-firstboot"

step() { printf '\n==> %s\n' "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }
trap 'echo "ERROR: línea ${LINENO}: ${BASH_COMMAND}" >&2' ERR

(( EUID != 0 )) || die "ejecútalo sin sudo: lo pide cuando hace falta"
for cmd in chezmoi cryptsetup systemd-cryptenroll fido2-token fido2-assert jq sudo; do
    type -P "${cmd}" > /dev/null || die "falta ${cmd}"
done
[[ $(stat -f -c %T "${XDG_RUNTIME_DIR:-/}") == tmpfs ]] || die "XDG_RUNTIME_DIR no es un tmpfs"
[[ ! -e /dev/mapper/${mapper} ]] || die "/dev/mapper/${mapper} ya está abierto"

work="$(mktemp -d "${XDG_RUNTIME_DIR}/pixmatic-chezmoi.XXXXXX")"
opened=""
cleanup() {
    [[ -z ${opened} ]] || sudo cryptsetup close "${mapper}" || true
    rm -rf "${work}"
}
trap cleanup EXIT

one_key() {
    local n
    n="$(fido2-token -L | wc -l)"
    (( n == 1 )) || { echo "Tiene que haber UNA llave FIDO2 conectada (hay ${n})."; return 1; }
}

header() { cryptsetup luksDump --dump-json-metadata "$1"; }

# La llave conectada ya está inscrita en <contenedor>. Le pregunta por cada
# credencial, sin PIN ni toque.
enrolled() {  # <contenedor>
    local dev cred
    dev="$(fido2-token -L | cut -d: -f1)"
    while read -r cred; do
        printf '%s\n%s\n%s\n' "$(head -c 32 /dev/urandom | base64)" io.systemd.cryptsetup "${cred}" \
            > "${work}/assert"
        ! fido2-assert -G -t up=false -i "${work}/assert" "${dev}" &> /dev/null || return 0
    done < <(header "$1" | jq -r '.tokens[]["fido2-credential"]')
    return 1
}

# Lee la clave del volumen abierto y comprueba que es la de <clave pública>
load_key() {  # <clave pública>
    sudo head -c 4096 "/dev/mapper/${mapper}" | tr -d '\0' > "${work}/key.txt"
    [[ $(wc -l < "${work}/key.txt") == 1 && $(< "${work}/key.txt") == AGE-SECRET-KEY-* ]] \
        || die "el contenedor no tiene una clave de age"
    printf 'encryption = "age"\n[age]\nidentity = "%s"\nrecipientsFile = "%s"\n' \
        "${work}/key.txt" "$1" > "${work}/chezmoi.toml"
    [[ $(echo pixmatic | chezmoi -c "${work}/chezmoi.toml" encrypt \
        | chezmoi -c "${work}/chezmoi.toml" decrypt) == pixmatic ]] \
        || die "la clave privada no corresponde a $1"
}

# Lee la clave SSH del volumen abierto; falla si no hay. Lo que no se ha escrito
# nunca no son ceros, sino ruido: se mira cómo empieza.
load_deploy_key() {
    sudo dd if="/dev/mapper/${mapper}" bs=4096 skip=1 count=1 status=none | tr -d '\0' > "${work}/deploy"
    [[ $(head -c 35 "${work}/deploy" | tr -d '\0') == "-----BEGIN OPENSSH PRIVATE KEY-----" ]] || return 1
    ssh-keygen -y -P '' -f "${work}/deploy" > "${work}/deploy.pub" \
        || die "la clave SSH del contenedor no es válida"
}

open_box() {  # <contenedor> [opciones de cryptsetup]
    one_key || exit 1
    echo "Escribe el PIN de la llave y tócala cuando parpadee."
    sudo cryptsetup open "${@:2}" --token-only --token-type systemd-fido2 "$1" "${mapper}"
    opened=1
}

create() {  # <llaves>
    local keys="$1" img="${work}/chezmoi.luks" i token
    # Otra clave dejaría sin descifrar lo ya cifrado
    [[ ! -e ${out}/chezmoi.luks && ! -e ${out}/chezmoi.pub ]] \
        || die "ya hay una clave en ${out}; no se sustituye"

    step "Creando la clave de age y el contenedor"
    chezmoi age-keygen > "${work}/full.txt" 2> /dev/null
    grep '^AGE-SECRET-KEY-' "${work}/full.txt" > "${work}/new.txt"
    sed -n 's/^# public key: //p' "${work}/full.txt" > "${work}/chezmoi.pub"
    [[ -s ${work}/chezmoi.pub ]] || die "chezmoi no ha dado la clave pública"

    # 4 MB: 3 de cabecera (caben 8 ranuras; por defecto son 16 MB) y 1 de datos.
    # Contraseña temporal aleatoria, que se borra antes de copiarlo a ${out}
    head -c 64 /dev/urandom > "${work}/temp"
    truncate -s 4M "${img}"
    cryptsetup luksFormat -q --type luks2 --sector-size 4096 --label pixmatic-chezmoi \
        --luks2-metadata-size 16k --luks2-keyslots-size 2032k \
        --pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-slot 7 "${img}" "${work}/temp"
    sudo cryptsetup open --key-file "${work}/temp" "${img}" "${mapper}"
    opened=1
    truncate -s 4096 "${work}/new.txt"
    sudo dd if="${work}/new.txt" of="/dev/mapper/${mapper}" bs=4096 conv=fsync status=none
    load_key "${work}/chezmoi.pub"
    sudo cryptsetup close "${mapper}"
    opened=""

    for (( i = 1; i <= keys; i++ )); do
        step "Llave ${i} de ${keys}"
        while true; do
            read -rp "Conecta SOLO la llave ${i} y pulsa Intro: "
            one_key || continue
            ! enrolled "${img}" || { echo "Esa llave ya está inscrita: conecta otra."; continue; }
            break
        done
        echo "Inscripción: escribe el PIN de la llave y tócala cada vez que parpadee."
        systemd-cryptenroll --unlock-key-file="${work}/temp" --fido2-device=auto \
            --fido2-with-client-pin=yes --fido2-with-user-presence=yes "${img}"
        token="$(header "${img}" | jq -r '.tokens | keys | map(tonumber) | max')"
        echo "Comprobación: otra vez el PIN y un toque."
        cryptsetup open --test-passphrase --token-only --token-id "${token}" "${img}"
        echo "Abre bien."
    done

    step "Borrando la contraseña temporal"
    cryptsetup luksRemoveKey -q "${img}" "${work}/temp"
    # Solo quedan las ranuras de las llaves, con PIN y toque obligatorios
    header "${img}" | jq -e --argjson n "${keys}" '
        (.keyslots | keys) as $slots
        | ($slots | length) == $n and (.tokens | length) == $n
          and ([.tokens[].keyslots[]] | sort) == ($slots | sort)
          and all(.tokens[]; .type == "systemd-fido2"
              and .["fido2-clientPin-required"] and .["fido2-up-required"])' > /dev/null \
        || die "el contenedor tiene ranuras o tokens inesperados"
    install -d -m755 "${out}"
    install -m644 -t "${out}" "${img}" "${work}/chezmoi.pub"
    step "Listo: ${out}"
    echo "Faltan los dos ficheros en Git: chezmoi.luks y chezmoi.pub"
}

check() {
    [[ -f ${out}/chezmoi.luks && -f ${out}/chezmoi.pub ]] || die "no hay ninguna clave: usa create"
    open_box "${out}/chezmoi.luks" --readonly
    load_key "${out}/chezmoi.pub"
    echo "Correcto: la llave abre el contenedor y la clave corresponde a chezmoi.pub"
    if load_deploy_key; then
        echo "Clave SSH de los dotfiles: $(ssh-keygen -lf "${work}/deploy.pub")"
    else
        echo "Sin clave SSH de los dotfiles (deploy-key)"
    fi
}

deploy_key() {
    local img="${work}/chezmoi.luks" ids id
    [[ -f ${out}/chezmoi.luks && -f ${out}/chezmoi.pub ]] || die "no hay ninguna clave: usa create"
    type -P gh > /dev/null || die "falta gh"
    deploy_ids() {
        gh api "repos/${dotfiles}/keys" --jq ".[] | select(.title == \"${deploy_title}\") | .id"
    }
    ids="$(deploy_ids)"
    [[ -z ${ids} ]] || die "${dotfiles} ya tiene la clave ${deploy_title}; para cambiarla, bórrala antes: gh repo deploy-key delete ${ids%%$'\n'*} -R ${dotfiles}"

    # Sobre una copia: la de ${out} solo se sustituye si todo ha ido bien
    install -m600 "${out}/chezmoi.luks" "${img}"
    open_box "${img}"
    load_key "${out}/chezmoi.pub"
    ssh-keygen -q -t ed25519 -N '' -C "${deploy_title}" -f "${work}/new"
    cp "${work}/new" "${work}/block"
    truncate -s 4096 "${work}/block"
    sudo dd if="${work}/block" of="/dev/mapper/${mapper}" bs=4096 seek=1 conv=fsync,notrunc status=none
    load_key "${out}/chezmoi.pub"
    load_deploy_key && cmp -s "${work}/new" "${work}/deploy" || die "la clave SSH no se ha guardado bien"
    sudo cryptsetup close "${mapper}"
    opened=""

    step "Registrando la clave pública en ${dotfiles}"
    gh repo deploy-key add "${work}/new.pub" -R "${dotfiles}" -t "${deploy_title}"
    id="$(deploy_ids)"
    # Solo con esta clave: ni ~/.ssh/config, ni agente, ni las demás
    if ! GIT_SSH_COMMAND="ssh -F /dev/null -i ${work}/new -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes" \
            git ls-remote "git@github.com:${dotfiles}.git" HEAD; then
        gh repo deploy-key delete "${id}" -R "${dotfiles}" || true
        die "la clave no da acceso a ${dotfiles}; chezmoi.luks no ha cambiado"
    fi
    install -m644 "${img}" "${out}/chezmoi.luks"
    step "Listo: chezmoi.luks tiene la clave SSH (falta en Git)"
}

# chezmoi la necesita para descifrar y también para cifrar
restore() {
    local dest="${HOME}/.config/chezmoi/key.txt"
    check
    if [[ -e ${dest} ]]; then
        cmp -s "${work}/key.txt" "${dest}" || die "${dest} ya existe y es otra clave; no se sustituye"
        echo "${dest} ya tiene esta clave"
        return 0
    fi
    install -Dm600 "${work}/key.txt" "${dest}"
    echo "Clave en ${dest}"
}

case "${1:-}" in
    create)
        [[ $# -le 2 && ${2:-3} =~ ^[1-7]$ ]] || die "número de llaves: de 1 a 7"
        create "${2:-3}"
        ;;
    check) (( $# == 1 )) || die "check no admite argumentos"; check ;;
    restore) (( $# == 1 )) || die "restore no admite argumentos"; restore ;;
    deploy-key) (( $# == 1 )) || die "deploy-key no admite argumentos"; deploy_key ;;
    *) echo "Uso: ${0##*/} create [llaves] | check | restore | deploy-key" >&2; exit 1 ;;
esac
