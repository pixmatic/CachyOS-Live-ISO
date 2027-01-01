# Dolphin (decisiones §43)
installed dolphin || return 0

# Panel Lugares: con ~/repos y sin «Escritorio», que abriría $HOME (módulo user-dirs).
# Dolphin solo la pone al crear este fichero: si ya existe, añade las demás entradas de
# serie, pero no esa. Va antes del primer inicio, y no en chezmoi, porque Dolphin lo
# reescribe. Con withBaloo da por añadidas las de Recientes, que sin Baloo salen vacías:
# no las pone, ni la sección.
places="${home}/.local/share/user-places.xbel"
[[ ! -e ${places} ]] || die "${places} already exists"
# Con install de root, no con as_user: el usuario no puede abrir un /dev/stdin creado por root
as_user mkdir -p "${places%/*}"
install -m600 -o "${username}" -g "${username}" /dev/stdin "${places}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xbel>
<xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks">
 <info>
  <metadata owner="http://www.kde.org">
   <withBaloo>true</withBaloo>
  </metadata>
 </info>
 <bookmark href="file://${home}">
  <title>Home</title>
  <info>
   <metadata owner="http://freedesktop.org">
    <bookmark:icon name="user-home"/>
   </metadata>
   <metadata owner="http://www.kde.org">
    <ID>1/0</ID>
    <isSystemItem>true</isSystemItem>
   </metadata>
  </info>
 </bookmark>
 <bookmark href="file://${home}/repos">
  <title>Repositorios</title>
  <info>
   <metadata owner="http://freedesktop.org">
    <bookmark:icon name="folder-development"/>
   </metadata>
   <metadata owner="http://www.kde.org">
    <ID>1/1</ID>
   </metadata>
  </info>
 </bookmark>
</xbel>
EOF
[[ -s ${places} ]] || die "${places} has not been created"

# Cada carpeta recuerda su vista; las demás usan la general, la de serie (iconos)
install -Dm644 /dev/stdin /etc/xdg/dolphinrc <<EOF
[General]
GlobalViewProps=false
EOF
is false "$(as_user kreadconfig6 --file dolphinrc --group General --key GlobalViewProps)" "GlobalViewProps in dolphinrc"

# Vistas propias, solo con lo que cambia: Dolphin las guarda en este atributo extendido de la
# carpeta, y no las heredan las subcarpetas. La fecha, futura: en su primer inicio, Dolphin
# da por caducadas las anteriores, y Descargas volvería a su estilo de serie.
view() {  # <carpeta> <clave=valor>...
    local folder="$1" value
    shift
    [[ -d ${folder} ]] || die "no folder ${folder}"
    value="$(printf '%s\n' '[Dolphin]' 'Timestamp=2099,1,1,0,0,0' 'Version=4' "$@")"
    as_user setfattr -n 'user.kde.fm.viewproperties#1' -v "${value}" "${folder}"
    is "${value}" "$(as_user getfattr --only-values -n 'user.kde.fm.viewproperties#1' --absolute-names "${folder}")" "view of ${folder}"
}
xdg_dir() { as_user xdg-user-dir "$1"; }
newest_first=(SortRole=modificationtime SortOrder=1)

view "${home}" '[Settings]' HiddenFilesShown=true
# ZoomLevel=12: iconos y miniaturas de 192 px, en lugar de 64
view "$(xdg_dir PICTURES)" "${newest_first[@]}" ZoomLevel=12
view "$(xdg_dir VIDEOS)" "${newest_first[@]}" ZoomLevel=12
# De serie va agrupada por fecha, con las carpetas entre los ficheros
view "$(xdg_dir DOWNLOAD)" "${newest_first[@]}" SortFoldersFirst=false GroupedSorting=true GroupRole=type

# Dispositivos: sin la partición LUKS del sistema, que ya sale abierta («Unidad interna»),
# ni la partición interna con esta ISO (build.sh -d); en un USB, sí sale. De la RAID,
# solo su contenido, que se monta al arrancar (decisiones §46).
udisks_rules="/etc/udev/rules.d/90-pixmatic-udisks.rules"
install -Dm644 /dev/stdin "${udisks_rules}" <<'EOF'
# Discos en los gestores de archivos (udisks2): los que no se enseñan y nombres
SUBSYSTEM=="block", ENV{ID_FS_TYPE}=="crypto_LUKS", ENV{ID_FS_LABEL}=="cachyos-luks", ENV{UDISKS_IGNORE}="1"
SUBSYSTEM=="block", KERNEL=="nvme*", ENV{ID_FS_TYPE}=="iso9660", ENV{ID_FS_LABEL}=="COS_*", ENV{UDISKS_IGNORE}="1"
SUBSYSTEM=="block", ENV{ID_FS_TYPE}=="crypto_LUKS", ENV{ID_FS_LABEL}=="raid0-luks", ENV{UDISKS_IGNORE}="1"
SUBSYSTEM=="block", ENV{ID_FS_TYPE}=="xfs", ENV{ID_FS_LABEL}=="raid0", ENV{UDISKS_NAME}="RAID0"
# Partición de datos (tipo GPT) NTFS interna: la de Windows. La de recuperación es de otro tipo
SUBSYSTEM=="block", KERNEL=="nvme*", ENV{ID_FS_TYPE}=="ntfs", ENV{ID_PART_ENTRY_TYPE}=="ebd0a0a2-b9e5-4433-87c0-68b6b72699c7", ENV{UDISKS_NAME}="Windows 11"
EOF
udevadm verify "${udisks_rules}"
