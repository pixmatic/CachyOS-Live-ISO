/* pam_pixmatic.so: pide el PIN del TPM2 y, si no, el de una llave FIDO2, y
 * los comprueba con pixmatic-authd (docs/decisiones.md §17).
 *
 * Argumentos:
 *   methods=tpm2,fido2  métodos admitidos (por defecto, los dos)
 *   tries=3             intentos del PIN del TPM antes de pasar a la llave
 *   socket=RUTA         socket del servicio (pruebas)
 *
 * Son dos preguntas: el PIN del TPM nunca se envía a una llave, porque
 * gastaría sus intentos. El resultado de cada intento va en el texto de la
 * pregunta siguiente: hyprlock no muestra los mensajes informativos.
 *
 * Con polkit, dos diferencias, por hyprpolkitagent: no envía respuestas vacías,
 * así que a la llave se pasa con un espacio (vale en todos los servicios); y un
 * doble Intro contesta a la pregunta siguiente, así que tras un fallo del PIN
 * no se pasa a la llave: el PIN del TPM podría acabar en ella. Además, una
 * respuesta vacía a la pregunta de la llave vuelve a la del TPM: son las
 * pestañas de nuestra ventana (Polkit.qml). */
#define _GNU_SOURCE
#include <pwd.h>
#include <security/pam_ext.h>
#include <security/pam_modules.h>
#include <security/pam_modutil.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <syslog.h>
#include <unistd.h>

#include "proto.h"

struct options {
    bool method[2];
    int tries;
    const char *socket;
};

static bool parse_options(pam_handle_t *pamh, int argc, const char **argv, struct options *o) {
    *o = (struct options){.method = {true, true}, .tries = 3, .socket = PIXMATIC_SOCKET};
    for (int i = 0; i < argc; i++) {
        const char *a = argv[i];
        if (!strcmp(a, "methods=tpm2,fido2"))
            o->method[PIXMATIC_TPM2] = o->method[PIXMATIC_FIDO2] = true;
        else if (!strcmp(a, "methods=tpm2"))
            o->method[PIXMATIC_FIDO2] = false;
        else if (!strcmp(a, "methods=fido2"))
            o->method[PIXMATIC_TPM2] = false;
        else if (!strncmp(a, "tries=", 6) && a[6] >= '1' && a[6] <= '9' && !a[7])
            o->tries = a[6] - '0';
        else if (!strncmp(a, "socket=/", 8))
            o->socket = a + 7;
        else {
            /* Un argumento mal escrito no debe relajar los métodos */
            pam_syslog(pamh, LOG_ERR, "invalid argument: %s", a);
            return false;
        }
    }
    return true;
}

static enum pixmatic_status ask_service(pam_handle_t *pamh, const struct options *o,
                                        enum pixmatic_method method, uid_t uid, const char *pin) {
    struct pixmatic_request req = {.version = PIXMATIC_VERSION, .method = method, .uid = uid};
    struct pixmatic_reply reply;
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    enum pixmatic_status status = PIXMATIC_UNAVAILABLE;

    size_t pin_len = strlen(pin);
    if (pin_len > sizeof req.pin)
        return PIXMATIC_BAD;
    if (strlen(o->socket) >= sizeof addr.sun_path)
        return PIXMATIC_UNAVAILABLE;
    strcpy(addr.sun_path, o->socket);
    req.pin_len = pin_len;
    memcpy(req.pin, pin, pin_len);
    size_t len = offsetof(struct pixmatic_request, pin) + pin_len;

    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    struct timeval timeout = {.tv_sec = 90}; /* el servicio acaba antes */
    if (fd < 0 || setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout) < 0
        || setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout) < 0
        || connect(fd, (struct sockaddr *)&addr, sizeof addr) < 0
        || send(fd, &req, len, MSG_NOSIGNAL) != (ssize_t)len)
        pam_syslog(pamh, LOG_ERR, "%s: %m", o->socket);
    else if (recv(fd, &reply, sizeof reply, 0) != sizeof reply || reply.version != PIXMATIC_VERSION)
        pam_syslog(pamh, LOG_ERR, "no valid reply from pixmatic-authd");
    else
        status = reply.status;
    if (fd >= 0)
        close(fd);
    explicit_bzero(&req, sizeof req);
    return status;
}

/* Pregunta y comprueba. *empty: Intro en blanco o un espacio, no se ha probado nada. */
static int try_pin(pam_handle_t *pamh, const struct options *o, enum pixmatic_method method, uid_t uid,
                   const char *notice, const char *prompt, bool *empty, enum pixmatic_status *status) {
    char *pin = NULL;
    int r = pam_prompt(pamh, PAM_PROMPT_ECHO_OFF, &pin, "%s%s", notice, prompt);
    if (r != PAM_SUCCESS || !pin) {
        free(pin);
        return r != PAM_SUCCESS ? r : PAM_CONV_ERR;
    }
    *empty = !pin[0] || !strcmp(pin, " ");
    if (!*empty)
        *status = ask_service(pamh, o, method, uid, pin);
    explicit_bzero(pin, strlen(pin));
    free(pin);
    return PAM_SUCCESS;
}

int pam_sm_authenticate(pam_handle_t *pamh, int flags, int argc, const char **argv) {
    (void)flags;
    struct options o;
    const char *user;
    if (!parse_options(pamh, argc, argv, &o))
        return PAM_SERVICE_ERR;
    int r = pam_get_user(pamh, &user, NULL);
    if (r != PAM_SUCCESS)
        return r;
    struct passwd *pw = pam_modutil_getpwnam(pamh, user);
    if (!pw)
        return PAM_USER_UNKNOWN;
    uid_t uid = pw->pw_uid;

    pam_fail_delay(pamh, 1000000);
    const char *notice = "";
    bool empty;
    enum pixmatic_status status;

    /* Sin ningún PIN inscrito, directamente la llave. Si la consulta falla, se
     * pregunta igual. */
    bool ask_tpm = o.method[PIXMATIC_TPM2];
    if (ask_tpm && o.method[PIXMATIC_FIDO2])
        ask_tpm = ask_service(pamh, &o, PIXMATIC_TPM2, uid, "") != PIXMATIC_NOT_ENROLLED;

    const void *service = NULL;
    bool polkit = pam_get_item(pamh, PAM_SERVICE, &service) == PAM_SUCCESS && service
        && !strcmp(service, "polkit-1");

    int i = 0;
again:
    if (ask_tpm) {
        const char *prompt = !o.method[PIXMATIC_FIDO2] ? "PIN del TPM: "
                             : polkit                  ? "PIN del TPM (espacio e Intro: usar llave): "
                                                       : "PIN del TPM (Intro: usar llave): ";
        bool use_key = false;
        for (; i < o.tries; i++) {
            r = try_pin(pamh, &o, PIXMATIC_TPM2, uid, notice, prompt, &empty, &status);
            if (r != PAM_SUCCESS)
                return r;
            if (empty) {
                notice = "";
                use_key = true;
                break;
            }
            if (status == PIXMATIC_OK)
                return PAM_SUCCESS;
            if (status == PIXMATIC_DENIED)
                return PAM_AUTH_ERR;
            notice = status == PIXMATIC_BAD      ? "PIN incorrecto. "
                     : status == PIXMATIC_LOCKED ? "PIN del TPM bloqueado por fallos. "
                                                 : "TPM no disponible. ";
            if (status != PIXMATIC_BAD)
                break;
        }
        if (polkit && !use_key) {
            pam_error(pamh, "%s", notice);
            return PAM_AUTH_ERR;
        }
    }
    /* Con varias llaves, terminar sin llegar a pedir el PIN. Solo si antes se
     * ha preguntado por el TPM: fallar sin ninguna pregunta dejaría a hyprlock
     * reintentando sin parar. El servicio lo vuelve a comprobar con el PIN. */
    if (ask_tpm && o.method[PIXMATIC_FIDO2]
        && ask_service(pamh, &o, PIXMATIC_FIDO2, uid, "") == PIXMATIC_SEVERAL_KEYS) {
        pam_error(pamh, "%sHay varias llaves: conecta una sola.", notice);
        return PAM_AUTH_ERR;
    }
    if (o.method[PIXMATIC_FIDO2]) {
        r = try_pin(pamh, &o, PIXMATIC_FIDO2, uid, notice,
                    "PIN de la llave (y tócala cuando parpadee): ", &empty, &status);
        if (r != PAM_SUCCESS)
            return r;
        if (!empty && status == PIXMATIC_OK)
            return PAM_SUCCESS;
        if (empty && polkit && ask_tpm) {
            notice = "";
            goto again;
        }
        notice = empty                             ? ""
                 : status == PIXMATIC_BAD          ? "PIN de la llave incorrecto."
                 : status == PIXMATIC_LOCKED       ? "Llave bloqueada por fallos."
                 : status == PIXMATIC_SEVERAL_KEYS ? "Hay varias llaves: conecta una sola."
                                                   : "Llave no disponible.";
    }
    if (notice[0])
        pam_error(pamh, "%s", notice);
    return PAM_AUTH_ERR;
}

int pam_sm_setcred(pam_handle_t *pamh, int flags, int argc, const char **argv) {
    (void)pamh, (void)flags, (void)argc, (void)argv;
    return PAM_SUCCESS;
}
