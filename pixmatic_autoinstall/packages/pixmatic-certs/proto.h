/* Protocolo entre pixmatic-pkcs11.so y pixmatic-certd: un paquete de petición
 * y uno de respuesta por conexión (SOCK_SEQPACKET). */
#pragma once

#include <stdint.h>

#define CERTS_SOCKET "/run/pixmatic-certs.sock"
#define CERTS_VERSION 1
#define CERTS_ID_LEN 20       /* SHA-1 de la clave pública, como CKA_ID */
#define CERTS_DATA_MAX 512
#define CERTS_REPLY_MAX (128 * 1024)

enum certs_op {
    CERTS_LIST = 1,
    CERTS_SIGN = 2,
};

enum certs_status {
    CERTS_OK = 0,
    CERTS_CANCELLED = 1,      /* polkit no lo ha autorizado */
    CERTS_ERROR = 2,
};

enum certs_padding {
    CERTS_PKCS1 = 1,          /* data: DigestInfo ya montado */
    CERTS_PSS = 2,            /* data: el resumen (hash_bits) */
};

struct certs_request {
    uint32_t version;
    uint32_t op;
    uint8_t id[CERTS_ID_LEN];
    uint32_t padding;
    uint32_t hash_bits;       /* PSS: 256, 384 o 512, también en MGF1 */
    uint32_t salt_len;        /* PSS */
    uint32_t data_len;
    uint8_t data[CERTS_DATA_MAX];
};

/* Respuesta: la cabecera y, después,
 *   SIGN: count bytes de firma
 *   LIST: count certificados; cada uno, un uint32_t (1: hay clave privada) y
 *         CERTS_FIELDS campos: uint32_t con la longitud y los bytes. Ya
 *         separados, para que el módulo no necesite ninguna biblioteca. */
struct certs_reply {
    uint32_t version;
    uint32_t status;
    uint32_t count;
};

enum certs_field {
    F_LABEL, F_ID, F_VALUE, F_SUBJECT, F_ISSUER, F_SERIAL, F_MODULUS, F_EXPONENT,
    CERTS_FIELDS
};
