"""Search by name, like Nautilus' search bar: the open folder and the folders
below it (breadth first, so near results come first), every word of the query
must match the name — whole, at its start, at a word's start, inside, or
loosely (its letters in order, for typos like "dcmnt") — and the better the
match and the shallower, the higher it ranks. Never follows links to folders.

Hidden names (dot names, "x~", the folder's .hidden) are always matched, but
hidden folders are walked into only when hidden items are wanted. A query with
no word starting with a dot ignores a name's leading dot (".vmware" matches
"vm" like "vmware") and ranks every hidden match (or one inside a hidden
folder) below every other one; a dotted query (".vm") matches names as written
and ranks hidden ones normally. The order is all in `score`, so the file
manager and the launcher sort the same way.

    run(base, query, opts, cancelled, emit)   emit(items) gets batches; returns {count, more, scanned}
    score(name, words)                        0 = no match (tested on its own)
    kind_of(item)                             the filter kind of an item: folder, document, image, …
"""
import collections
import os
import re
import stat
import time

from . import listing, reach

MAX_RESULTS = 2000
# "everywhere" (a search from /): never into these, nor into network / pseudo file systems
SKIP_ROOTS = frozenset(("/proc", "/sys", "/dev", "/run", "/tmp", "/var/tmp", "/lost+found"))
PSEUDO_FS = frozenset(("proc", "sysfs", "devtmpfs", "devpts", "tmpfs", "cgroup", "cgroup2", "securityfs", "debugfs",
                       "tracefs", "pstore", "bpf", "configfs", "fusectl", "mqueue", "hugetlbfs", "autofs", "efivarfs",
                       "binfmt_misc", "overlay", "squashfs", "nsfs"))
BATCH_EVERY = 0.15            # seconds between batches while results come in
_bound = re.compile(r"[\s._\-()\[\]]")

KINDS = ("folder", "document", "image", "audio", "video", "archive", "text", "other")
_DOC = ("application/pdf", "application/vnd.oasis.opendocument", "application/vnd.openxmlformats",
        "application/msword", "application/vnd.ms-", "application/rtf", "application/epub", "text/markdown")
_ARCHIVE = ("zip", "x-7z", "x-rar", "vnd.rar", "x-tar", "compressed-tar", "gzip", "x-xz", "x-bzip", "zstd", "x-iso9660")


def kind_of(item):
    if item["dir"]:
        return "folder"
    t = item.get("type", "")
    if t.startswith("image/"):
        return "image"
    if t.startswith("audio/"):
        return "audio"
    if t.startswith("video/"):
        return "video"
    if t.startswith(_DOC):
        return "document"
    if t.startswith("application/") and any(a in t for a in _ARCHIVE):
        return "archive"
    if t.startswith("text/") or t in ("application/json", "application/xml", "application/x-shellscript"):
        return "text"
    return "other"


def words_of(query):
    return [w for w in query.lower().split() if w]


def _loose(word, name):
    """the word's letters in order in name: a small score, more when they bunch up"""
    i, gaps, last = 0, 0, -1
    for ch in word:
        j = name.find(ch, i)
        if j < 0:
            return 0
        if last >= 0:
            gaps += j - last - 1
        last, i = j, j + 1
    return max(1, 10 - gaps // 2)


def dotted(words):
    """a word of the query starts with a dot: names match as written, hidden ones rank normally"""
    return any(w.startswith(".") for w in words)


def hidden_penalty(words):
    # more than any score span (100 a word at most, depth costs 3 a level, ≤ 64 levels):
    # every hidden match ends up below every other one
    return 100 * len(words) + 200


def score(name, words):
    if not words:
        return 0
    low = name.lower()
    if low.startswith(".") and len(low) > 1 and not dotted(words):
        low = low[1:]       # ".vmware" is matched as "vmware"
    stem = low.rsplit(".", 1)[0] if "." in low[1:] else low
    total = 0
    for w in words:
        if low == w or stem == w:
            s = 100
        elif low.startswith(w):
            s = 80
        else:
            at = low.find(w)
            if at > 0 and _bound.match(low[at - 1]):
                s = 60
            elif at >= 0:
                s = 40
            elif len(w) >= 3:
                s = _loose(w, low)
            else:
                s = 0
        if s == 0:
            return 0
        total += s
    return total


def run(base, query, opts, cancelled, emit):
    """opts: depth, hidden, kinds, since, skip (paths never walked into or stat'ed),
    shares (share mount points below base: walked last, each folder through
    via(root, fn) — which raises reach.Offline when the share doesn't answer; that share
    is dropped and named in the answer's `offline`)"""
    words = words_of(query)
    if not words:
        return {"count": 0, "more": False, "scanned": 0}
    depth_max = opts.get("depth", 64)
    hidden = opts.get("hidden", False)
    kinds = set(opts.get("kinds") or ())
    since = opts.get("since") or 0
    skip = opts.get("skip") or frozenset()
    shares = opts.get("shares") or frozenset()
    via = opts.get("via")
    penalty = 0 if dotted(words) else hidden_penalty(words)
    found, batch, scanned = 0, [], 0
    last = time.monotonic()
    dead = []

    def flush(force=False):
        # what's found goes out on the clock, not only when the next match turns up: the
        # first match at once, then every BATCH_EVERY (a match found early used to wait for
        # the end of the whole search when nothing else matched)
        nonlocal batch, last
        now = time.monotonic()
        if batch and (force or now - last >= BATCH_EVERY):
            emit(batch)
            batch, last = [], now

    def visit(folder, depth, in_hidden, share):
        """one folder: (matches, subfolders to walk, entries seen); None when cancelled"""
        entries = list(os.scandir(folder))
        hidden_names = listing.read_hidden(folder)
        budget = [listing.SNIFF_MAX] if share is None else None
        matches, subs = [], []
        for n, e in enumerate(entries):
            reach.tick()
            if n % 500 == 499 and cancelled():
                return None
            name = e.name
            if e.path in skip:
                continue                    # never into it, never stat'ed (a network mount, /proc …)
            if e.path in shares and share is None:
                h = in_hidden or listing.is_hidden(name, hidden_names)
                if depth < depth_max and (hidden or not h):
                    subs.append((e.path, depth + 1, h, e.path))
                continue                    # a share: later, through its own lane
            is_hidden = in_hidden or listing.is_hidden(name, hidden_names)
            sc = score(name, words)
            if sc == 0 and is_hidden and not hidden:
                continue                    # neither a match nor walked into: no stat
            try:
                lst = e.stat(follow_symlinks=False)
            except OSError:
                continue
            # a hidden folder's own name can match; what's inside only when hidden items are wanted
            if stat.S_ISDIR(lst.st_mode) and depth < depth_max and (hidden or not is_hidden):
                subs.append((e.path, depth + 1, is_hidden, share))
            if sc == 0:
                continue
            item = listing.make_item(folder, name, lst, hidden_names, budget, share is not None)
            if kinds and kind_of(item) not in kinds:
                continue
            if since and item["mtime"] < since:
                continue
            rel = os.path.relpath(folder, base)
            item["loc"] = "" if rel == "." else rel
            item["path"] = e.path
            item["score"] = sc - depth * 3 - (penalty if is_hidden else 0)
            if is_hidden:
                item["hidden"] = True       # inside a hidden folder counts as hidden too
            matches.append(item)
        return matches, subs, len(entries)

    # (folder, depth, inside a hidden folder, the share it's on when walked from outside)
    queue = collections.deque([(base, 0, False, None)])
    later = collections.deque()             # folders on shares: after every local one
    while queue or later:
        folder, depth, in_hidden, share = queue.popleft() if queue else later.popleft()
        if cancelled():
            return None
        if share is not None and share in dead:
            continue
        flush()
        try:
            if share is not None and via is not None:
                got = via(share, lambda: visit(folder, depth, in_hidden, share))
            else:
                got = visit(folder, depth, in_hidden, share)
        except reach.Offline:
            dead.append(share)
            continue
        except OSError:
            continue
        if got is None:
            return None
        matches, subs, seen = got
        scanned += seen
        for sub in subs:
            (later if sub[3] is not None else queue).append(sub)
        for item in matches:
            batch.append(item)
            found += 1
            if found >= MAX_RESULTS:
                emit(batch)
                return {"count": found, "more": True, "scanned": scanned, "offline": [os.path.basename(d) or d for d in dead]}
            flush(found == 1)
    flush(True)
    return {"count": found, "more": False, "scanned": scanned, "offline": [os.path.basename(d) or d for d in dead]}


def everywhere_skip(types, root="/"):
    """what an "everywhere" search never walks into or stats: pseudo and network file
    systems (an idle automount point counts as network: walking in would mount it)"""
    from . import reach as _reach
    return SKIP_ROOTS | {mp for mp, t in types.items()
                         if mp != root and (t in PSEUDO_FS or _reach.is_net(mp, types))}
