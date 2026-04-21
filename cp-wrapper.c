/*
 * cp-wrapper.c
 * by Nebojsa Milovanovic Nesha
 *
 * Minimal setuid-root wrapper that re-executes qmail's checkpassword binary
 * as root. Required because:
 *   - Dovecot's auth-worker runs as uid=dovecot (unprivileged)
 *   - qmail checkpassword needs root
 *   - Bash scripts cannot be setuid on Linux (kernel ignores setuid on scripts)
 *
 * Security:
 *   - No shell involved — uses execv() directly
 *   - No user input interpreted — argv is passed through unchanged
 *   - Binary must be owned root:root with mode 4755
 *
 * Build:
 *   gcc -o cp-setuid-wrapper cp-wrapper.c
 *   chown root:root cp-setuid-wrapper
 *   chmod 4755 cp-setuid-wrapper
 *   cp -p cp-setuid-wrapper /usr/local/bin/
 */

#include <unistd.h>

int main(int argc, char *argv[]) {
    setuid(0);
    setgid(0);
    execv("/usr/local/bin/dovecot-checkpassword", argv);
    return 1;
}
