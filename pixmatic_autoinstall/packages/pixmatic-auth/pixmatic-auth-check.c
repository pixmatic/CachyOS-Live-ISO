/* pixmatic-auth-check [servicio PAM]: autentica al usuario actual, para probar
 * el módulo sin tocar sudo ni el login. Por defecto usa el servicio
 * "pixmatic-auth" del paquete, que solo lleva pam_pixmatic.so. */
#include <pwd.h>
#include <security/pam_appl.h>
#include <security/pam_misc.h>
#include <stdio.h>
#include <unistd.h>

int main(int argc, char **argv) {
    struct pam_conv conv = {misc_conv, NULL};
    pam_handle_t *pamh = NULL;
    struct passwd *pw = getpwuid(getuid());
    if (!pw)
        return 2;
    int r = pam_start(argc > 1 ? argv[1] : "pixmatic-auth", pw->pw_name, &conv, &pamh);
    if (r == PAM_SUCCESS)
        r = pam_authenticate(pamh, 0);
    printf("%s: %s\n", pw->pw_name, r == PAM_SUCCESS ? "OK" : pam_strerror(pamh, r));
    pam_end(pamh, r);
    return r == PAM_SUCCESS ? 0 : 1;
}
