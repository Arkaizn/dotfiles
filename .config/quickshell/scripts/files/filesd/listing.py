"""Folder listings: one item shape for list / info / watch, sorting, content types.

Local folders go through os.scandir in a worker thread (50 000 entries in
~0.4 s; Gio's enumerator takes ~1.4 s from Python). The sort here must give
the same order as modules/files/lib/FmSort.js, which places live changes into
the sorted list: keep the two in step (tests on both sides use the same names).
"""
import grp
import os
import pwd
import re
import stat

from gi.repository import Gio

from . import reach

SNIFF_MAX = 200           # files without an extension whose first bytes are read, per listing
_by_ext = {}              # extension → content type (the guess by name is ~6 µs; 50 000 add up)
_digits = re.compile(r"([0-9]+)")     # ASCII digits only, like FmSort.js
_users, _groups = {}, {}               # uid / gid → name (the Owner / Group columns)


def user_name(uid):
    n = _users.get(uid)
    if n is None:
        try:
            n = pwd.getpwuid(uid).pw_name
        except KeyError:
            n = str(uid)
        _users[uid] = n
    return n


def group_name(gid):
    n = _groups.get(gid)
    if n is None:
        try:
            n = grp.getgrgid(gid).gr_name
        except KeyError:
            n = str(gid)
        _groups[gid] = n
    return n


def is_hidden(name, hidden_names):
    # like GTK: dot files, backups ("x~") and the names in the folder's .hidden
    return name.startswith(".") or name.endswith("~") or name in hidden_names


def read_hidden(folder):
    try:
        with open(os.path.join(folder, ".hidden"), "rb") as f:
            data = f.read(1 << 20)
    except OSError:
        return frozenset()
    return frozenset(n for n in data.decode("utf-8", "surrogateescape").split("\n") if n)


def _special_type(mode):
    if stat.S_ISDIR(mode):
        return "inode/directory"
    if stat.S_ISFIFO(mode):
        return "inode/fifo"
    if stat.S_ISSOCK(mode):
        return "inode/socket"
    if stat.S_ISBLK(mode):
        return "inode/blockdevice"
    if stat.S_ISCHR(mode):
        return "inode/chardevice"
    return None


def _sniff(path):
    """the first bytes of a regular file (never follows a link, never waits on it)"""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_NOCTTY | os.O_CLOEXEC)
    except OSError:
        return None
    try:
        return os.read(fd, 4096)
    except OSError:
        return None
    finally:
        os.close(fd)


def content_type(name, st, path=None, budget=None):
    """by name (cached per extension); a file without one by its first bytes,
    while `budget` (a one-element list) lasts"""
    t = _special_type(st.st_mode)
    if t:
        return t
    dot = name.rfind(".")
    ext = name[dot:] if dot > 0 else ""
    # .tar.gz and friends are one type: keep the part before too
    if ext and name[:dot].lower().endswith(".tar"):
        ext = name[name[:dot].rfind("."):]
    if ext:
        t = _by_ext.get(ext)
        if t is None:
            t = _by_ext[ext] = Gio.content_type_guess(name, None)[0]
        return t
    if st.st_size == 0:
        return "application/x-zerosize"
    t, uncertain = Gio.content_type_guess(name, None)
    if uncertain and path and budget and budget[0] > 0 and stat.S_ISREG(st.st_mode):
        budget[0] -= 1
        data = _sniff(path)
        if data:
            t = Gio.content_type_guess(name, data)[0]
    return t


# network file systems: every extra call per entry is a round trip there
REMOTE_FS = reach.NET_FS            # (one list: reach.py)
_uid, _gids = os.getuid(), frozenset(os.getgroups()) | {os.getgid()}


def _writable_by_mode(st):
    """whether we may write it, from its mode bits alone (no access() round trip; ACLs aside)"""
    if _uid == 0:
        return True
    if st.st_uid == _uid:
        return bool(st.st_mode & 0o200)
    if st.st_gid in _gids:
        return bool(st.st_mode & 0o020)
    return bool(st.st_mode & 0o002)


def make_item(folder, name, lst, hidden_names=frozenset(), budget=None, remote=False, shares=None):
    """an item from the entry's lstat; links show their target's kind and size.
    remote: no access() probe (the mode bits say it; sniffing is off through budget=None).
    A link into a share (another one than this thread works on) is followed only through
    `shares` (a reach.Budget): one that doesn't answer gives the link itself, `offline`."""
    path = os.path.join(folder, name)
    link = stat.S_ISLNK(lst.st_mode)
    st, broken, target, offline, idle = lst, False, None, False, False
    if link:
        try:
            target = os.readlink(path)
        except OSError:
            target = ""
        root = reach.guard(path)
        if root:
            remote = True                 # (no access() / sniffing over there)
            budget = None
            try:
                st = (shares or reach.Budget(0.3)).call(root, lambda: os.stat(path))
            except reach.Offline as e:
                offline = not e.idle      # (a link to an idle automount point: just a link)
                idle = e.idle
            except OSError:
                broken = True
        else:
            try:
                st = os.stat(path)
            except OSError:
                broken = True
    mode = st.st_mode
    is_dir = stat.S_ISDIR(mode)
    item = {
        "name": name, "dir": is_dir, "size": 0 if is_dir else st.st_size, "mtime": int(st.st_mtime),
        "type": "inode/symlink" if broken or offline or idle else content_type(name, st, path, budget),
        "hidden": is_hidden(name, hidden_names), "link": link, "mode": stat.S_IMODE(mode),
        "owner": user_name(lst.st_uid), "group": group_name(lst.st_gid),
    }
    if stat.S_ISREG(mode) and mode & 0o111:
        item["exec"] = True
    # a badge: you can't change it (a folder: can't add to it)
    if not (_writable_by_mode(st) if remote else os.access(path, os.W_OK)):
        item["ro"] = True
    if link:
        item["target"] = target
        if broken:
            item["broken"] = True
    if offline:
        item["offline"] = True
    return item


def offline_item(folder, name, hidden_names=frozenset()):
    """a share's mount point that didn't answer: a folder, nothing else known"""
    return {"name": name, "dir": True, "size": 0, "mtime": 0, "type": "inode/directory",
            "hidden": is_hidden(name, hidden_names), "link": False, "mode": 0o755, "owner": "", "group": "",
            "offline": True}


def _mount_names(folder, types=None):
    """names in `folder` that are a share's mount point (never stat'ed from here)"""
    if reach.registry is None:
        return frozenset()
    types = types if types is not None else reach.fs_types()
    if types.get(folder) == reach.GVFS_FS:
        return None                       # GVfs' folder: every entry is a server
    cur = reach.current()
    return frozenset(os.path.basename(p) for p in reach.net_mounts(types)
                     if os.path.dirname(p) == folder and p != folder and not (cur and cur.root == p))


def entry_item(folder, e, hidden_names, budget=None, remote=False, mounts=frozenset(), shares=None):
    """a scandir entry as an item, or None (gone); a share's mount point only through `shares`"""
    if mounts is None or e.name in mounts:
        root = os.path.join(folder, e.name)
        try:
            lst = (shares or reach.Budget(0.3)).call(root, lambda: e.stat(follow_symlinks=False))
        except reach.Offline:
            return offline_item(folder, e.name, hidden_names)
        except OSError:
            return None
        return make_item(folder, e.name, lst, hidden_names, None, True, shares)
    try:
        lst = e.stat(follow_symlinks=False)
    except OSError:
        return None               # gone between readdir and stat
    return make_item(folder, e.name, lst, hidden_names, budget, remote, shares)


def item_for(path, shares=None):
    """the item of one path, or None when it's gone. A path on a share this thread doesn't
    work for goes through `shares` (a reach.Budget; default 1 s): {name, offline} when it
    doesn't answer"""
    root = reach.guard(path)
    if root:
        try:
            return (shares or reach.Budget(1.0)).call(root, lambda: _item_for(path))
        except reach.Offline:
            return {"name": os.path.basename(path) or "/", "dir": False, "size": 0, "mtime": 0, "type": "",
                    "hidden": False, "link": False, "mode": 0, "owner": "", "group": "", "offline": True}
    return _item_for(path)


def _item_for(path):
    folder, name = os.path.split(path)
    try:
        lst = os.lstat(path)
    except OSError:
        return None
    return make_item(folder or "/", name or "/", lst, read_hidden(folder) if name else frozenset())


def scan(folder, cancelled, remote=False, progress=None):
    """every entry of a folder as items, unsorted; None when cancelled.
    remote: the cheap path for network file systems (no sniffing, no access()).
    progress(out): called every 100 entries (a slow folder shows while it's read)"""
    hidden_names = read_hidden(folder)
    budget = None if remote else [SNIFF_MAX]
    mounts = _mount_names(folder)
    shares = reach.Budget(0.3)        # mount points and links into shares: 0.3 s for all of them
    out = []
    with os.scandir(folder) as it:
        for i, e in enumerate(it):
            reach.tick()
            if i % 100 == 0:
                if cancelled():
                    return None
                if progress and i:
                    progress(out)
            item = entry_item(folder, e, hidden_names, budget, remote, mounts, shares)
            if item is not None:
                out.append(item)
    return out


def dirs(folder, cancelled, limit):
    """the names of a folder's subfolders (links to folders too), sorted by name,
    for the address bar's completion: (names, more) — `more` when there were over `limit`"""
    out = []
    mounts = _mount_names(folder)
    shares = reach.Budget(0.5)
    with os.scandir(folder) as it:
        for i, e in enumerate(it):
            reach.tick()
            if i % 1000 == 0 and cancelled():
                return None, False
            try:
                if mounts is None or e.name in mounts:
                    pass                    # a share's mount point: a folder (never looked into here)
                elif e.is_symlink() and reach.guard(e.path):
                    # a link into a share: only when it answers in time
                    try:
                        if not shares.call(reach.guard(e.path), e.is_dir):
                            continue
                    except reach.Offline:
                        continue
                elif not e.is_dir():        # follows links: a link to a folder completes too
                    continue
            except OSError:
                continue
            out.append(e.name)
            if len(out) > limit:
                break
    more = len(out) > limit
    out = sorted(out[:limit], key=lambda n: (name_key(n), n))
    return out, more


# ── Sorting (same rules as FmSort.js) ─────────────────────────────────────────

def name_key(name):
    """natural order, case-insensitive: "file2" before "file10" """
    parts = _digits.split(name.lower())
    key = []
    for i, p in enumerate(parts):
        if i % 2:
            d = p.lstrip("0") or "0"
            key.append((len(d), d))         # numbers by value, without int() on huge ones
        else:
            key.append((p,))
    return key


def sort_items(items, by="name", reverse=False, dirs_first=True):
    if by == "size":
        k = lambda r: (r["size"], name_key(r["name"]), r["name"])
    elif by == "mtime":
        k = lambda r: (r["mtime"], name_key(r["name"]), r["name"])
    elif by == "type":
        k = lambda r: (r["type"], name_key(r["name"]), r["name"])
    else:
        k = lambda r: (name_key(r["name"]), r["name"])
    items.sort(key=k, reverse=reverse)
    if dirs_first:
        # stable: folders keep their order among themselves, in front even when reversed
        items.sort(key=lambda r: not r["dir"])
    return items
