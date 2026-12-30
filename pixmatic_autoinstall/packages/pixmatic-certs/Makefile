CFLAGS ?= -O2 -g
override CFLAGS += -std=gnu17 -Wall -Wextra -Werror=implicit-function-declaration

all: pixmatic-certd pixmatic-pkcs11.so

pixmatic-certd: pixmatic-certd.c proto.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -o $@ $< -lcrypto

pixmatic-pkcs11.so: pixmatic-pkcs11.c proto.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -I/usr/include/p11-kit-1 -fPIC -shared -fvisibility=hidden -o $@ $< -pthread

clean:
	rm -f pixmatic-certd pixmatic-pkcs11.so

.PHONY: all clean
