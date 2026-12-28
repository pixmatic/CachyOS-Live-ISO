# Tema oscuro (decisiones §27). Está en la base de datos de dconf, no en un fichero que
# pueda llevar chezmoi. xdg-desktop-portal-gtk se lo comunica a las aplicaciones.
installed xdg-desktop-portal-gtk || return 0

# dconf escribe por D-Bus, y aquí no hay sesión del usuario. GIO_USE_VFS: sin él se
# lanza gvfsd, que sigue vivo al terminar y deja colgado al script.
as_user env GIO_USE_VFS=local dbus-run-session -- \
    gsettings set org.gnome.desktop.interface color-scheme prefer-dark
# Para leer no hace falta D-Bus (avisa de que no lo hay)
is "'prefer-dark'" "$(as_user env GIO_USE_VFS=local \
    gsettings get org.gnome.desktop.interface color-scheme 2> /dev/null)" "color-scheme"
