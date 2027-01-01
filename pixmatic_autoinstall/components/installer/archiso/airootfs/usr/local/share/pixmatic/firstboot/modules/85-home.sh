# ~/repos, ~/.claude y ~/.claude.json, de las copias de sync-home (decisiones
# §34): primero la RAID y luego Google Drive. El login de Claude Code no va en ellas.
[[ $(cfg restore_home false) == true ]] || return 0

home_items=(repos .claude .claude.json)
# Entre intentos se borra lo que haya quedado a medias: no puede haber nada antes
for item in "${home_items[@]}"; do
    [[ ! -e ${home}/${item} && ! -L ${home}/${item} ]] || die "restore_home: ${home}/${item} already exists"
done

# Se monta con nofail: puede que aún no esté, o que falte
systemctl start mnt-raid.mount || echo "WARNING: the RAID is not mounted"

restore_home() {  # <argumentos de sync-home>
    local item ok=1
    echo "sync-home $*"
    as_user sync-home "$@" < /dev/null || ok=0
    for item in "${home_items[@]}"; do
        [[ -e ${home}/${item} && $(stat -c %U "${home}/${item}") == "${username}" ]] || ok=0
    done
    (( ! ok )) || return 0
    echo "WARNING: sync-home $* has failed"
    as_user rm -rf -- "${home_items[@]/#/${home}/}"
    return 1
}

# El remoto, con su token, lo trae chezmoi (módulo anterior). El pull remoto, lo
# último: Drive no guarda los permisos (se pierde el bit de ejecución).
restore_home pull --local --yes \
    || restore_home restore --local \
    || restore_home restore --remote \
    || restore_home pull --remote --yes \
    || die "cannot restore ${home_items[*]} in ${home}, neither from the RAID nor from Google Drive"
