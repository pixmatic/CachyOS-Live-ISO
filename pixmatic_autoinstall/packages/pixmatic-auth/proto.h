/* Protocolo entre pam_pixmatic.so y pixmatic-authd: un paquete de petición y
 * uno de respuesta por conexión (SOCK_SEQPACKET). */
#pragma once

#include <stdint.h>

#define PIXMATIC_SOCKET "/run/pixmatic-auth.sock"
#define PIXMATIC_VERSION 1
#define PIXMATIC_PIN_MAX 256

enum pixmatic_method {
    PIXMATIC_TPM2 = 0,
    PIXMATIC_FIDO2 = 1,
};

enum pixmatic_status {
    PIXMATIC_OK = 0,
    PIXMATIC_BAD = 1,         /* PIN incorrecto */
    PIXMATIC_LOCKED = 2,      /* demasiados fallos: no se ha intentado */
    PIXMATIC_UNAVAILABLE = 3, /* sin TPM, sin llave inscrita, error... */
    PIXMATIC_DENIED = 4,      /* petición no válida o usuario no autorizado */
    PIXMATIC_SEVERAL_KEYS = 5, /* más de una llave conectada: no se ha intentado */
    PIXMATIC_NOT_ENROLLED = 6, /* consulta: no hay ningún PIN inscrito */
};

struct pixmatic_request {
    uint32_t version;
    uint32_t method;
    uint32_t uid;     /* usuario que se autentica */
    /* 1..PIXMATIC_PIN_MAX; el PIN va sin NUL final. 0: consulta, sin
     * probar nada; con FIDO2, si hay una llave (y solo una) conectada; con
     * TPM2, si hay un PIN inscrito */
    uint32_t pin_len;
    char pin[PIXMATIC_PIN_MAX];
};

struct pixmatic_reply {
    uint32_t version;
    uint32_t status;
};
