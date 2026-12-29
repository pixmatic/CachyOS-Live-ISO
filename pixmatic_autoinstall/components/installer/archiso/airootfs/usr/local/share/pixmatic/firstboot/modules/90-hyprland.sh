installed hyprland || return 0

# hyprland.lua (terminal, teclado…) es de chezmoi (decisiones §7): aquí no se crea.
# Es el último módulo: si falla otro, entrar en tty1 no lanza Hyprland.

# El login de fish en tty1 lanza Hyprland (el Exec= de hyprland.desktop). Sin
# "exec": al salir de Hyprland se queda la consola.
as_user mkdir -p "${home}/.config/fish/conf.d"
as_user tee "${home}/.config/fish/conf.d/pixmatic-hyprland.fish" > /dev/null <<'EOF'
# pixmatic: inicio de sesión directo en tty1 -> Hyprland
if status is-login; and test (tty) = /dev/tty1; and not set -q WAYLAND_DISPLAY
    start-hyprland
end
EOF
as_user fish --no-execute "${home}/.config/fish/conf.d/pixmatic-hyprland.fish"
