import QtQuick
import "lib/FmSort.js" as FmSort
import "lib/FmPath.js" as FmPath

// A search's results, shaped like FmFolder for the views (model, at, indexOf,
// pathOf, count, loading, error, signals loaded / changed): the backend's
// "search" streams them in, each one put in its place as it comes, so the rows are
// in order also while it runs (a better match found later goes above; the view's
// cursor and the selection stay on their item): best match first (relevance; the
// backend's rank: the kind of match, then the nearest, hidden ones mixed in) unless
// sorted by a column. An item's `key` is
// its path (names repeat across folders), `loc` the folder it's in, relative to the
// searched one.
//
//   run(base, query, { depth, hidden, kinds, since })   stop()
//   relevance: sorted by match (true) or by sortBy / reverse / dirsFirst
//   best()   the row of the best match so far, -1 if none yet (Enter in the search field
//            opens this one at once)
//   only     item => bool, or null: a file dialog's type filter (FmChooser.matcher)
Item {
    id: root

    required property var backend
    property string path: ""              // the folder searched in
    property string query: ""
    property bool relevance: true
    property string sortBy: "name"
    property bool reverse: false
    property bool dirsFirst: true
    property var only: null
    readonly property bool showHidden: true
    readonly property bool live: false

    readonly property alias model: list
    property bool loading: false
    property bool more: false             // stopped at the limit
    property var offline: []              // shares that stopped answering (left out; spec 005)
    property string server: ""            // errorCode "offline": who it's on, and why
    property string why: ""
    property string error: ""
    property string errorCode: ""
    property int count: 0
    readonly property int hiddenCount: 0
    property bool canWrite: true
    property string fs: ""
    readonly property real free: -1
    readonly property var counts: ({})
    signal loaded()
    signal changed()

    ListModel { id: list }
    property var _items: []
    property int _id: 0

    function at(i) { return _items[i] }
    function indexOf(key) { return _items.findIndex(r => r.key === key) }
    function pathOf(it) { return it.path }

    function _order(a, b) {
        if (relevance) return (b.score - a.score) || FmSort.compare(a, b, { by: "name", dirsFirst: false })
        return FmSort.compare(a, b, { by: sortBy, reverse: reverse, dirsFirst: dirsFirst })
    }
    // where item goes among the rows (after its equals, like FmSort.insertIndex)
    function _place(item) {
        let lo = 0, hi = _items.length
        while (lo < hi) {
            const mid = (lo + hi) >> 1
            if (_order(_items[mid], item) <= 0) lo = mid + 1
            else hi = mid
        }
        return lo
    }
    function best() {
        let b = -1
        for (let i = 0; i < _items.length; i++) {
            if (b < 0) { b = i; continue }
            const x = _items[i], y = _items[b]
            if (((y.score - x.score) || FmSort.compare(x, y, { by: "name", dirsFirst: false })) < 0) b = i
        }
        return b
    }
    function _refill() {
        _items.sort(_order)
        list.clear()
        for (let i = 0; i < _items.length; i += 1000) list.append(_items.slice(i, i + 1000))
        count = _items.length
    }
    onRelevanceChanged: _refill()
    onSortByChanged: if (!relevance) _refill()
    onReverseChanged: if (!relevance) _refill()

    function _norm(r) {
        return { name: r.name, key: r.path, path: r.path, loc: r.loc ?? "", score: r.score ?? 0, dir: !!r.dir,
                 size: r.size ?? 0, mtime: r.mtime ?? 0, type: r.type ?? "", hidden: !!r.hidden, link: !!r.link,
                 mode: r.mode ?? 0, exec: !!r.exec, ro: !!r.ro, owner: r.owner ?? "", group: r.group ?? "", target: r.target ?? "", broken: !!r.broken,
                 offline: !!r.offline }
    }

    function stop() {
        if (_id) backend.cancel(_id)
        _id = 0
        loading = false
    }
    // Try again (a search on a share that wasn't answering)
    function retry() { if (_last) run(_last[0], _last[1], _last[2]) }
    property var _last: null

    function run(base, q, opts) {
        stop()
        _last = [base, q, opts]
        offline = []
        server = ""
        why = ""
        path = base
        query = q
        error = ""
        errorCode = ""
        more = false
        _items = []
        list.clear()
        count = 0
        if (q.trim() === "") { loaded(); return }
        loading = true
        let id = 0
        id = backend.request("search", Object.assign({ path: base, query: q }, opts ?? {}), {
            // batches go in at once (the first matches show while it goes on), each item in its place
            batch: items => {
                if (id !== root._id) return
                let add = items.map(root._norm)
                if (root.only !== null) add = add.filter(r => root.only(r) === true)
                for (const r of add) {
                    const i = root._place(r)
                    root._items.splice(i, 0, r)
                    list.insert(i, r)
                }
                root.count = root._items.length
                root.changed()
            },
            done: res => {
                if (id !== root._id) return
                root._id = 0
                root.loading = false
                root.more = res.more === true
                root.offline = res.offline ?? []
                root.loaded()
            },
            error: (msg, code, m) => {
                if (id !== root._id || code === "cancelled") return
                root._id = 0
                root.loading = false
                if (code === "offline") {
                    // what was found stays; the status line names who stopped answering
                    root.server = m?.server ?? ""
                    root.why = m?.why ?? ""
                    root.offline = [root.server || FmPath.base(m?.share ?? root.path)]
                }
                root.error = msg
                root.errorCode = code
                root.loaded()
            }
        })
        _id = id
    }

    Component.onDestruction: stop()
}
