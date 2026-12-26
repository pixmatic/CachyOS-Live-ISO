
# Configuración del instalador (sin contraseñas, decisiones §17)
file_permissions["/etc/pixmatic"]="0:0:700"
file_permissions["/etc/pixmatic/settings.jsonc"]="0:0:600"

# Instalador propio (mkarchiso no conserva el modo de los ficheros del overlay)
file_permissions["/usr/local/bin/pixmatic-install"]="0:0:755"
file_permissions["/usr/local/bin/pixmatic-menu"]="0:0:755"
file_permissions["/usr/local/bin/pixmatic-rescue"]="0:0:755"
file_permissions["/usr/local/lib/pixmatic/disk.sh"]="0:0:644"
file_permissions["/usr/local/lib/pixmatic/secureboot.sh"]="0:0:644"
file_permissions["/usr/local/share/pixmatic/secureboot-sign"]="0:0:755"

# Claves de Secure Boot (secureboot.list, decisiones §18)
file_permissions["/usr/local/share/pixmatic/secureboot"]="0:0:700"
file_permissions["/usr/local/share/pixmatic/secureboot/db.luks"]="0:0:600"
file_permissions["/usr/local/share/pixmatic/secureboot/db.pem"]="0:0:600"
