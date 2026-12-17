"""A share that doesn't answer, for the tests (spec 005). Installed only by
server.main() when FILESD_TEST_DEADSHARE is set in the environment (the test
harness sets it; nothing in the protocol can), or in-process by a test.

    {"prefix": "/tmp/x/share",   a real folder that counts as a network file system
     "mode": "cifs" | "autofs",  mounted (server gone) or an idle automount point
     "gate": "/tmp/x/gate",      while this file exists every call under prefix blocks
     "log": "/tmp/x/calls",      one line per call under prefix: thread, main?, call, path
     "slow": 0.0,                > 0: calls don't block, each takes this long (a slow, live share)
     "fail": 0,                  an errno: every call fails at once with it (EHOSTDOWN …)
     "root": "/tmp/x"}           where an "everywhere" search starts (instead of /)

It wraps the os / builtins calls the daemon makes (stat, lstat, scandir and its
entries, listdir, statvfs, open, access, chmod, readlink, …) and watch._monitor.
Gio's own I/O, the thumbnail factory and child processes go past it.
"""
import builtins
import os
import threading
import time

_real = {}
_lock = threading.Lock()
cfg = {}


def _resolve(p, follow):
    """where p really is (links resolved with the real calls; the last one only when followed)"""
    for _ in range(40):
        parts = [c for c in p.split("/") if c]
        cur, restart = "/", None
        for i, c in enumerate(parts):
            nxt = cur.rstrip("/") + "/" + c
            last = i == len(parts) - 1
            if last and not follow:
                return nxt
            try:
                st = _real["lstat"](nxt)
            except OSError:
                return _real["normpath"]("/".join([nxt] + parts[i + 1:]))
            if (st.st_mode & 0o170000) == 0o120000:
                t = _real["readlink"](nxt)
                restart = _real["normpath"]("/".join([t if t.startswith("/") else cur.rstrip("/") + "/" + t] + parts[i + 1:]))
                break
            cur = nxt
        if restart is None:
            return cur
        p = restart
    return p


def _under(p, follow=True):
    if isinstance(p, int) or p is None:
        return False
    try:
        p = os.fsdecode(p)
    except TypeError:
        return False
    if not p.startswith("/"):
        return False
    pre = cfg["prefix"]
    p = _resolve(_real["normpath"](p), follow)
    return p == pre or p.startswith(pre + "/")


def _hit(name, p, follow=True):
    if not _under(p, follow):
        return
    t = threading.current_thread()
    with _lock:
        with _real["open"](cfg["log"], "a") as f:
            f.write("%s\t%d\t%s\t%s\n" % (t.name, t is threading.main_thread(), name, os.fsdecode(p)))
    if cfg.get("fail"):
        raise OSError(cfg["fail"], os.strerror(cfg["fail"]))      # a fast "Host is down"
    if cfg.get("slow"):
        time.sleep(cfg["slow"])
        return
    while _real["exists"](cfg["gate"]):
        time.sleep(0.02)


def _wrap(name, fn, follow=True):
    def call(p, *a, **k):
        _hit(name, p, follow and k.get("follow_symlinks", True))
        return fn(p, *a, **k)
    return call


class _Entry:
    """a DirEntry whose stat() / is_dir() … count as calls under the prefix"""
    def __init__(self, e):
        self._e = e
        self.name, self.path = e.name, e.path

    def stat(self, *a, **k):
        _hit("entry.stat", self.path, k.get("follow_symlinks", True))
        return self._e.stat(*a, **k)

    def is_dir(self, *a, **k):
        _hit("entry.is_dir", self.path)
        return self._e.is_dir(*a, **k)

    def is_file(self, *a, **k):
        _hit("entry.is_file", self.path)
        return self._e.is_file(*a, **k)

    def is_symlink(self):
        return self._e.is_symlink()       # (d_type of the folder's own listing)

    def inode(self):
        return self._e.inode()

    def __fspath__(self):
        return self.path


class _Scan:
    def __init__(self, it):
        self._it = it

    def __iter__(self):
        return self

    def __next__(self):
        return _Entry(next(self._it))

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self._it.close()

    def close(self):
        self._it.close()


def _scandir(p=".", *a, **k):
    _hit("scandir", p)
    return _Scan(_real["scandir"](p, *a, **k))


def install(c):
    from . import reach, server, views, watch
    cfg.update(c)
    cfg["prefix"] = os.path.normpath(cfg["prefix"])
    _real.update(open=builtins.open, exists=os.path.exists, normpath=os.path.normpath, scandir=os.scandir,
                 lstat=os.lstat, readlink=os.readlink)
    # the prefix is a mount point of a network file system (or an idle automount point)
    reach.EXTRA_TYPES[cfg["prefix"]] = "autofs" if cfg.get("mode") == "autofs" else "cifs"
    reach._auto.update(at=time.monotonic() + 1e9, types={})     # no fstab / unit knows it: network
    views.EXTRA_TOPS.append(cfg["prefix"])                     # a "drive" with a trash folder
    if cfg.get("root"):
        server.EVERYWHERE = cfg["root"]
    for name in ("stat", "listdir", "statvfs", "open", "access", "chmod", "unlink", "rename", "mkdir", "rmdir",
                 "utime", "chown"):
        setattr(os, name, _wrap("os." + name, getattr(os, name)))
    for name in ("lstat", "readlink"):                       # (the last component isn't followed)
        setattr(os, name, _wrap("os." + name, getattr(os, name), follow=False))
    os.scandir = _scandir
    builtins.open = _wrap("open", builtins.open)
    watch._monitor = _wrap("monitor", watch._monitor)
