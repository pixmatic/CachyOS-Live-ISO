installed sddm || return 0
# En Calamares lo activa dmcheck al verlo instalado (decisiones §7)
enable_unit sddm.service
