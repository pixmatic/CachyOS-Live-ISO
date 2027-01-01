# qimgv (decisiones §45)
installed qimgv-git || return 0

# Valores por defecto para todos los usuarios: qimgv solo lee este fichero, y reescribe
# ~/.config/qimgv/qimgv.conf, que manda sobre este en lo que se cambie desde sus ajustes.
# - jxlAnimation: de serie, no abre los JPEG XL animados.
# - expandImage y expandLimit: amplía las imágenes pequeñas hasta llenar la ventana, al 200 %
#   como mucho. Solo enteros: con 1.5 no habría tope.
# - zoomStep: lo que cambia el zoom en cada paso de la rueda, de 0.01 a 0.5 (0.2, el de serie).
# - zoomIndicatorMode: 1, siempre visible. Sale abajo a la izquierda; no se puede mover.
# - videoPlayback: no muestra los vídeos de la carpeta.
# - shortcuts: la rueda cambia el zoom y, con Ctrl, la imagen (hacia arriba, la siguiente). Están
#   todos, porque la lista sustituye a la de serie; los demás no cambian.
qimgv_conf="/etc/xdg/qimgv/qimgv.conf"
install -Dm644 /dev/stdin "${qimgv_conf}" <<'EOT'
[General]
JPEGSaveQuality=100
expandImage=true
expandLimit=2
jxlAnimation=true
language=es_ES
openInFullscreen=true
videoPlayback=false
zoomIndicatorMode=1
zoomStep=0.2

[Controls]
shortcuts="zoomIn=+", "frameStepBack=,", "zoomOut=-", "frameStep=.", "fitWindow=1", "fitWidth=2", "fitNormal=3", "fitWindowStretch=4", "zoomIn=eq", "exit=Alt+X", "folderView=Backspace", "copyFile=C", "zoomIn=Ctrl++", "zoomOut=Ctrl+-", "zoomIn=Ctrl+eq", "copyFileClipboard=Ctrl+C", "showInDirectory=Ctrl+D", "zoomOut=Ctrl+Down", "rotateLeft=Ctrl+L", "seekVideoBackward=Ctrl+Left", "open=Ctrl+O", "print=Ctrl+P", "exit=Ctrl+Q", "rotateRight=Ctrl+R", "seekVideoForward=Ctrl+Right", "save=Ctrl+S", "copyPathClipboard=Ctrl+Shift+C", "saveAs=Ctrl+Shift+S", "zoomIn=Ctrl+Up", "pasteFile=Ctrl+V", "setWallpaper=Ctrl+W", "prevImage=Ctrl+WheelDown", "nextImage=Ctrl+WheelUp", "discardEdits=Ctrl+Z", "toggleShuffle=Ctrl+`", "moveToTrash=Del", "scrollDown=Down", "jumpToLast=End", "folderView=Enter", "closeFullScreenOrExit=Esc", "toggleFullscreen=F", "toggleFullscreen=F11", "renameFile=F2", "reloadImage=F5", "flipH=H", "jumpToFirst=Home", "toggleImageInfo=I", "toggleFullscreen=LMB_DoubleClick", "prevImage=Left", "moveFile=M", "contextMenu=Menu", "exit=MiddleButton", "openSettings=P", "resize=R", "contextMenu=RMB", "nextImage=Right", "removeFile=Shift+Del", "toggleFullscreenInfoBar=Shift+F", "prevDirectory=Shift+Left", "nextDirectory=Shift+Right", "toggleFitMode=Space", "scrollUp=Up", "flipV=V", "zoomOutCursor=WheelDown", "zoomInCursor=WheelUp", "crop=X", "prevImage=XButton1", "nextImage=XButton2", "toggleSlideshow=`"
EOT
# Tal como lo ve el usuario, con lo de $HOME por encima
qimgv_get() { as_user kreadconfig6 --file qimgv/qimgv.conf --group "$1" --key "$2"; }
while IFS='=' read -r key value; do
    is "${value}" "$(qimgv_get General "${key}")" "${key} in qimgv.conf"
done < <(sed -n '/^\[General\]/,/^$/{/=/p}' "${qimgv_conf}")
[[ "$(qimgv_get Controls shortcuts)" == *zoomInCursor=WheelUp* ]] || die "no wheel zoom in ${qimgv_conf}"
