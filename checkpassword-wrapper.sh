#!/bin/bash
# checkpassword-wrapper.sh
# by Nebojsa Milovanovic Nesha
#
# Dovecot passdb checkpassword wrapper for qmail-style checkpassword
# that authenticates via any (external) auth daemon.
#
# Problem solved: Dovecot's auth process runs as uid=dovecot (unprivileged),
# but qmail's checkpassword needs root.
# This wrapper delegates the actual auth call to a setuid-root C binary (cp-setuid-wrapper).
#
# Usage in Dovecot auth-checkpassword.conf.ext:
#   passdb { driver = checkpassword; args = /usr/local/bin/checkpassword-wrapper }
#
# Dovecot automatically appends /usr/libexec/dovecot/checkpassword-reply as $1.

REPLY_PROG="$1"

# Read username and password from fd3 (checkpassword protocol)
{
    IFS= read -r -d '' USERNAME
    IFS= read -r -d '' PASSWORD
} <&3

# Normalize username to lowercase (defense against case-variant attacks)
USERNAME=$(printf '%s' "$USERNAME" | tr '[:upper:]' '[:lower:]')

# Validate username — allow only safe characters
if ! printf '%s' "$USERNAME" | grep -qE '^[a-z0-9._@-]+$'; then
    exit 1
fi

# Authenticate via setuid wrapper (elevates to root for RADIUS access)
printf '%s\0%s\0' "$USERNAME" "$PASSWORD" | \
    /usr/local/bin/cp-setuid-wrapper /bin/true 3<&0
AUTH_RESULT=$?

if [ "$AUTH_RESULT" -eq 0 ]; then
    # Set ORIG_UID so checkpassword-reply can verify execution safety
    export ORIG_UID=$(id -u)
    exec "$REPLY_PROG"
else
    exit 1
fi
