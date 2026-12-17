import QtQuick
import qs.components
import qs.services

// ServerRow's health checks: a dot and the count; grey "updating" while an update is on it,
// then the countdown of the checks that run again (the count is in the tooltip then:
// dot, count and countdown don't fit the column at 900 px).
//   ServerRowChecks { row: root }
Row {
    id: checks
    required property ServerRow row
    spacing: Tokens.space.s6
    readonly property string st: row.info.reachable === false ? "none" : row.checkView.state
    readonly property bool grey: st === "updating" || st === "rechecking"
    readonly property string count: row.checkView.total > 0 ? row.checkView.ok + "/" + row.checkView.total : ""
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: Tokens.space.s6; height: width; radius: width / 2
        color: checks.st === "failed" ? Colors.red : checks.st === "ok" ? Colors.green : Colors.fade(0.3)
        Behavior on color { ColorAnimation { duration: Anim.medium } }
    }
    ServerRowLabel {
        anchors.verticalCenter: parent.verticalCenter
        visible: checks.st !== "rechecking"
        text: checks.st === "none" || checks.count === "" ? "–" : checks.count
        color: checks.st === "failed" ? Colors.red : checks.grey || checks.st === "none" ? Colors.textDisabled : Colors.textSecondary
        elide: Text.ElideNone
    }
    ServerBadge {
        anchors.verticalCenter: parent.verticalCenter
        small: true
        text: checks.st === "updating" ? "updating" : checks.st === "rechecking" ? "rechecking in " + checks.row.countdown(checks.row.checkView.until) : ""
        tone: checks.row.greyTone
        steady: checks.st === "rechecking"
    }
    HoverHandler { id: checksHover }
    HoverTip {
        shown: checksHover.hovered && text !== ""
        text: checks.st === "updating" ? "An update is running on it: its health checks don't count until it is through"
            : checks.st === "rechecking" ? "Updated: the health checks are run again until they pass" + (checks.count !== "" ? " (" + checks.count + " ok so far)" : "") + ". Red only when the time is over"
            : (checks.row.info.checks ?? []).map(c => c.name + ": " + (c.ok ? "ok" : c.detail)).join("\n")
    }
}
