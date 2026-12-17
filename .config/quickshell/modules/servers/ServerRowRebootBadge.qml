import QtQuick
import qs.services

// ServerRow's "reboot needed" badge (empty, and so hidden, when no reboot waits).
//   ServerRowRebootBadge { row: root }
ServerBadge {
    required property ServerRow row
    small: true
    text: row.reboot ? "reboot needed" : ""
    tone: Colors.warning
    tip: row.badge("reboot")?.tip ?? "Needs a reboot"
}
