# Carpetas personales, con su nombre en el idioma del sistema. Las crearía
# xdg-user-dirs.service al entrar por primera vez, pero el módulo dolphin las necesita ya.
installed xdg-user-dirs || return 0

# Sin Escritorio (decisiones §42): aquí no hay iconos en el fondo. Apuntarla a $HOME es la
# forma prevista por xdg-user-dirs de desactivar una.
as_user xdg-user-dirs-update --set DESKTOP "${home}"
as_user env LANG="$(cfg locale)" xdg-user-dirs-update
is 'XDG_DESKTOP_DIR="$HOME/"' "$(grep '^XDG_DESKTOP_DIR=' "${home}/.config/user-dirs.dirs")" "desktop folder"
