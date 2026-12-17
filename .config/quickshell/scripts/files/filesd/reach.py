"""Shares: which paths live on a network file system, and whether it answers (spec 005).

A call on a share whose server is gone can block in the kernel for minutes and
can't be cancelled. So nothing that may touch a share runs on the main loop or
in the shared pool:

- share_of(path)       the share a path is on (its mount point, or one GVfs server's
                       folder), or None. It resolves links itself and never touches a
                       share to find out (it stops in front of every network mount point).
- Share                one per share: its own small lane of worker threads (a stuck call
                       holds only those), a 1-thread lane for thumbnails / previews, and
                       its state: ok | checking | offline (+ why).
- Offline is decided per share, not per request: a share with calls in flight and no
  sign of life (tick(): an entry read, a call that returned) for LIMIT seconds is
  offline. A busy but healthy share keeps ticking and never is.
- call(root, fn, budget)  a share touched in passing (a mount point in a local folder,
                       a Recent entry, a search walking in): fn in the share's lane,
                       waited for at most `budget`; raises Offline when it isn't there.
- An automount point (autofs) counts as a network share unless /etc/fstab or a systemd
  mount unit says its file system is a local one. Nothing here ever triggers it.

NET_FS is the one list of network file systems in the backend
(services/lib/FmSettings.js networkFs is the UI's copy: keep them in step).
"""
import concurrent.futures
import errno
import glob
import os
import re
import stat
import threading
import time
import urllib.parse

from gi.repository import GLib

from .proto import Fail, send

LIMIT = 5.0               # s without any sign of life while a call is in flight → offline
LANE = 2                  # worker threads per share (the bound on calls stuck there)
NET_FS = frozenset(("nfs", "nfs4", "cifs", "smb3", "smbfs", "sshfs", "fuse.sshfs", "fuse.gvfsd-fuse",
                    "fuse.rclone", "davfs", "fuse.davfs2", "9p", "afs", "ceph", "glusterfs", "fuse.s3fs",
                    "autofs"))
GVFS_FS = "fuse.gvfsd-fuse"
LOCAL_TYPES = frozenset(("ext2", "ext3", "ext4", "btrfs", "xfs", "vfat", "fat", "msdos", "exfat", "ntfs", "ntfs3",
                         "f2fs", "jfs", "reiserfs", "zfs", "bcachefs", "iso9660", "udf", "hfsplus", "nilfs2",
                         "tmpfs", "ramfs"))
# errors that mean "the server / network isn't there" (an answer, but a fast "offline")
NET_ERRNOS = frozenset(e for e in (getattr(errno, n, None) for n in (
    "EHOSTDOWN", "EHOSTUNREACH", "ENETUNREACH", "ENETDOWN", "ETIMEDOUT", "ECONNREFUSED", "ECONNRESET",
    "ECONNABORTED", "ENOTCONN", "ESTALE", "ENOLINK", "ECOMM")) if e is not None)

EXTRA_TYPES = {}          # mount point → type, merged into fs_types() (the test double only)
UNIT_DIRS = ("/etc/systemd/system", "/run/systemd/system", "/run/systemd/generator", "/run/systemd/generator.late",
             "/usr/lib/systemd/system")

_cur = threading.local()  # .share: the share whose lane this thread is working for


class Offline(Exception):
    """the share doesn't answer (now, or within a budget); idle: an automount point that isn't
    mounted — not looked at in passing (that would mount it)"""
    def __init__(self, share, why="", idle=False):
        super().__init__(why or "isn't answering")
        self.share, self.why, self.idle = share, why, idle


def offline_fail(root, why=""):
    return Fail("The server isn't answering", "offline", share=root, why=why)


# ── Which file system, which share ────────────────────────────────────────────

def fs_types():
    """mount point → file system type (the last mount on a point wins: an automount that is
    mounted shows its real type, an idle one "autofs")"""
    out = {}
    try:
        with open("/proc/self/mounts", "rb") as f:
            for line in f.read().splitlines():
                parts = line.split()
                if len(parts) >= 3:
                    # the kernel writes spaces etc. as octal escapes (\040)
                    raw = re.sub(rb"\\([0-7]{3})", lambda m: bytes([int(m.group(1), 8) & 0xFF]), parts[1])
                    out[raw.decode("utf-8", "surrogateescape")] = parts[2].decode("ascii", "replace")
    except OSError:
        pass
    out.update(EXTRA_TYPES)
    return out


_auto = {"at": 0.0, "types": {}}


def _automount_types():
    """mount point → file system type as /etc/fstab and the systemd mount units name it
    (read only; cached for 30 s)"""
    now = time.monotonic()
    if now - _auto["at"] < 30 and _auto["at"]:
        return _auto["types"]
    types = {}
    try:
        with open("/etc/fstab", encoding="utf-8", errors="replace") as f:
            types.update(parse_fstab(f.read()))
    except OSError:
        pass
    for d in UNIT_DIRS:
        for u in glob.glob(os.path.join(d, "*.mount")):
            try:
                with open(u, encoding="utf-8", errors="replace") as f:
                    where, what = parse_unit(f.read())
            except OSError:
                continue
            if where and what and where not in types:
                types[where] = what
    _auto.update(at=now, types=types)
    return types


def parse_fstab(text):
    out = {}
    for line in text.splitlines():
        parts = line.split("#", 1)[0].split()
        if len(parts) >= 3:
            out[os.path.normpath(parts[1].replace("\\040", " "))] = parts[2]
    return out


def parse_unit(text):
    """(Where, Type) of a systemd .mount unit"""
    where = what = ""
    for line in text.splitlines():
        k, _, v = line.strip().partition("=")
        if k == "Where":
            where = os.path.normpath(v.strip())
        elif k == "Type":
            what = v.strip()
    return where, what


def automount_local(point):
    """an idle automount point whose file system is known to be local (/boot, /efi …)"""
    return _automount_types().get(point, "") in LOCAL_TYPES


def is_net(point, types):
    t = types.get(point)
    if t is None or t not in NET_FS:
        return False
    return not (t == "autofs" and automount_local(point))


def net_mounts(types=None):
    """every mount point that is a share (GVfs' FUSE folder counts by its servers)"""
    types = types if types is not None else fs_types()
    return {p for p in types if is_net(p, types)}


def share_of(path, types=None):
    """the root of the share `path` is on, or None (local). Links are resolved here, one
    component at a time, and never past a network mount point: nothing on a share is touched."""
    types = types if types is not None else fs_types()
    p = os.path.normpath(path) if path.startswith("/") else None
    if p is None:
        return None
    for _hop in range(40):
        cur = "/"
        rest = [c for c in p.split("/") if c]
        restart = None
        for i, comp in enumerate(rest):
            if types.get(cur) == GVFS_FS:
                return os.path.join(cur, comp)        # one GVfs server = one share
            if is_net(cur, types):
                return cur
            nxt = os.path.join(cur, comp)
            if is_net(nxt, types) and types.get(nxt) != GVFS_FS:
                return nxt
            if types.get(nxt) == GVFS_FS:
                if i + 1 < len(rest):
                    return os.path.join(nxt, rest[i + 1])
                return None                              # the GVfs folder itself: just a list of servers
            try:
                st = os.lstat(nxt)
            except OSError:
                return None                              # not there (locally): nothing to wait for
            if stat.S_ISLNK(st.st_mode):
                try:
                    target = os.readlink(nxt)
                except OSError:
                    return None
                restart = os.path.normpath(os.path.join(cur, target, *rest[i + 1:]))
                break
            cur = nxt
        if restart is None:
            if is_net(cur, types):
                return cur
            return None
        p = restart
    return None


def server_name(root):
    """who a share is on, for one line in the UI: a mount's host (//192.168.1.10/media →
    192.168.1.10), a GVfs server's host=, else the folder's name"""
    base = os.path.basename(root.rstrip("/"))
    m = re.search(r"(?:^|[,:])host=([^,]+)", base)
    if m:
        return urllib.parse.unquote(m.group(1))
    try:
        with open("/proc/self/mounts", "rb") as f:
            for line in f.read().splitlines():
                parts = line.split()
                if len(parts) >= 3:
                    mp = re.sub(rb"\\([0-7]{3})", lambda x: bytes([int(x.group(1), 8) & 0xFF]), parts[1])
                    if mp.decode("utf-8", "surrogateescape") == root and parts[2] != b"autofs":
                        src = parts[0].decode("utf-8", "replace")
                        h = re.match(r"^//([^/]+)/", src) or re.match(r"^([^:/]+):", src)
                        return h.group(1) if h else src
    except OSError:
        pass
    return base or root


def kind_of(root, types=None):
    types = types if types is not None else fs_types()
    return "automount" if types.get(root) == "autofs" else "net"


# ── Shares and their state ────────────────────────────────────────────────────

class Share:
    def __init__(self, reg, root, kind):
        self.reg, self.root, self.kind = reg, root, kind
        self.state = "unknown"            # unknown | checking | ok | offline
        self.why = ""
        self.lane = concurrent.futures.ThreadPoolExecutor(LANE, thread_name_prefix="filesd-share")
        self.thumbs = concurrent.futures.ThreadPoolExecutor(1, thread_name_prefix="filesd-share-thumb")
        self.lock = threading.Lock()
        self.inflight = 0
        self.last = time.monotonic()
        self.requests = set()             # open requests in this lane (Server's Request objects)
        self.probing = False
        self.probe_at = 0.0
        self.waiters = []                 # [deadline, cb] waiting for the probe (main loop)
        self.exists = {}                  # path → whether a probe found it (a bookmark's "missing")

    def name(self):
        return os.path.basename(self.root.rstrip("/")) or self.root

    def tick(self):
        self.last = time.monotonic()

    # a worker of this share's lane runs fn (counted in flight, a sign of life when it ends)
    def run(self, fn):
        prev = getattr(_cur, "share", None)
        _cur.share = self
        with self.lock:
            if self.inflight == 0:
                self.last = time.monotonic()
            self.inflight += 1
        net = None
        try:
            return fn()
        except OSError as e:
            if e.errno in NET_ERRNOS:
                net = e.strerror or "network error"
                raise offline_fail(self.root, net)
            raise
        finally:
            with self.lock:
                self.inflight -= 1
            self.last = time.monotonic()
            _cur.share = prev
            if net:
                GLib.idle_add(lambda: self.reg.set_state(self, "offline", net) and False)
            else:
                GLib.idle_add(lambda: self.reg.answered(self) and False)

    def submit(self, fn, thumbs=False):
        return (self.thumbs if thumbs else self.lane).submit(self.run if not thumbs else _plain, fn)

    def probe(self, cb=None, path=None):
        """is it there? os.stat of `path` (or the root) in a thread of its own, at most one
        at a time; cb(ok) on the main loop when it answers, False after LIMIT"""
        if cb is not None:
            self.waiters.append([time.monotonic() + LIMIT, cb])
        if self.probing:
            return
        self.probing = True
        self.probe_at = time.monotonic()
        target = path or self.root

        def go():
            try:
                self.run(lambda: os.stat(target))
                self.exists[target] = True
            except FileNotFoundError:
                self.exists[target] = False
            except Exception:  # noqa: BLE001  (an answer all the same: denied …)
                pass
            finally:
                self.probing = False
        threading.Thread(target=go, name="filesd-probe", daemon=True).start()

    def resolve(self, ok):
        ws, self.waiters = self.waiters, []
        for _, cb in ws:
            cb(ok)


def _plain(fn):
    return fn()


class Registry:
    """every share seen so far (main loop; workers read it)"""
    def __init__(self, on_change=None):
        self.shares = {}
        self.on_change = on_change or (lambda share: None)
        self.lock = threading.Lock()
        self.timer = GLib.timeout_add(1000, self._check)

    def get(self, root, types=None):
        with self.lock:
            s = self.shares.get(root)
            if s is None:
                s = self.shares[root] = Share(self, root, kind_of(root, types))
            return s

    def for_path(self, path, types=None):
        root = share_of(path, types)
        return self.get(root, types) if root else None

    def set_state(self, share, state, why=""):
        """main loop"""
        if share.state == state and share.why == why:
            return False
        share.state, share.why = state, why
        if state == "offline":
            for r in list(share.requests):
                r.fail_offline()
            share.resolve(False)
        elif state == "ok":
            share.resolve(True)
        send({"event": "reach", "share": share.root, "state": state, "why": why})
        self.on_change(share)
        return False

    def answered(self, share):
        """a call there returned: it's there"""
        if share.state != "ok":
            self.set_state(share, "ok")
        elif share.waiters:
            share.resolve(True)
        return False

    def _check(self):
        now = time.monotonic()
        for s in list(self.shares.values()):
            if s.inflight > 0 and now - s.last > LIMIT and s.state != "offline":
                self.set_state(s, "offline", "")
            if s.waiters:
                due = [w for w in s.waiters if w[0] <= now]
                if due:
                    s.waiters = [w for w in s.waiters if w[0] > now]
                    for _, cb in due:
                        cb(False)
        return True


registry = None           # set by the server (None in the one-shot --search: no shares known)


def current():
    return getattr(_cur, "share", None)


def tick():
    """a sign of life from inside a share's lane (an entry read)"""
    s = getattr(_cur, "share", None)
    if s is not None:
        s.last = time.monotonic()


def guard(path, types=None):
    """the share `path` leads to when that isn't the one this thread already works on; else None"""
    if registry is None:
        return None
    root = share_of(path, types)
    if root is None:
        return None
    cur = current()
    if cur is not None and cur.root == root:
        return None
    return root


class Budget:
    """time for several calls on shares touched in passing (Recent, Starred, a folder's mount
    points): `total` seconds in all; a share that ran out once is skipped after that"""
    def __init__(self, total):
        self.end = time.monotonic() + total
        self.dead = set()
        self.types = None

    def call(self, root, fn):
        if registry is None:
            return fn()
        if root in self.dead:
            raise Offline(root)
        if self.types is None:
            self.types = fs_types()
        if self.types.get(root) == "autofs":
            raise Offline(root, idle=True)          # (an idle automount point is never mounted in passing)
        s = registry.get(root)
        if s.state == "offline":
            self.dead.add(root)
            raise Offline(root, s.why)
        fut = s.submit(fn)
        try:
            return fut.result(max(0.0, self.end - time.monotonic()))
        except concurrent.futures.TimeoutError:
            self.dead.add(root)
            raise Offline(root)
        except Fail as e:
            if e.code == "offline":
                self.dead.add(root)
                raise Offline(root, getattr(e, "extra", {}).get("why", ""))
            raise


def call(root, fn, budget):
    return Budget(budget).call(root, fn)
