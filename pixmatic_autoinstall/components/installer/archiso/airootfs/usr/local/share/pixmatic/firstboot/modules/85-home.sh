# ~/repos, ~/.claude y ~/.claude.json, de la copia en Google Drive que hace
# "sync-home --backup" (decisiones §34). El login de Claude Code no va en ella.
[[ $(cfg restore_home false) == true ]] || return 0

# El remoto, con su token, lo trae chezmoi (módulo anterior)
[[ -s ${home}/.config/rclone/rclone.conf ]] || die "restore_home: no rclone.conf in the chezmoi repository"
for attempt in 1 2 3; do
    if as_user sync-home --restore < /dev/null; then break; fi
    (( attempt < 3 )) || die "cannot restore the backup of ${home}"
    sleep 5
done
for item in repos .claude .claude.json; do
    [[ -e ${home}/${item} && $(stat -c %U "${home}/${item}") == "${username}" ]] || die "${home}/${item} has not been restored"
done
