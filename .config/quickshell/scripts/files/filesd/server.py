"""The event loop and the ops (protocol: ../filesd.py).

One GLib main loop: stdin through an fd watch, Gio's monitors and async calls
on the loop, blocking work (listings, statvfs) in a small thread pool whose
workers answer directly (proto.send is thread-safe). One slow folder can
never hold up the others or a ping. Every pool request has a cancel flag.

Shares (spec 005, reach.py): no op touches a path on the main loop (only
reach.share_of, which never touches a share). A request whose path is on a
share runs in that share's own lane, never in the pool, so a server that's
gone can't hold up local work; when the share stops answering, every request
open there ends with "offline" and late answers are dropped (Request).
"""
import concurrent.futures
import json
import os
import sys
import shutil
import stat
import subprocess
import threading
import time

import gi
gi.require_version("Gio", "2.0")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gio, GLib, GLibUnix  # noqa: E402

from . import archives, creds, devices, info, kerberos, listing, ops, places, portal, reach, search, views, watch  # noqa: E402
from . import thumbs  # noqa: E402
from .proto import VERSION, Fail, choice_arg, error_reply, from_os, path_arg, send  # noqa: E402

BATCH = 2000                  # items per "batch" line
PARTIAL_AFTER = 0.3           # s: a listing still running then shows what it has …
PARTIAL_EVERY = 0.25          # s: … and what's new this often
MAX_LINE = 4 << 20            # a request longer than this is dropped
SORTS = ("name", "size", "mtime", "type")
DIRS_MAX = 5000               # subfolder names one "dirs" answer holds
# our own variables: apps we start must not inherit them (a Quickshell started from
# a launched terminal would run in "remote" settings mode)
PRIVATE_ENV = ("QS_SETTINGS_REMOTE", "QS_NO_RELOAD_POPUP")
MAX_PATHS = 100000            # paths in one operation
SAVE_MAX = 50 << 20           # bytes a drop from another app may bring
HERE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))     # scripts/files
EVERYWHERE = "/"              # where an "everywhere" search starts (the test double moves it)


class Request:
    """one pool / lane request: its cancel flag and a latch around its replies — after the
    one done / error nothing more goes out (an "offline" answer came first: the call that
    was stuck answers late, into nothing)"""
    def __init__(self, rid, share=None):
        self.rid, self.share = rid, share
        self.flag = threading.Event()
        self.closed = False
        self.lock = threading.Lock()

    def send(self, obj):
        with self.lock:
            if self.closed:
                return False
            if obj.get("type") in ("done", "error"):
                self.closed = True
            send(obj)
        if self.closed and self.share is not None:
            self.share.requests.discard(self)
        return True

    def fail_offline(self):
        s = self.share
        if self.send({"id": self.rid, "type": "error", "code": "offline", "error": "The server isn't answering",
                      "share": s.root, "server": reach.server_name(s.root), "why": s.why}):
            self.flag.set()           # (the work stops at its next look, and does nothing after)


class Server:
    # every op: (method, the argument keys that carry paths). Each op names its path keys,
    # so the dead-share test (tests/files, spec 005) drives every one that takes a path —
    # a new op without an entry here doesn't exist.
    OPS = {
        "ping": ("op_ping", ()), "list": ("op_list", ("path",)), "watch": ("op_watch", ("path",)),
        "unwatch": ("op_unwatch", ()), "info": ("op_info", ("paths",)), "free": ("op_free", ("path",)),
        "places": ("op_places", ()), "launch": ("op_launch", ("path",)), "cancel": ("op_cancel", ()),
        "dirs": ("op_dirs", ("path",)), "recheck": ("op_recheck", ("path",)),
        "copy": ("op_copy", ("sources", "dest")), "relocate": ("op_relocate", ("pairs",)),
        "trash": ("op_trash", ("paths",)), "restore": ("op_restore", ("paths",)), "delete": ("op_delete", ("paths",)),
        "rename": ("op_rename", ("path",)), "mkdir": ("op_mkdir", ("dir",)), "newfile": ("op_newfile", ("dir", "template")),
        "templates": ("op_templates", ()), "answer": ("op_answer", ()), "pause": ("op_pause", ()),
        "clipSet": ("op_clip_set", ("paths",)), "clipGet": ("op_clip_get", ()),
        "run": ("op_run", ("path",)), "desktop": ("op_desktop", ("path",)), "trust": ("op_trust", ("path",)),
        "launchDesktop": ("op_launch_desktop", ("path",)), "save": ("op_save", ("dir",)), "openUri": ("op_open_uri", ()),
        "search": ("op_search", ("path",)), "thumb": ("op_thumb", ("path",)), "preview": ("op_preview", ("path",)),
        "props": ("op_props", ("path",)), "du": ("op_du", ("paths",)), "counts": ("op_counts", ("dir",)),
        "apps": ("op_apps", ()), "launchWith": ("op_launch_with", ("paths",)), "setDefault": ("op_set_default", ()),
        "chmod": ("op_chmod", ("path",)), "chown": ("op_chown", ("path",)),
        "mount": ("op_mount", ()), "unmount": ("op_unmount", ()), "connect": ("op_connect", ()), "network": ("op_network", ()),
        "mountImage": ("op_mount_image", ("path",)), "compress": ("op_compress", ("paths", "dest")),
        "extract": ("op_extract", ("path", "dest")),
        "trashList": ("op_trash_list", ()), "trashRestore": ("op_trash_restore", ("items",)),
        "trashDelete": ("op_trash_delete", ("items",)), "trashEmpty": ("op_trash_empty", ()),
        "recent": ("op_recent", ()), "addRecent": ("op_add_recent", ("path",)),
        "scripts": ("op_scripts", ()), "runScript": ("op_run_script", ("script", "paths", "cwd")),
        "bookmark": ("op_bookmark", ("path",)), "fileManager1": ("op_fm1", ()), "logins": ("op_logins", ()),
        "fileChooser": ("op_chooser", ()), "chooserAck": ("op_chooser_ack", ()), "chooserDone": ("op_chooser_done", ("paths",)),
    }

    def __init__(self):
        self.loop = GLib.MainLoop()
        self.pool = concurrent.futures.ThreadPoolExecutor(max_workers=4, thread_name_prefix="filesd")
        # thumbnails wait in their own (a folder of photos must not hold up listings)
        self.thumb_pool = concurrent.futures.ThreadPoolExecutor(max_workers=3, thread_name_prefix="filesd-thumb")
        self.cancels = {}         # request id → threading.Event
        self.jobs = {}            # request id → ops.Job (copy, trash, delete …: threads of their own)
        self.clip = None          # the fmclip.py owning the clipboard, if it's ours
        self.mount_asks = {}      # request id → devices.Asker (a mount / connect waiting for an answer)
        self.fm1 = 0              # bus name id while we own org.freedesktop.FileManager1
        self.watches = {}         # watch id → watch.Watch
        self.next_watch = 1
        self.buf = b""
        self.volumes = Gio.VolumeMonitor.get()
        self.place_watcher = places.Watcher(self.volumes)
        self.reach = reach.registry = reach.Registry(lambda share: self.place_watcher.poke())
        self.requests = {}        # request id → Request (pool / lane requests still open)
        self.ops = {name: getattr(self, method) for name, (method, _keys) in self.OPS.items()}
        GLib.timeout_add(1000, self._stalls)
        self.chooser = portal.Chooser(os.path.join(HERE, "files.sh"))

    # ── Plumbing ──────────────────────────────────────────────────────────────

    def run(self):
        for k in PRIVATE_ENV:
            os.environ.pop(k, None)
        GLibUnix.fd_add_full(GLib.PRIORITY_DEFAULT, 0, GLib.IOCondition.IN | GLib.IOCondition.HUP | GLib.IOCondition.ERR, self.on_stdin)
        send({"event": "ready", "pid": os.getpid(), "version": VERSION})
        self.loop.run()
        for w in self.watches.values():
            w.close()
        for job in list(self.jobs.values()):
            job.cancel()
        self.pool.shutdown(wait=False, cancel_futures=True)
        self.thumb_pool.shutdown(wait=False, cancel_futures=True)

    def on_stdin(self, fd, cond, *_):
        try:
            data = os.read(fd, 65536)
        except OSError:
            data = b""
        if not data:              # the file manager went away
            self.loop.quit()
            return False
        self.buf += data
        while b"\n" in self.buf:
            line, self.buf = self.buf.split(b"\n", 1)
            if line.strip():
                self.handle(line)
        if len(self.buf) > MAX_LINE:
            self.buf = b""
            send({"id": None, "type": "error", "error": "request too long", "code": "invalid"})
        return True

    def handle(self, line):
        rid = None
        try:
            try:
                req = json.loads(line)
            except ValueError:
                raise Fail("not JSON", "invalid")
            if not isinstance(req, dict):
                raise Fail("a request is an object", "invalid")
            rid = req.get("id")
            if not isinstance(rid, int):
                raise Fail("a request needs an integer id", "invalid")
            args = req.get("args") or {}
            if not isinstance(args, dict):
                raise Fail("args must be an object", "invalid")
            op = self.ops.get(req.get("op"))
            if op is None:
                raise Fail("unknown op", "invalid")
            op(rid, args)
        except Exception as e:  # noqa: BLE001  (one bad request must not end the backend)
            send(error_reply(rid, e))

    def share_for(self, paths):
        """the first share among these paths (reach.Share), or None: all local"""
        types = places.fs_types()
        for p in list(paths)[:50]:
            if isinstance(p, str):
                sh = self.reach.for_path(p, types)
                if sh is not None:
                    return sh
        return None

    def in_pool(self, rid, work, touched=None, paths=(), thumbs=False):
        """run work(cancelled) in a worker; its return value is the "done" reply.
        touched(res | None) → the paths it changed (see touch).
        paths: what it works on — one on a share: that share's lane (thumbs: its thumbnail
        lane) instead of the pool; a share already offline is probed first"""
        share = self.share_for(paths) if paths else None
        req = Request(rid, share)
        flag = req.flag
        self.cancels[rid] = flag
        self.requests[rid] = req

        def job():
            res = None
            try:
                if flag.is_set():
                    raise Fail("cancelled", "cancelled")
                res = work(flag.is_set)
                if flag.is_set():
                    raise Fail("cancelled", "cancelled")
                self._touched(touched, res)
                req.send({"id": rid, **(res or {}), "type": "done"})        # last: a result can't replace it
            except Exception as e:  # noqa: BLE001
                self._touched(touched, None)
                reply = error_reply(rid, e)
                if share is not None and reply.get("code") == "offline":
                    reply.setdefault("share", share.root)
                    reply.setdefault("server", reach.server_name(share.root))
                    why = reply.get("why", "")
                    GLib.idle_add(lambda: self.reach.set_state(share, "offline", why) and False)
                req.send(reply)
            finally:
                self.cancels.pop(rid, None)
                self.requests.pop(rid, None)
        if share is None:
            (self.thumb_pool if thumbs else self.pool).submit(job)
            return
        share.requests.add(req)

        def go(ok=True):
            if not ok:
                req.fail_offline()
                self.cancels.pop(rid, None)
                self.requests.pop(rid, None)
            elif not req.closed:
                share.submit(job, thumbs)
        if share.state == "offline":
            share.probe(go)               # (Try again: a real look, not a wait behind stuck calls)
        else:
            go()

    def out(self, rid, obj):
        """a line of an open pool / lane request (through its latch)"""
        req = self.requests.get(rid)
        return req.send(obj) if req is not None else (send(obj) or True)

    def _touched(self, touched, res):
        if touched is None:
            return
        try:
            self.touch(touched(res))
        except Exception:  # noqa: BLE001  (only a refresh hint)
            pass

    def touch(self, paths):
        """an operation changed these paths: the open folders they are in look at them now.
        Local folders hear it from their monitor anyway; servers through GVfs and network
        drives don't (a deleted file stayed in the view until F5). Any thread."""
        by = {}
        for p in paths or ():
            if isinstance(p, str) and p.startswith("/") and p != "/":
                p = p.rstrip("/")
                by.setdefault(os.path.dirname(p), set()).add(os.path.basename(p))
        if not by:
            return

        def go():
            for w in list(self.watches.values()):
                names = by.get(w.folder)
                if names:
                    w.poke(names)
            return False
        GLib.idle_add(go)

    def in_thread(self, rid, work, touched=None, paths=()):
        """a long operation: a thread of its own, an ops.Job for progress / pause / answers.
        touched(res | None) → the paths it changed (also when it failed half way).
        paths: on a share, the job says "stalled" when nothing moves for reach.LIMIT s"""
        job = ops.Job(rid)
        sh = self.share_for(paths) if paths else None
        job.shares = (sh,) if sh is not None else ()
        self.jobs[rid] = job

        def run():
            try:
                res = work(job) or {}
                self._touched(touched, res)
                job.out({"id": rid, **res, "type": "done"})
            except Exception as e:  # noqa: BLE001
                self._touched(touched, None)
                job.out(error_reply(rid, e))
            finally:
                self.jobs.pop(rid, None)
        threading.Thread(target=run, name="filesd-job", daemon=True).start()

    def _stalls(self):
        """(every second) a job on a share that sent nothing for reach.LIMIT s: "stalled"
        (paused jobs and open questions aside); its next progress line ends that"""
        now = time.monotonic()
        for job in list(self.jobs.values()):
            if job.shares and not job.closed and not job.stalled and not job.waiting and job.running.is_set() \
                    and now - job.last > reach.LIMIT:
                job.stalled = True
                job.out(job.snapshot(stalled=True))
                job.stalled = True        # (out() keeps it: this line is the stalled one)
        return True

    def fs_of(self, path):
        """the file system type holding `path`; an idle automount point known to be local
        (fstab / mount unit) by that type — "autofs" means one on the network"""
        types = places.fs_types()
        t = places.fs_type(path, types)
        if t == "autofs":
            p = path
            while p not in types and p != "/":
                p = os.path.dirname(p)
            local = reach._automount_types().get(p, "")
            if local in reach.LOCAL_TYPES:
                return local
        return t

    # ── Ops ───────────────────────────────────────────────────────────────────

    def op_ping(self, rid, args):
        send({"id": rid, "type": "done", "pong": True, "t": time.time()})

    def op_list(self, rid, args):
        path = path_arg(args)
        by = choice_arg(args, "sort", SORTS, "name")
        show_hidden = args.get("hidden") is True
        reverse = args.get("reverse") is True
        dirs_first = args.get("dirsFirst") is not False

        share = self.share_for([path])

        def work(cancelled):
            fs = self.fs_of(path)
            # a folder that takes a while (big, or over the network) shows while it's read:
            # after PARTIAL_AFTER, what's new goes out every PARTIAL_EVERY ("partial": unsorted);
            # the sorted whole follows ("reset" on its first batch) and replaces it
            t0 = time.monotonic()
            sent = [0, t0]

            def progress(out):
                now = time.monotonic()
                if now - t0 < PARTIAL_AFTER or now - sent[1] < PARTIAL_EVERY:
                    return
                new = [r for r in out[sent[0]:] if show_hidden or not r["hidden"]]
                sent[0], sent[1] = len(out), now
                if new:
                    self.out(rid, {"id": rid, "type": "batch", "partial": True, "items": new})
            items = listing.scan(path, cancelled, share is not None or fs in listing.REMOTE_FS, progress)
            if items is None:
                raise Fail("cancelled", "cancelled")
            hidden = sum(1 for r in items if r["hidden"])
            if not show_hidden:
                items = [r for r in items if not r["hidden"]]
            listing.sort_items(items, by, reverse, dirs_first)
            streamed = sent[0] > 0
            for i in range(0, len(items), BATCH):
                if cancelled():
                    raise Fail("cancelled", "cancelled")
                b = {"id": rid, "type": "batch", "items": items[i:i + BATCH]}
                if streamed and i == 0:
                    b["reset"] = True
                self.out(rid, b)
            if streamed and not items:
                self.out(rid, {"id": rid, "type": "batch", "reset": True, "items": []})
            # (a server's mode bits say little — ACLs decide there: writing is tried, and the
            # server's own answer shown, instead of refusing up front)
            return {"count": len(items), "hiddenCount": hidden, "path": path,
                    "canWrite": share is not None or fs in listing.REMOTE_FS or os.access(path, os.W_OK), "fs": fs}
        self.in_pool(rid, work, paths=[path])

    def op_dirs(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            names, more = listing.dirs(path, cancelled, DIRS_MAX)
            if names is None:
                raise Fail("cancelled", "cancelled")
            return {"path": path, "names": names, "more": more}
        self.in_pool(rid, work, paths=[path])

    def op_watch(self, rid, args):
        path = path_arg(args)
        share = self.share_for([path])
        if share is None:
            # local: here and now (before the listing: nothing that changes meanwhile is lost)
            if not os.path.isdir(path):
                raise Fail("This isn't a folder", "notdir")
            wid = self._add_watch(path, watch.NO_MONITOR, None)
            send({"id": rid, "type": "done", "watch": wid})
            return

        # on a share: looking and making the monitor can block — in its lane; the watch is
        # registered on the loop (a polled one: our own operations also tell it — touch())
        def work(cancelled):
            if not os.path.isdir(path):
                raise Fail("This isn't a folder", "notdir")
            mon = watch._monitor(path)
            box, ready = {}, threading.Event()

            def add():
                if cancelled():
                    if mon is not None:
                        mon.cancel()
                    box["w"] = None
                else:
                    box["w"] = self._add_watch(path, mon, share)
                ready.set()
                return False
            GLib.idle_add(add)
            ready.wait()
            if box["w"] is None:
                raise Fail("cancelled", "cancelled")
            return {"watch": box["w"]}
        self.in_pool(rid, work, paths=[path])

    def _add_watch(self, path, monitor, share):
        wid = self.next_watch
        self.next_watch += 1
        remote = share is not None or self.fs_of(path) in listing.REMOTE_FS
        self.watches[wid] = watch.Watch(wid, path, lambda w: self.watches.pop(w, None), remote, self.pool,
                                        monitor=monitor, share=share)
        return wid

    def op_unwatch(self, rid, args):
        w = self.watches.pop(args.get("watch"), None)
        if w:
            w.close()
        send({"id": rid, "type": "done", "found": w is not None})

    def op_info(self, rid, args):
        paths = args.get("paths")
        if not isinstance(paths, list) or len(paths) > 1000:
            raise Fail("paths: a list of up to 1000 paths", "invalid")
        checked = [path_arg({"path": p}) for p in paths]

        def work(cancelled):
            # (Starred: one on a share that doesn't answer comes back {name, offline}, 1 s for all)
            shares = reach.Budget(1.0)
            return {"items": [listing.item_for(p, shares) for p in checked]}
        self.in_pool(rid, work)

    def op_free(self, rid, args):
        path = path_arg(args)
        types = places.fs_types()
        if reach.share_of(path, types) or not places.local_fs(path, types):
            raise Fail("free space isn't checked on network drives", "unsupported")
        self.in_pool(rid, lambda cancelled: places.space(path))

    def op_places(self, rid, args):
        result = places.collect(self.volumes)
        result["volumes"] = devices.volumes(self.volumes)
        types = places.fs_types()
        # a place on a share: whether it answers (checked in the background, never waited for);
        # an idle automount point stays a plain place (looking would mount it)
        for p in result["bookmarks"] + result["mounts"] + result["xdg"]:
            path = p.get("path")
            if not path:
                continue
            share = self.reach.for_path(path, types)
            if share is None:
                continue
            if share.kind == "automount" and share.state in ("unknown", "checking"):
                p["automount"] = True
                continue
            if share.state == "unknown":
                share.state = "checking"
                share.probe(path=path)
            p["reach"] = share.state
            p["share"] = share.root
            p["server"] = reach.server_name(share.root)
            if share.why:
                p["why"] = share.why
            if "missing" in p:
                p["missing"] = share.exists.get(path) is False
        self.in_pool(rid, lambda cancelled: places.add_space(result))

    def op_recheck(self, rid, args):
        """Try again / a click on a share's place: one look at it now (at most one at a time
        per share), answered when it answers or after reach.LIMIT s"""
        path = path_arg(args)
        share = self.share_for([path])
        if share is None:
            send({"id": rid, "type": "done", "state": "ok"})
            return

        def answer(ok):
            send({"id": rid, "type": "done", "state": "ok" if ok else "offline", "share": share.root})
        share.probe(answer, path)

    def op_launch(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            if os.path.isdir(path):
                raise Fail("folders are opened in the file manager", "invalid")
            if not os.path.lexists(path):
                raise Fail("This doesn't exist (any more)", "missing")
            # the app that will open it: its window names, so the UI can bring that window up
            mime = (listing.item_for(path) or {}).get("type") or ""
            keys = info.app_keys(Gio.AppInfo.get_default_for_type(mime, False)) if mime else []
            if cancelled():
                raise Fail("cancelled", "cancelled")      # (told "offline" meanwhile: open nothing)
            ctx = Gio.AppLaunchContext()
            for k in PRIVATE_ENV:
                ctx.unsetenv(k)
            # the default app for its type: a script opens in the editor, nothing is run
            try:
                Gio.AppInfo.launch_default_for_uri(Gio.File.new_for_path(path).get_uri(), ctx)
            except GLib.Error as e:
                raise Fail(e.message.split("\n")[0] or "No app opens this kind of file", "unsupported")
            return {"app": keys}
        self.in_pool(rid, work, paths=[path])

    def op_cancel(self, rid, args):
        flag = self.cancels.get(args.get("target"))
        if flag:
            flag.set()
        job = self.jobs.get(args.get("target"))
        if job:
            job.cancel()
            if job.stalled:
                # stuck in a call to a share that doesn't answer: over for the UI now; the
                # thread finishes in the background, its lines go nowhere
                job.out({"id": job.rid, "type": "error", "code": "cancelled", "error": "cancelled"})
        asker = self.mount_asks.get(args.get("target"))
        if asker:
            asker.give({"action": "cancel"})
        send({"id": rid, "type": "done", "found": flag is not None or job is not None or asker is not None})

    # ── Operations (protocol: ops.py) ─────────────────────────────────────────

    @staticmethod
    def paths_arg(args, key="paths"):
        ps = args.get(key)
        if not isinstance(ps, list) or not ps or len(ps) > MAX_PATHS:
            raise Fail(key + ": a list of 1 to %d paths" % MAX_PATHS, "invalid")
        return [path_arg({"path": p}) for p in ps]

    def op_copy(self, rid, args):
        sources = self.paths_arg(args, "sources")
        dest = path_arg(args, "dest")
        asked = choice_arg(args, "mode", ("copy", "move", "link", "auto"), "copy")

        pairs = []

        def work(job):
            mode = asked
            if mode == "auto":
                # a drag without keys, like Nautilus: a move on the same drive, else a copy
                # (looked at here, not on the loop: a source may be on a share)
                mode = "move" if all(ops.same_dev(s, dest) for s in sources) else "copy"
            pairs.extend(ops.plan(sources, dest, mode))
            res = ops.run_transfer(job, pairs, mode)
            res["mode"] = mode
            return res
        self.in_thread(rid, work, lambda res: sources + [d for _, d in pairs] + [m["dst"] for m in (res or {}).get("made", [])],
                       paths=[dest] + sources)

    def op_save(self, rid, args):
        """something dropped from another app that isn't a file (a browser's image,
        text, a link): a new file, never over an existing one"""
        folder = path_arg(args, "dir")
        name = args.get("name")
        text, b64 = args.get("text"), args.get("base64")

        def work(cancelled):
            import base64
            if isinstance(b64, str):
                if len(b64) > SAVE_MAX * 4 // 3 + 8:
                    raise Fail("That's too big to drop here", "invalid")
                try:
                    data = base64.b64decode(b64, validate=True)
                except ValueError:
                    raise Fail("The dropped data isn't readable", "invalid")
            elif isinstance(text, str):
                data = text.encode("utf-8", "surrogateescape")
            else:
                raise Fail("nothing to save", "invalid")
            if len(data) > SAVE_MAX:
                raise Fail("That's too big to drop here", "invalid")
            n = name if isinstance(name, str) and not ops.name_error(name) else "Saved from web"
            if cancelled():
                raise Fail("cancelled", "cancelled")
            if os.path.lexists(os.path.join(folder, n)):
                n = ops.free_name(folder, n)
            res = ops.newfile(folder, n, None, self.fs_of(folder))
            with open(res["path"], "wb") as f:
                f.write(data)
            return res
        self.in_pool(rid, work, lambda res: [res["path"]] if res else [], paths=[folder])

    def op_open_uri(self, rid, args):
        u = args.get("uri")
        if not isinstance(u, str) or not u.split(":", 1)[0].lower() in ("http", "https", "mailto") or len(u) > 8192:
            raise Fail("Only web and mail links open from here", "invalid")
        ctx = Gio.AppLaunchContext()
        for k in PRIVATE_ENV:
            ctx.unsetenv(k)
        try:
            Gio.AppInfo.launch_default_for_uri(u, ctx)
        except GLib.Error as e:
            raise Fail(e.message.split("\n")[0], "unsupported")
        send({"id": rid, "type": "done"})

    def op_relocate(self, rid, args):
        pairs = args.get("pairs")
        if not isinstance(pairs, list) or not pairs or len(pairs) > MAX_PATHS:
            raise Fail("pairs: a list of {from, to}", "invalid")
        checked = [(path_arg(p, "from"), path_arg(p, "to")) for p in pairs if isinstance(p, dict)]
        self.in_thread(rid, lambda job: ops.run_transfer(job, checked, "move", explicit=True),
                       lambda res: [p for pair in checked for p in pair], paths=[p for pair in checked[:25] for p in pair])

    def op_trash(self, rid, args):
        paths = self.paths_arg(args)
        self.in_thread(rid, lambda job: ops.run_trash(job, paths, Gio), lambda res: paths, paths=paths)

    def op_restore(self, rid, args):
        paths = self.paths_arg(args)
        self.in_thread(rid, lambda job: ops.run_restore(job, paths), lambda res: paths + (res or {}).get("restored", []), paths=paths)

    def op_delete(self, rid, args):
        paths = self.paths_arg(args)
        if "/" in paths or os.path.expanduser("~") in paths:
            raise Fail("That can't be deleted from here", "invalid")
        self.in_thread(rid, lambda job: ops.run_delete(job, paths), lambda res: paths, paths=paths)

    def op_rename(self, rid, args):
        path = path_arg(args)
        name = args.get("name")
        self.in_pool(rid, lambda c: self._unless(c) or ops.rename(path, name, self.fs_of(os.path.dirname(path))),
                     lambda res: [path, res["path"]] if res else [path], paths=[path])

    def op_mkdir(self, rid, args):
        folder = path_arg(args, "dir")
        name = args.get("name")
        self.in_pool(rid, lambda c: self._unless(c) or ops.mkdir(folder, name, self.fs_of(folder)),
                     lambda res: [res["path"]] if res else [], paths=[folder])

    def op_newfile(self, rid, args):
        folder = path_arg(args, "dir")
        name = args.get("name")
        template = path_arg(args, "template") if args.get("template") else None
        self.in_pool(rid, lambda c: self._unless(c) or ops.newfile(folder, name, template, self.fs_of(folder)),
                     lambda res: [res["path"]] if res else [], paths=[folder] + ([template] if template else []))

    @staticmethod
    def _unless(cancelled):
        """before a side effect: a request already answered ("offline") does nothing"""
        if cancelled():
            raise Fail("cancelled", "cancelled")
        return None

    def op_templates(self, rid, args):
        self.in_pool(rid, lambda c: ops.templates(GLib))

    def op_answer(self, rid, args):
        target = args.get("target")
        job, asker = self.jobs.get(target), self.mount_asks.get(target)
        a = {"action": choice_arg(args, "action", ("replace", "skip", "rename", "merge", "retry", "delete", "ok", "cancel"), "cancel"),
             "all": args.get("all") is True}
        for k in ("name", "user", "domain", "password"):
            if isinstance(args.get(k), str) and len(args[k]) <= 4096:
                a[k] = args[k]
        for k in ("anonymous", "remember"):
            a[k] = args.get(k) is True
        if isinstance(args.get("choice"), int):
            a["choice"] = args["choice"]
        if job:
            job.give(a)
        if asker:
            cred = args.get("cred")
            if isinstance(cred, str) and a["action"] == "ok":
                # a saved login picked in the password dialog: its password is read here
                self._login(cred, a["remember"])(asker)
            else:
                asker.give(a)
        send({"id": rid, "type": "done", "found": job is not None or asker is not None})

    def op_pause(self, rid, args):
        job = self.jobs.get(args.get("target"))
        if job:
            job.pause(args.get("paused") is not False)
        send({"id": rid, "type": "done", "found": job is not None})

    # ── Knowing: search, thumbnails, preview, properties, apps ────────────────

    def op_search(self, rid, args):
        path = path_arg(args)
        query = args.get("query")
        if not isinstance(query, str) or len(query) > 500:
            raise Fail("query: text", "invalid")
        depth = args.get("depth", 64)
        opts = {"depth": depth if isinstance(depth, int) and 0 <= depth <= 64 else 64,
                "hidden": args.get("hidden") is True,
                "kinds": [k for k in (args.get("kinds") or []) if k in search.KINDS],
                "since": args.get("since") if isinstance(args.get("since"), (int, float)) else 0}

        types = places.fs_types()
        if args.get("everywhere") is True:
            # from /: the whole computer, without pseudo / network file systems (/proc, mounted servers,
            # idle automount points …)
            path = EVERYWHERE
            opts["skip"] = search.everywhere_skip(types, path)
        else:
            # shares below the folder: searched last, each folder there through the share's own
            # lane; one that stops answering is dropped and named in the answer ("offline")
            own = reach.share_of(path, types)
            base = path.rstrip("/") + "/"
            opts["shares"] = frozenset(m for m in reach.net_mounts(types) if m.startswith(base) and m != own)
            opts["via"] = lambda root, fn: reach.call(root, fn, reach.LIMIT)

        def work(cancelled):
            res = search.run(path, query, opts, cancelled, lambda items: self.out(rid, {"id": rid, "type": "batch", "items": items}))
            if res is None:
                raise Fail("cancelled", "cancelled")
            return res
        self.in_pool(rid, work, paths=[path])

    def op_thumb(self, rid, args):
        path = path_arg(args)
        mime = args.get("type") if isinstance(args.get("type"), str) else ""
        mtime = args.get("mtime") if isinstance(args.get("mtime"), (int, float)) else 0
        large = args.get("large") is True
        # (its own pool — a folder of photos must not hold up listings; on a share, that
        # share's thumbnail lane: a dead server holds up neither)
        self.in_pool(rid, lambda c: {"thumb": (None if c() else thumbs.thumbnail(path, mime, int(mtime), large)) or ""},
                     paths=[path], thumbs=True)

    def op_preview(self, rid, args):
        path = path_arg(args)
        mime = args.get("type") if isinstance(args.get("type"), str) else ""
        self.in_pool(rid, lambda c: info.preview(path, mime or listing.item_for(path)["type"], Gio), paths=[path], thumbs=True)

    def op_props(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            from gi.repository import GdkPixbuf
            res = info.props(path, listing.item_for(path), GdkPixbuf)
            # free space: local drives only (statvfs on a share that stops answering hangs)
            if share is None and places.local_fs(path, places.fs_types()) and (os.path.isdir(path) or not res.get("dir")):
                try:
                    res.update(places.space(path if os.path.isdir(path) else os.path.dirname(path)))
                except OSError:
                    pass
            return res
        share = self.share_for([path])
        self.in_pool(rid, work, paths=[path])

    def op_du(self, rid, args):
        paths = self.paths_arg(args)
        self.in_thread(rid, lambda job: info.du(job, paths), paths=paths)

    def op_counts(self, rid, args):
        folder = path_arg(args, "dir")
        names = args.get("names")
        if not isinstance(names, list) or len(names) > 5000 or not all(isinstance(n, str) and "/" not in n for n in names):
            raise Fail("names: up to 5000 names", "invalid")
        hidden = args.get("hidden") is True
        self.in_pool(rid, lambda c: info.counts(folder, names, hidden, c), paths=[folder])

    def op_apps(self, rid, args):
        if args.get("all") is True:
            send({"id": rid, **info.all_apps(Gio), "type": "done"})
            return
        mime = args.get("type")
        if not isinstance(mime, str) or not mime or len(mime) > 200:
            raise Fail("type: a content type", "invalid")
        send({"id": rid, "type": "done", **info.apps_for(mime, Gio)})

    def op_launch_with(self, rid, args):
        paths = self.paths_arg(args)
        app = args.get("app")
        if not isinstance(app, str) or not app.endswith(".desktop") or "/" in app:
            raise Fail("app: a .desktop id", "invalid")
        def work(cancelled):
            self._unless(cancelled)
            ctx = Gio.AppLaunchContext()
            for k in PRIVATE_ENV:
                ctx.unsetenv(k)
            try:
                return {"app": info.launch_with(paths, app, Gio, ctx)}
            except GLib.Error as e:
                raise Fail(e.message.split("\n")[0], "unsupported")
        self.in_pool(rid, work, paths=paths)

    def op_set_default(self, rid, args):
        mime, app = args.get("type"), args.get("app")
        if not isinstance(mime, str) or not mime or "/" not in mime or not isinstance(app, str) or not app.endswith(".desktop") or "/" in app:
            raise Fail("type and app", "invalid")
        try:
            send({"id": rid, "type": "done", **info.set_default(mime, app, Gio)})
        except GLib.Error as e:
            raise Fail(e.message.split("\n")[0], "unsupported")

    def op_chmod(self, rid, args):
        path = path_arg(args)
        mode = args.get("mode")
        if not isinstance(mode, int) or not 0 <= mode <= 0o7777:
            raise Fail("mode: 0…0o7777", "invalid")
        self.in_pool(rid, lambda c: self._unless(c) or info.chmod(path, mode), paths=[path])

    def op_chown(self, rid, args):
        path = path_arg(args)
        owner, group = args.get("owner"), args.get("group")
        rec = args.get("recursive") is True
        self.in_thread(rid, lambda job: info.chown(path, owner, group, rec), paths=[path])

    # ── Reaching: drives, servers, network, archives, views ───────────────────

    def _finish(self, rid):
        def done(res, err=None):
            send(error_reply(rid, err) if err else {"id": rid, **(res or {}), "type": "done"})
        return done

    def op_mount(self, rid, args):
        vid = args.get("volume")
        if not isinstance(vid, str) or not vid:
            raise Fail("volume: an id from places", "invalid")
        devices.mount_volume(self.volumes, vid, rid, self.mount_asks, self._finish(rid))

    def op_unmount(self, rid, args):
        uri = args.get("uri")
        if not isinstance(uri, str) or not uri:
            raise Fail("uri: a mount's", "invalid")
        devices.unmount(self.volumes, uri, args.get("eject") is True, rid, self.mount_asks, self._finish(rid))

    def op_connect(self, rid, args):
        uri = args.get("uri")
        if not isinstance(uri, str):
            raise Fail("uri: a server address", "invalid")
        if args.get("smartcard") is True:
            self._connect_card(rid, uri.strip(), args.get("user"), args.get("realm"))
            return
        cred = args.get("cred")
        login = self._login(cred, args.get("remember") is True) if isinstance(cred, str) else None
        devices.connect(uri.strip(), rid, self.mount_asks, self._finish(rid), login)

    def _connect_card(self, rid, uri, user, realm):
        """a domain share signed in to with a smartcard (kerberos.py): a valid ticket of that user
        is used as it is; else the PIN is asked for (an "ask" of kind password with pin: true),
        kinit gets the ticket, and GVfs mounts with it. The server asking for a password after
        that means it didn't take the ticket: said so, never answered with anything"""
        kerberos.check_uri(uri)
        want = kerberos.principal_of(user if isinstance(user, str) else "", realm if isinstance(realm, str) else "")
        finish = self._finish(rid)
        server = self

        class CardAsk:
            """what `answer` / `cancel` reach while the PIN is asked for or kinit runs"""
            over = False
            busy = False

            def give(self, a):
                if self.over:
                    return
                if a.get("action") != "ok":
                    self.over = True
                    if not self.busy:
                        server.mount_asks.pop(rid, None)
                        finish(None, Fail("cancelled", "cancelled"))
                    return
                if self.busy:
                    return
                pin = a.get("password")
                if not isinstance(pin, str) or pin == "":
                    ask("Type the card's PIN.")
                    return
                self.busy = True

                def work():
                    err = None
                    try:
                        kerberos.kinit(want, pin)
                    except Fail as e:
                        err = e
                    except Exception:  # noqa: BLE001
                        err = Fail("The smartcard sign-in didn't work", "io")
                    GLib.idle_add(lambda: after(err) and False)
                server.pool.submit(work)

        card = CardAsk()

        def after(err):
            card.busy = False
            if card.over:
                self.mount_asks.pop(rid, None)
                finish(None, Fail("cancelled", "cancelled"))
            elif err is None:
                mount()
            elif err.code == "pin":
                ask(str(err))             # typed again by the user, never tried again by itself
            else:
                card.over = True
                self.mount_asks.pop(rid, None)
                finish(None, err)

        def ask(why=""):
            self.mount_asks[rid] = card
            send({"id": rid, "type": "ask", "kind": "password", "pin": True, "user": want, "domain": "",
                  "message": (why + "\n" if why else "") + "The smartcard's PIN for " + want
                             + ". It goes to the card only and isn't saved.",
                  "needUser": False, "needDomain": False, "needPassword": True, "anonymous": False, "canSave": False})

        def mount():
            card.over = True
            self.mount_asks.pop(rid, None)
            refused = [False]

            def refuse(asker):
                refused[0] = True
                asker.give({"action": "cancel"})

            def done(res, err=None):
                if err is not None and refused[0]:
                    err = Fail("The server didn't take the smartcard's Kerberos ticket and asked for a password instead. "
                               "Is it the server's full name (as the domain knows it), is it in the domain, and can it be reached?", "denied")
                finish(res, err)
            try:
                devices.connect(uri, rid, self.mount_asks, done, refuse)
            except Fail as e:
                finish(None, e)

        def look():
            have = ""
            try:
                have = kerberos.ticket()
            except Exception:  # noqa: BLE001
                pass
            ok = kerberos.covers(have, want)
            GLib.idle_add(lambda: (mount() if ok else ask()) and False)
        self.pool.submit(look)

    def _login(self, cred, remember):
        """answers a mount's password question with a saved login (keyring item `cred`): read in
        the pool (the keyring may prompt to unlock), given on the loop; on a failure the UI asks"""
        def answer(asker):
            def work():
                try:
                    user, domain, password = creds.secret_of(cred)
                except Exception as e:  # noqa: BLE001
                    why = str(e) if isinstance(e, Fail) else "The saved login couldn't be read"
                    GLib.idle_add(lambda: asker.ask_again(why) and False)
                    return
                a = {"action": "ok", "user": user, "domain": domain, "password": password, "remember": remember}
                GLib.idle_add(lambda: asker.give(a) and False)
            self.pool.submit(work)
        return answer

    def op_logins(self, rid, args):
        self.in_pool(rid, lambda c: {"logins": creds.logins()})

    # ── Other apps' Open / Save dialogs (portal.py) ───────────────────────────

    def op_chooser(self, rid, args):
        send({"id": rid, "type": "done", **self.chooser.set(args.get("on") is True)})

    def op_chooser_ack(self, rid, args):
        send({"id": rid, "type": "done", "found": self.chooser.ack(args.get("chooser"))})

    def op_chooser_done(self, rid, args):
        paths = args.get("paths")
        if not isinstance(paths, list) or len(paths) > 10000:
            raise Fail("paths: a list", "invalid")
        checked = [path_arg({"path": p}) for p in paths]
        choices = args.get("choices") if isinstance(args.get("choices"), dict) else {}
        flt = args.get("filter") if isinstance(args.get("filter"), int) else -1
        send({"id": rid, "type": "done",
              "found": self.chooser.done(args.get("chooser"), args.get("ok") is True, checked, choices, flt)})

    def op_network(self, rid, args):
        # GVfs' network browsing can wait on the network: the same limit as a share
        finish, over = self._finish(rid), [False]
        cancel = Gio.Cancellable()

        def done(res, err=None):
            if not over[0]:
                over[0] = True
                finish(res, err)

        def late():
            if not over[0]:
                cancel.cancel()
                done(None, Fail("The network isn't answering", "offline", why=""))
            return False
        GLib.timeout_add(int(reach.LIMIT * 1000), late)
        devices.network(done, cancel)

    def op_mount_image(self, rid, args):
        path = path_arg(args)
        self.in_pool(rid, lambda c: self._unless(c) or devices.mount_image(path), paths=[path])

    def op_compress(self, rid, args):
        paths = self.paths_arg(args)
        dest = path_arg(args, "dest")
        name = args.get("name")
        fmt = choice_arg(args, "format", archives.FORMATS, "zip")
        password = args.get("password") if isinstance(args.get("password"), str) and args.get("password") else None
        self.in_thread(rid, lambda job: archives.compress(job, paths, dest, name, fmt, password),
                       lambda res: [res["path"]] if res and res.get("path") else [], paths=[dest] + paths)

    def op_extract(self, rid, args):
        path = path_arg(args)
        dest = path_arg(args, "dest")
        self.in_thread(rid, lambda job: archives.extract(job, path, dest),
                       lambda res: [res["path"]] if res and res.get("path") else [], paths=[path, dest])

    def _entries(self, args):
        es = args.get("items")
        if not isinstance(es, list) or not es or len(es) > MAX_PATHS:
            raise Fail("items: [{file, info, orig}]", "invalid")
        out = []
        for e in es:
            if not isinstance(e, dict):
                continue
            out.append({"file": path_arg(e, "file"), "info": path_arg(e, "info"),
                        "orig": e["orig"] if isinstance(e.get("orig"), str) else ""})
        return out

    def op_trash_list(self, rid, args):
        tops = views.mount_tops(Gio)        # (here: the volume monitor wants the main thread)
        self.in_pool(rid, lambda c: views.trash_list(Gio, tops))

    def op_trash_restore(self, rid, args):
        es = self._entries(args)
        self.in_thread(rid, lambda job: views.trash_restore(job, es, Gio), lambda res: [e["orig"] for e in es],
                       paths=[e["file"] for e in es[:25]] + [e["orig"] for e in es[:25] if e["orig"].startswith("/")])

    def op_trash_delete(self, rid, args):
        es = self._entries(args)
        self.in_thread(rid, lambda job: views.trash_delete(job, es, Gio), paths=[e["file"] for e in es[:25]])

    def op_trash_empty(self, rid, args):
        self.in_thread(rid, lambda job: views.trash_empty(job, Gio))

    def op_recent(self, rid, args):
        self.in_pool(rid, lambda c: views.recent())

    def op_add_recent(self, rid, args):
        path = path_arg(args)
        mime = args.get("type") if isinstance(args.get("type"), str) else ""
        self.in_pool(rid, lambda c: views.add_recent(path, mime))      # (the path isn't touched: GTK's list only)

    def op_scripts(self, rid, args):
        self.in_pool(rid, lambda c: views.scripts())

    def op_run_script(self, rid, args):
        script = path_arg(args, "script")
        paths = self.paths_arg(args)
        cwd = path_arg(args, "cwd")
        env = self._env()
        self.in_pool(rid, lambda c: self._unless(c) or views.run_script(script, paths, cwd, env), paths=[cwd] + paths)

    # ── Bookmarks (GTK's file: GTK file dialogs see the same) ─────────────────

    def op_bookmark(self, rid, args):
        action = choice_arg(args, "action", ("add", "remove", "rename", "move", "order"), "add")
        if action == "order":
            uris = args.get("uris")
            if not isinstance(uris, list) or len(uris) > 2000 or not all(isinstance(u, str) and u and "\n" not in u and " " not in u for u in uris):
                raise Fail("uris: the bookmarks' URIs", "invalid")
            res = places.bookmark_order(uris)
        elif action == "add":
            label = args.get("label") if isinstance(args.get("label"), str) else ""
            if "\n" in label or len(label) > 500:
                raise Fail("label: one line", "invalid")
            if isinstance(args.get("uri"), str):
                # a server (sftp://, smb://, …): kept as its address, a click connects
                res = places.bookmark_add(places.server_uri(args["uri"]), label)
            else:
                # (a folder inside a mounted server becomes the server's address: GVfs is asked,
                # which can wait on the server — not on the loop)
                path = path_arg(args)

                def work(cancelled):
                    out = places.bookmark_add(places.uri_for_path(path, ops.uri), label)
                    GLib.idle_add(lambda: self.place_watcher.poke(reload_dirs=False) and False)
                    return out
                self.in_pool(rid, work, paths=[path])
                return
        else:
            uri = args.get("uri")
            if not isinstance(uri, str) or not uri or "\n" in uri or " " in uri:
                raise Fail("uri: a bookmark's", "invalid")
            if action == "remove":
                res = places.bookmark_remove(uri)
            elif action == "rename":
                label = args.get("label") if isinstance(args.get("label"), str) else ""
                if "\n" in label or len(label) > 500:
                    raise Fail("label: one line", "invalid")
                res = places.bookmark_rename(uri, label.strip())
            else:
                res = places.bookmark_move(uri, -1 if args.get("step") == -1 else 1)
        self.place_watcher.poke(reload_dirs=False)
        send({"id": rid, **res, "type": "done"})

    # ── org.freedesktop.FileManager1 ("Show in folder" from browsers, …) ─────
    # Owned only while the file manager says so (its setting); the calls become
    # events {"event": "fm1", "method": ShowFolders | ShowItems | ShowItemProperties, "uris": [...]}.

    FM1_XML = """<node><interface name="org.freedesktop.FileManager1">
      <method name="ShowFolders"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
      <method name="ShowItems"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
      <method name="ShowItemProperties"><arg type="as" name="URIs" direction="in"/><arg type="s" name="StartupId" direction="in"/></method>
    </interface></node>"""

    FM1_SERVICE = "org.freedesktop.FileManager1.service"
    FM1_MARK = "# quickshell files (Settings → Files → Show in folder from other apps)"

    def _fm1_file(self, on):
        """the D-Bus activation file: an app asking while the file manager isn't running starts
        it (files.sh --start); ours only — a file someone else wrote is left alone"""
        d = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "dbus-1", "services")
        f = os.path.join(d, self.FM1_SERVICE)
        try:
            with open(f, encoding="utf-8") as fh:
                current = fh.read()
        except OSError:
            current = None
        if current is not None and self.FM1_MARK not in current:
            return
        if on:
            os.makedirs(d, exist_ok=True)
            text = "%s\n[D-BUS Service]\nName=org.freedesktop.FileManager1\nExec=%s --start\n" % (
                self.FM1_MARK, os.path.join(HERE, "files.sh"))
            if current != text:
                tmp = f + ".qsfm-tmp"
                with open(tmp, "w", encoding="utf-8") as fh:
                    fh.write(text)
                os.replace(tmp, f)
        elif current is not None:
            os.unlink(f)

    def op_fm1(self, rid, args):
        on = args.get("on") is True
        try:
            self._fm1_file(on)
        except OSError:
            pass
        if on and not self.fm1:
            info = Gio.DBusNodeInfo.new_for_xml(self.FM1_XML).interfaces[0]

            def call(conn, sender, path, iface, method, params, invocation):
                uris = [u for u in params.unpack()[0] if isinstance(u, str)][:100]
                send({"event": "fm1", "method": method, "uris": uris})
                invocation.return_value(None)

            def acquired(conn, name):
                conn.register_object("/org/freedesktop/FileManager1", info, call)

            def got(conn, name):
                send({"event": "fm1", "method": "owned", "uris": []})

            def lost(conn, name):
                send({"event": "fm1", "method": "lost", "uris": []})
            self.fm1 = Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.FileManager1",
                                        Gio.BusNameOwnerFlags.NONE, acquired, got, lost)
        elif not on and self.fm1:
            Gio.bus_unown_name(self.fm1)
            self.fm1 = 0
        send({"id": rid, "type": "done", "on": bool(self.fm1)})

    # ── Clipboard (fmclip.py owns it, with the types other file managers read) ──

    def op_clip_set(self, rid, args):
        paths = self.paths_arg(args)
        cut = args.get("cut") is True
        uris = [ops.uri(p) for p in paths]
        text = "\n".join(paths)
        types = {
            "x-special/gnome-copied-files": ("cut" if cut else "copy") + "\n" + "\n".join(uris),
            "text/uri-list": "\r\n".join(uris) + "\r\n",
            "text/plain;charset=utf-8": text, "text/plain": text, "UTF8_STRING": text,
        }
        self._clip_stop()
        try:
            p = subprocess.Popen(["python3", "-I", os.path.join(HERE, "fmclip.py")], stdin=subprocess.PIPE,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
            p.stdin.write(json.dumps({"types": types}, ensure_ascii=False).encode("utf-8", "surrogateescape"))
            p.stdin.close()
        except OSError as e:
            raise from_os(e)
        self.clip = p
        # it exits at once when it couldn't take the clipboard
        def check():
            try:
                code = p.wait(0.4)
            except subprocess.TimeoutExpired:
                send({"id": rid, "type": "done", "count": len(paths), "cut": cut})
                return
            err = (p.stderr.read() or b"").decode("utf-8", "replace").strip().split("\n")[-1]
            send({"id": rid, "type": "error", "code": "unsupported", "error": err or "Couldn't use the clipboard (%d)" % code})
        self.pool.submit(check)

    def _clip_stop(self):
        if self.clip and self.clip.poll() is None:
            try:
                self.clip.terminate()
            except OSError:
                pass
        self.clip = None

    def op_clip_get(self, rid, args):
        def work(cancelled):
            def paste(*a):
                r = subprocess.run(["wl-paste", "-n", *a], capture_output=True, timeout=3)
                if r.returncode != 0:
                    return None
                return r.stdout
            try:
                types = (paste("--list-types") or b"").decode("utf-8", "replace").split("\n")
            except (OSError, subprocess.TimeoutExpired):
                raise Fail("Couldn't read the clipboard (is wl-clipboard installed?)", "unsupported")
            types = [t.strip() for t in types if t.strip()]
            out = {"types": types[:50], "paths": [], "cut": False}
            raw = None
            if "x-special/gnome-copied-files" in types:
                raw = paste("-t", "x-special/gnome-copied-files")
                if raw is not None:
                    lines = raw.decode("utf-8", "surrogateescape").replace("\r", "").split("\n")
                    out["cut"] = lines[0].strip() == "cut"
                    uris = lines[1:]
            if raw is None and "text/uri-list" in types:
                raw = paste("-t", "text/uri-list")
                uris = (raw or b"").decode("utf-8", "surrogateescape").replace("\r", "").split("\n")
            if raw is not None:
                out["paths"] = [p for p in (ops.path_from_uri(u.strip()) for u in uris if u.strip() and not u.startswith("#")) if p][:MAX_PATHS]
            # we put it there ourselves and it's still ours: the same answer, and we know
            out["ours"] = self.clip is not None and self.clip.poll() is None
            return out
        self.in_pool(rid, work)

    # ── Running things (only on the user's explicit answer in the UI) ─────────

    def _env(self):
        env = dict(os.environ)
        for k in PRIVATE_ENV:
            env.pop(k, None)
        return env

    def op_run(self, rid, args):
        path = path_arg(args)
        terminal = args.get("terminal") is True
        env = self._env()

        def work(cancelled):
            st = os.stat(path)
            if not stat.S_ISREG(st.st_mode) or not st.st_mode & 0o111:
                raise Fail("This isn't an executable file", "invalid")
            folder = os.path.dirname(path)
            if terminal:
                if not shutil.which("kitty"):
                    raise Fail("kitty isn't installed", "unsupported")
                argv = ["kitty", "--hold", "--directory", folder, "--", path]
            else:
                argv = [path]
            self._unless(cancelled)
            subprocess.Popen(argv, cwd=folder, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            return {}
        self.in_pool(rid, work, paths=[path])

    @staticmethod
    def _desktop_trusted(path, st):
        # like GNOME: a launcher of your own, executable, writable by nobody else
        return st.st_uid == os.getuid() and bool(st.st_mode & 0o100) and not st.st_mode & 0o022

    def op_desktop(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            kf = GLib.KeyFile()
            try:
                kf.load_from_file(path, GLib.KeyFileFlags.NONE)
            except GLib.Error as e:
                raise Fail("Not a valid app launcher: " + e.message.split("\n")[0], "invalid")
            g = "Desktop Entry"

            def get(key, loc=False):
                try:
                    return kf.get_locale_string(g, key, None) if loc else kf.get_string(g, key)
                except GLib.Error:
                    return ""
            st = os.stat(path)
            return {"type": get("Type"), "name": get("Name", True), "exec": get("Exec"), "url": get("URL"),
                    "comment": get("Comment", True), "trusted": self._desktop_trusted(path, st)}
        self.in_pool(rid, work, paths=[path])

    def op_trust(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            st = os.lstat(path)
            if not stat.S_ISREG(st.st_mode) or st.st_uid != os.getuid():
                raise Fail("Only your own launchers can be trusted", "denied")
            self._unless(cancelled)
            os.chmod(path, (stat.S_IMODE(st.st_mode) | 0o100) & ~0o022)
            return {}
        self.in_pool(rid, work, paths=[path])

    def op_launch_desktop(self, rid, args):
        path = path_arg(args)

        def work(cancelled):
            st = os.stat(path)
            if not self._desktop_trusted(path, st):
                raise Fail("This launcher isn't trusted", "denied")
            ctx = Gio.AppLaunchContext()
            for k in PRIVATE_ENV:
                ctx.unsetenv(k)
            kf = GLib.KeyFile()
            try:
                kf.load_from_file(path, GLib.KeyFileFlags.NONE)
                kind = kf.get_string("Desktop Entry", "Type")
                if kind == "Link":
                    url = kf.get_string("Desktop Entry", "URL")
                    self._unless(cancelled)
                    Gio.AppInfo.launch_default_for_uri(url, ctx)
                else:
                    app = Gio.DesktopAppInfo.new_from_filename(path)
                    if app is None:
                        raise Fail("Not a valid app launcher", "invalid")
                    self._unless(cancelled)
                    app.launch([], ctx)
            except GLib.Error as e:
                raise Fail(e.message.split("\n")[0], "unsupported")
            return {}
        self.in_pool(rid, work, paths=[path])


def main():
    # where the file manager keeps its state (FmState.qml writes it); private
    state = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell", "files")
    try:
        os.makedirs(state, mode=0o700, exist_ok=True)
    except OSError:
        pass
    test = os.environ.get("FILESD_TEST_DEADSHARE")
    if test:
        # the dead-share test double (tests/files only; never reachable through the protocol)
        from . import deadshare
        deadshare.install(json.loads(test))
    Server().run()
    sys.stdout.flush()
    os._exit(0)                   # threads stuck on a share that doesn't answer can't hold the exit
