#!/bin/bash
#
# Vuelve a clonar en upstream-src/ los repos de upstream que se auditan, cada
# uno en el commit de docs/codigo-referencia.md. Lo que ya existe no se toca.
#
#   ./clone-upstream-src.sh [carpeta...]     (por defecto, todas)
#
# Clones parciales (--filter=blob:none), con el commit suelto (detached HEAD).
# upstream-src/ no va en la copia de sync-repos (docs/decisiones.md §34).

set -euo pipefail

pix_dir="$(dirname "$(realpath "$0")")"
dest="${pix_dir}/upstream-src"

# carpeta|repo de GitHub|commit|historial (full, o 1: solo ese commit)
repos=(
    "cachyos-calamares|CachyOS/cachyos-calamares|199d71543db805fac2cc649ced72ad01dcb2c362|full"
    "cachyos-hypr-noctalia|cachyos/cachyos-hypr-noctalia|9855451e155dfe5449d161f9d98febbc0fe0f1b1|full"
    "CachyOS-PKGBUILDS|CachyOS/CachyOS-PKGBUILDS|a7b305845d9f530db134d8a2cf94220e737beb9d|1"
    "Hyprland|hyprwm/Hyprland|11cbc6c577b84ffb1edf4df3fc5b6128c3ae6947|full"
    "hyprland-wiki|hyprwm/hyprland-wiki|8ba6949e005f8857e0544a0b77f715da042debde|1"
    "New-Cli-Installer|CachyOS/New-Cli-Installer|30401a3b533f20c02e0716c5a42450d52fd37a62|full"
    "niri|niri-wm/niri|8ed0da44d974c32c6877d2f4630c314da0717ecb|1"
    "noctalia|noctalia-dev/noctalia|c2573248a89470383e41b8e1ac432424691cbc1f|full"
    "omarchy|basecamp/omarchy|ac2690cd7be4f47e4a255f5e2e78d904d436b068|full"
    "omarchy-iso|omacom/omarchy-iso|2f22117aa0a4a0cc88ef753c417b71e83892ed6a|full"
    "omarchy-pkgs|omacom/omarchy-pkgs|d727707b620c4e6c1c8de0f45c4a843475fa020e|full"
)

# Calamares auditado. Tras un force-push no está en ninguna rama: GitHub aún lo
# da por su SHA; si deja de hacerlo, su código está en upstream-saved/.
audited="42a91ab23334483ff3cd761d120dec9efea67c53"
audited_tag="auditado-staging-42a91ab23"
audited_tar="${pix_dir}/upstream-saved/cachyos-calamares-42a91ab23.tar.zst"

clone() {  # <carpeta> <repo> <commit> <historial>
    local tmp="${dest}/.$1.part" url="https://github.com/$2.git"
    rm -rf "${tmp}"   # de un intento anterior
    if [[ $4 == full ]]; then
        git clone -q --filter=blob:none --no-checkout "${url}" "${tmp}" || return 1
        git -C "${tmp}" cat-file -e "$3^{commit}" 2> /dev/null \
            || git -C "${tmp}" fetch -q origin "$3" || return 1
    else
        git init -q "${tmp}" || return 1
        git -C "${tmp}" remote add origin "${url}" || return 1
        git -C "${tmp}" fetch -q --depth 1 --filter=blob:none origin "$3" || return 1
    fi
    git -C "${tmp}" -c advice.detachedHead=false checkout -q --detach "$3" || return 1
    if [[ $1 == cachyos-calamares ]]; then
        if git -C "${tmp}" fetch -q origin "${audited}"; then
            git -C "${tmp}" tag --no-sign "${audited_tag}" "${audited}" || return 1
        else
            echo "${audited_tag}: not on GitHub any more; extracting ${audited_tar##*/}"
            tar -C "${dest}" --zstd -xf "${audited_tar}" || return 1
        fi
    fi
    mv -T "${tmp}" "${dest}/$1"
}

mkdir -p "${dest}"
wanted=("$@") failed=() known=" "
for entry in "${repos[@]}"; do known+="${entry%%|*} "; done
for name in "${wanted[@]}"; do
    [[ ${known} == *" ${name} "* ]] || { echo "ERROR: unknown repository: ${name}" >&2; exit 1; }
done
for entry in "${repos[@]}"; do
    IFS='|' read -r name repo commit history <<< "${entry}"
    [[ $# -eq 0 || " ${wanted[*]} " == *" ${name} "* ]] || continue
    if [[ -e ${dest}/${name} ]]; then
        echo "${name}: already there, skipped"
        continue
    fi
    echo "${name}: cloning ${repo} at ${commit:0:9}"
    clone "${name}" "${repo}" "${commit}" "${history}" || failed+=("${name}")
done
(( ${#failed[@]} == 0 )) || { echo "ERROR: failed: ${failed[*]}" >&2; exit 1; }
