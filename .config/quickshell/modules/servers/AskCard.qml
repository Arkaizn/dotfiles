import QtQuick
import QtQuick.Layouts
import qs.components
import qs.services

// A question a running task asks (ServerRuns run.asks): what happened, the choices, and
// how long until it decides by itself. An answer goes through ServerRuns.answer.
//
//   AskCard { ask: a; task: "Update · r-arch1"; now: page.now }
Rectangle {
    id: root

    property var ask: ({})
    property string task: ""                // which task asks ("Update · 3 servers")
    property real now: Date.now()           // the page's clock (ms)

    readonly property real remain: Math.max(0, (ask.timeout ?? 0) - (now - (ask.time ?? now)) / 1000)
    readonly property string countdown: Math.floor(remain / 60) + ":" + String(Math.floor(remain) % 60).padStart(2, "0")

    implicitHeight: col.implicitHeight + 2 * Tokens.space.s12
    radius: Tokens.radius.card
    color: Colors.tint(Colors.orange, 0.10)
    border.width: Tokens.border.thin
    border.color: Colors.alpha(Colors.orange, 0.45)

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: Tokens.space.s12
        spacing: Tokens.space.s6
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.space.s8
            Text { Layout.alignment: Qt.AlignTop; text: "\u{F02D7}"; color: Colors.orange; font.pixelSize: Tokens.font.subtitle; font.family: Properties.fontFamily }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.space.s1
                Text {
                    Layout.fillWidth: true
                    text: root.ask.question ?? ""
                    color: Colors.ink; font.pixelSize: Tokens.font.body; font.bold: true; font.family: Properties.fontFamily
                    wrapMode: Text.Wrap; textFormat: Text.PlainText
                }
                Text {
                    Layout.fillWidth: true
                    visible: root.task !== ""
                    text: root.task
                    color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; elide: Text.ElideRight
                }
            }
            Text {
                Layout.alignment: Qt.AlignTop
                visible: (root.ask.timeout ?? 0) > 0
                text: "decides by itself in " + root.countdown
                color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily; font.features: Tokens.font.tnum
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.ask.detail ?? ""
            color: Colors.textSecondary; font.pixelSize: Tokens.font.caption; font.family: Properties.fontFamily
            wrapMode: Text.Wrap; textFormat: Text.PlainText
        }
        Flow {
            id: answers
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: Tokens.space.s6
            // one primary per question: the first answer that goes on (not Keep / No / Stop);
            // the careful ones and any further way on are plain buttons
            readonly property int primaryAt: (root.ask.options ?? []).findIndex(o => !/^(Keep|No|Stop)/.test(o))
            Repeater {
                model: root.ask.options ?? []
                ActionButton {
                    required property string modelData
                    required property int index
                    text: modelData
                    variant: index === answers.primaryAt ? "primary" : "default"
                    onClicked: ServerRuns.answer(root.ask.id, modelData)
                }
            }
        }
    }
}
