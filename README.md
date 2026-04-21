# dovecot-qmail-checkpassword

Dovecot IMAP authentication bridge for installations that use **qmail-style
`checkpassword`**. Solves the privilege mismatch between
Dovecot's unprivileged auth process and qmail's checkpassword which requires
root.

Tested on: Dovecot 2.3.21, Slackware-based Linux, qmail checkpassword.

---

## Problem

Dovecot's auth process runs as `uid=dovecot` (typically uid 94). qmail's
`checkpassword` binary needs root.

Additionally, `checkpassword` must not have the setuid bit set, because Dovecot
explicitly refuses to execute setuid binaries (`checkpassword: The
checkpassword couldn't be run securely`).

## Solution

Two-layer wrapper:

```
Dovecot auth (uid=dovecot)
  └─► checkpassword-wrapper.sh    [bash, uid=dovecot]
        ├─ reads username+password from fd3
        ├─ lowercases username
        ├─ validates username charset
        └─► cp-setuid-wrapper      [C setuid binary, uid→root]
              └─► dovecot-checkpassword  [qmail, now running as root]
                    └─► auth
                          └─► checkpassword-reply → Dovecot OK
```

The C binary (`cp-setuid-wrapper`) is the only setuid piece. It contains no
shell, no user-input interpretation — just `setuid(0)` + `execv()`. The bash
wrapper handles input normalization and validation before escalating.

---

## Files

| File | Description |
|------|-------------|
| `checkpassword-wrapper.sh` | Main bash wrapper — reads fd3, validates, calls C wrapper |
| `cp-wrapper.c` | Minimal setuid-root C binary source |
| `auth-checkpassword.conf.ext` | Dovecot passdb/userdb config snippet |

---

## Installation

### 1. Copy qmail checkpassword (without setuid bit)

Dovecot refuses to run setuid binaries. Copy checkpassword to a new location
without the setuid bit:

```bash
cp /var/qmail/bin/checkpassword /usr/local/bin/dovecot-checkpassword
chmod 711 /usr/local/bin/dovecot-checkpassword
chown root:root /usr/local/bin/dovecot-checkpassword
```

### 2. Build and install the setuid C wrapper

```bash
gcc -o cp-setuid-wrapper cp-wrapper.c
chown root:root cp-setuid-wrapper
chmod 4755 cp-setuid-wrapper
cp -p cp-setuid-wrapper /usr/local/bin/
```

Verify:
```bash
ls -la /usr/local/bin/cp-setuid-wrapper
# Expected: -rwsr-xr-x 1 root root ...
```

### 3. Install the bash wrapper

```bash
cp checkpassword-wrapper.sh /usr/local/bin/checkpassword-wrapper
chmod 755 /usr/local/bin/checkpassword-wrapper
chown root:root /usr/local/bin/checkpassword-wrapper
```

**Edit the script** if your qmail checkpassword is at a different path than
`/usr/local/bin/dovecot-checkpassword` (line in `cp-wrapper.c`).

### 4. Configure Dovecot

**`/etc/dovecot/conf.d/10-master.conf`** — auth-worker must run as root:

```
service auth-worker {
  user = root
}
```

**`/etc/dovecot/conf.d/10-auth.conf`** — enable checkpassword, disable plaintext
restriction if needed:

```
disable_plaintext_auth = no
auth_mechanisms = plain
!include auth-checkpassword.conf.ext
```

**`/etc/dovecot/conf.d/auth-checkpassword.conf.ext`** — copy from this repo and
adjust the `userdb` `home=` path and `uid=/gid=` to match your mail storage:

```
passdb {
  driver = checkpassword
  args = /usr/local/bin/checkpassword-wrapper
}

userdb {
  driver = static
  args = uid=mail gid=mail home=/var/mail/%1n/%n
}
```

**`/etc/dovecot/conf.d/10-mail.conf`** — if your mail user has a low UID
(system user), allow it:

```
first_valid_uid = 8
```

Replace `8` with the actual UID of your mail user (`id mail`).

### 5. Restart and test

```bash
/etc/rc.d/rc.dovecot restart        # or: systemctl restart dovecot

# Auth test (does not require IMAP connection)
doveadm auth test username password

# Full IMAP test
telnet localhost 143
a login username password
a logout
```

---

## Security notes

- **Shell injection**: The bash wrapper passes username and password via
  `printf '%s\0%s\0'` with quoted variables — no shell expansion occurs.
- **Username validation**: Only `[a-z0-9._@-]` characters are allowed after
  lowercasing. Any other input causes immediate `exit 1`.
- **Case normalization**: `NESHA`, `Nesha`, `nesha` all resolve to `nesha`
  before authentication.
- **Setuid scope**: Only `cp-setuid-wrapper` is setuid. It calls `execv()`
  directly with no shell, no string formatting, no user input handling.
- **Dovecot's own checkpassword-reply**: Dovecot automatically appends its
  reply binary as `$1`. The wrapper passes this through unchanged.

---

## Troubleshooting

Enable debug logging temporarily in `10-auth.conf`:

```
auth_debug = yes
auth_verbose = yes
```

**Do not enable `auth_debug_passwords = yes` in production** — it logs
cleartext passwords to syslog.

Common exit codes from checkpassword:
- `0` — success
- `1` — wrong password or user not found
- `111` — internal error (often a permissions or config file access problem)

---

## Author
Nebojsa Milovanovic

## License
MIT License © 2026 Nesha
