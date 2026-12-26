"""Signing in to a domain share (smb://) with a smartcard: Kerberos PKINIT.

The card gets a Kerberos ticket (kinit with the OpenSC PKCS#11 module, which asks
for the card's PIN); GVfs' smb backend then signs in with that ticket instead of
a password. Needs the server's name, not its IP address: with an IP the server
falls back to NTLM, which can't use a smartcard.

The PIN goes to kinit over its stdin only (one line, then the pipe is closed, so
kinit can never try a second time with it): never on a command line, in the
environment, a file or a log. It is not kept anywhere; a ticket that is still
valid is used as it is (klist), without asking again.

    check_uri(uri)                 Fail unless it is smb://<server name>/…
    principal_of(user, realm)      "user@REALM" (realm in capitals; "" = the default realm)
    ticket()                       the valid ticket's principal, or "" (klist -s, klist)
    covers(have, want)             that ticket is the wanted user's
    kinit(principal, pin)          gets the ticket; Fail with what went wrong (code "pin": wrong PIN)
    explain(text)                  kinit's error text → (message, code)

Nothing here needs root, and nothing is written but Kerberos' own ticket cache.
Outside this app (once, by hand): the packages `opensc ccid pcsclite`, pcscd
running, and the domain in /etc/krb5.conf.
"""
import ipaddress
import os
import re
import shutil
import subprocess

from .proto import Fail

# OpenSC's PKCS#11 module (Arch: /usr/lib/opensc-pkcs11.so)
MODULES = ("/usr/lib/opensc-pkcs11.so", "/usr/lib/pkcs11/opensc-pkcs11.so", "/usr/lib64/opensc-pkcs11.so",
           "/usr/lib64/pkcs11/opensc-pkcs11.so", "/usr/lib/x86_64-linux-gnu/opensc-pkcs11.so")
TIMEOUT = 60                # seconds for kinit (the card and the domain controller both answer within a few)
SETUP = "Set up once: install opensc, ccid and pcsclite, start pcscd.socket, and add the domain to /etc/krb5.conf."
_principal = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._$/-]{0,127}(@[A-Za-z0-9][A-Za-z0-9.-]{0,254})?$")


def module():
    """the PKCS#11 module's path, or None (FILESD_TEST_PKCS11: the tests' stand-in)"""
    test = os.environ.get("FILESD_TEST_PKCS11")
    if test:
        return test if os.path.exists(test) else None
    return next((m for m in MODULES if os.path.exists(m)), None)


def host_of(uri):
    m = re.match(r"^[a-z][a-z0-9+.-]*://(?:[^@/]*@)?(\[[^\]]+\]|[^/:]+)", uri, re.I)
    return m.group(1).strip("[]") if m else ""


def check_uri(uri):
    """a smartcard signs in to smb:// only, and only by the server's name"""
    if not uri.lower().startswith("smb://"):
        raise Fail("A smartcard signs in to Windows shares (smb://) only", "invalid")
    host = host_of(uri)
    if not host:
        raise Fail("Not a server address (smb://server/share)", "invalid")
    try:
        ipaddress.ip_address(host)
    except ValueError:
        return host
    raise Fail("Use the server's name, not its IP address (smb://fileserver.domain.local/share): "
               "with an IP the server falls back to NTLM, which can't use a smartcard", "invalid")


def principal_of(user, realm=""):
    """user (or user@realm) and an optional realm → the Kerberos principal, realm in capitals"""
    user = (user or "").strip()
    realm = (realm or "").strip()
    if "@" in user:
        user, _, r = user.partition("@")
        realm = realm or r
    p = user + ("@" + realm.upper() if realm else "")
    if not _principal.match(p):
        raise Fail("The user name isn't one the domain can have (user, or user@DOMAIN.LOCAL)", "invalid")
    return p


def _env():
    env = dict(os.environ)
    env["LC_ALL"] = env["LANG"] = "C"           # the error texts are matched below
    return env


def ticket():
    """the principal of a ticket that is still valid, "" when there is none"""
    klist = shutil.which("klist")
    if not klist:
        return ""
    try:
        if subprocess.run([klist, "-s"], stdin=subprocess.DEVNULL, capture_output=True, timeout=10, env=_env()).returncode != 0:
            return ""
        out = subprocess.run([klist], stdin=subprocess.DEVNULL, capture_output=True, timeout=10, env=_env()).stdout
    except (OSError, subprocess.SubprocessError):
        return ""
    m = re.search(r"^Default principal:\s*(\S+)", out.decode("utf-8", "replace"), re.M)
    return m.group(1) if m else ""


def covers(have, want):
    """the ticket `have` is the user `want` asked for (no realm asked: any realm of that user)"""
    if not have:
        return False
    hu, _, hr = have.partition("@")
    wu, _, wr = want.partition("@")
    return hu.lower() == wu.lower() and (not wr or hr.upper() == wr.upper())


# kinit's (and the PKINIT / PKCS#11 layer's) error texts, first match wins. Written from the
# MIT Kerberos and OpenSC messages; not seen against a real card yet (spec 013)
_ERRORS = (
    (("ckr_pin_locked", "pin locked", "pin is locked", "pin blocked"),
     "The card's PIN is locked (too many wrong tries). It has to be unblocked before it works again.", "locked"),
    (("ckr_pin_incorrect", "pin incorrect", "incorrect pin", "wrong pin", "pin invalid", "invalid pin", "ckr_pin_invalid", "ckr_pin_len_range"),
     "Wrong PIN. Careful: after a few wrong tries the card locks itself.", "pin"),
    (("clock skew",),
     "This computer's clock and the domain's differ too much. Set the clock (timedatectl set-ntp true), then try again.", "clock"),
    (("ckr_token_not_present", "no smart card", "no smartcard", "token not present", "no slot", "no token", "no matching",
      "failed to find", "cannot open pkcs11", "ckr_device_removed", "ckr_slot_id_invalid", "no user identity", "no pkinit_identit",
      "pkcs11 error", "pkcs #11", "error loading"),
     "No smartcard found. Put the card in the reader and try again (the reader's service: systemctl status pcscd.socket).", "nocard"),
    (("cannot find kdc", "cannot contact any kdc", "cannot resolve", "unable to find realm", "default realm", "configuration file",
      "realm not local", "improper format of kerberos configuration", "cannot locate"),
     "Kerberos isn't set up for this domain: /etc/krb5.conf needs the domain's realm and its domain controller (kdc).", "setup"),
    (("not found in kerberos database", "client not found", "unknown client"),
     "The domain doesn't know this user. Check the name and the domain (user@DOMAIN.LOCAL).", "denied"),
    (("certificate", "kdc name mismatch", "revoked", "eku"),
     "The domain controller and the card didn't accept each other's certificate (the domain's CA under pkinit_anchors in /etc/krb5.conf?).", "denied"),
    (("preauthentication failed", "pre-authentication failed", "preauth"),
     "The domain didn't accept the card's sign-in (a wrong PIN, or a certificate it doesn't take).", "denied"),
    (("password incorrect", "password read interrupted", "eof"),
     "No smartcard was used for the sign-in: the card wasn't found, or Kerberos isn't set up for it (pkinit in /etc/krb5.conf).", "nocard"),
)


def explain(text):
    """(message, code) for what kinit wrote"""
    low = (text or "").lower()
    for needles, message, code in _ERRORS:
        if any(n in low for n in needles):
            return message, code
    lines = [ln.strip() for ln in (text or "").splitlines() if ln.strip()]
    last = lines[-1][:300] if lines else "kinit didn't say why"
    return "The smartcard sign-in didn't work: " + last, "io"


def kinit(principal, pin):
    """one try with this PIN (never a second one: the card counts wrong tries)"""
    exe = shutil.which("kinit")
    if not exe:
        raise Fail("Kerberos isn't installed (the krb5 package). " + SETUP, "unsupported")
    mod = module()
    if not mod:
        raise Fail("OpenSC isn't installed, so the smartcard can't be read. " + SETUP, "unsupported")
    if not isinstance(pin, str) or not pin or "\n" in pin or "\0" in pin or len(pin) > 256:
        raise Fail("That can't be the card's PIN", "pin")
    argv = [exe, "-X", "X509_user_identity=PKCS11:" + mod, "--", principal]
    try:
        # its own session: no terminal to ask on, so the PIN can only come from the pipe
        r = subprocess.run(argv, input=(pin + "\n").encode(), capture_output=True, timeout=TIMEOUT, env=_env(),
                           start_new_session=True)
    except subprocess.TimeoutExpired:
        raise Fail("The smartcard sign-in took too long (the card or the domain controller isn't answering)", "io")
    except OSError:
        raise Fail("kinit couldn't be started", "io")
    if r.returncode != 0:
        message, code = explain(r.stderr.decode("utf-8", "replace") + "\n" + r.stdout.decode("utf-8", "replace"))
        raise Fail(message, code)
    if not ticket():
        raise Fail("The sign-in went through, but there is no Kerberos ticket afterwards "
                   "(default_ccache_name in /etc/krb5.conf: a file, e.g. FILE:/tmp/krb5cc_%{uid})", "io")
