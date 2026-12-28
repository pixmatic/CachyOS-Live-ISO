# $HOME con chezmoi (decisiones §26): clona el repo de dotfiles, privado, y lo aplica.
chezmoi_repo="$(cfg chezmoi_repo "")"
[[ -n ${chezmoi_repo} ]] || return 0
# Las deja el instalador, de chezmoi.luks: la clave de age y la SSH para clonar
chezmoi_keys="/root/pixmatic-chezmoi"
chezmoi_tmp="/run/pixmatic-chezmoi"
[[ -s ${chezmoi_keys}/key.txt && -s ${chezmoi_keys}/deploy ]] || die "missing the keys in ${chezmoi_keys}"

# Claves de host de GitHub, por HTTPS. Es lo primero que usa la red: los
# reintentos (unos 2 minutos) esperan a que esté lista.
install -d -m700 -o "${username}" -g "${username}" "${chezmoi_tmp}"
curl -sSf --retry 40 --retry-all-errors --retry-delay 3 --max-time 20 https://api.github.com/meta \
    | jq -er '.ssh_keys[] | "github.com " + .' > "${chezmoi_tmp}/known_hosts"
chmod 644 "${chezmoi_tmp}/known_hosts"
install -m600 -o "${username}" -g "${username}" "${chezmoi_keys}/deploy" "${chezmoi_tmp}/deploy"

as_user mkdir -p -m700 "${home}/.config" "${home}/.config/chezmoi"
install -m600 -o "${username}" -g "${username}" "${chezmoi_keys}/key.txt" "${home}/.config/chezmoi/key.txt"

# Solo con esa clave SSH: ni configuración, ni agente, ni otras claves
chezmoi_ssh="ssh -F /dev/null -i ${chezmoi_tmp}/deploy -o IdentitiesOnly=yes -o IdentityAgent=none"
chezmoi_ssh+=" -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=${chezmoi_tmp}/known_hosts"
for attempt in 1 2 3; do
    if as_user env GIT_SSH_COMMAND="${chezmoi_ssh}" timeout 5m chezmoi init "${chezmoi_repo}" < /dev/null; then
        break
    fi
    (( attempt < 3 )) || die "cannot clone ${chezmoi_repo}"
    # Un clon a medias haría que el siguiente intento no clonase
    as_user rm -rf "${home}/.local/share/chezmoi"
    sleep 5
done
as_user chezmoi apply --force < /dev/null
as_user chezmoi verify < /dev/null || die "chezmoi verify: the files in ${home} do not match the repository"
# Sin él, Hyprland crea uno con otro teclado y un terminal que no está
! installed hyprland || [[ -s ${home}/.config/hypr/hyprland.lua ]] || die "${chezmoi_repo} has no hyprland.lua"
rm -rf "${chezmoi_keys}" "${chezmoi_tmp}"
