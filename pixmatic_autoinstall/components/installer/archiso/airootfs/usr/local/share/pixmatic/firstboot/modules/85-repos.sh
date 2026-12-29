# ~/repos, de la copia en Google Drive que hace "sync-repos --backup" (decisiones §34).
[[ $(cfg restore_repos false) == true ]] || return 0

# El remoto, con su token, lo trae chezmoi (módulo anterior)
[[ -s ${home}/.config/rclone/rclone.conf ]] || die "restore_repos: no rclone.conf in the chezmoi repository"
for attempt in 1 2 3; do
    if as_user sync-repos --restore < /dev/null; then break; fi
    (( attempt < 3 )) || die "cannot restore ${home}/repos"
    sleep 5
done
[[ -d ${home}/repos && $(stat -c %U "${home}/repos") == "${username}" ]] || die "${home}/repos has not been restored"
