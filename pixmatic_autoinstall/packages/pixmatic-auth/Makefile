CFLAGS ?= -O2 -g
override CFLAGS += -std=gnu17 -Wall -Wextra -Werror=implicit-function-declaration

all: pixmatic-authd pam_pixmatic.so pixmatic-auth-check

pixmatic-authd: pixmatic-authd.c proto.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -o $@ $< -lcryptsetup -lfido2 -ljson-c -ltss2-esys -ltss2-tctildr -pthread

pam_pixmatic.so: pam_pixmatic.c proto.h
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -fPIC -shared -fvisibility=default -o $@ $< -lpam

pixmatic-auth-check: pixmatic-auth-check.c
	$(CC) $(CPPFLAGS) $(CFLAGS) $(LDFLAGS) -o $@ $< -lpam -lpam_misc

clean:
	rm -f pixmatic-authd pam_pixmatic.so pixmatic-auth-check

.PHONY: all clean
