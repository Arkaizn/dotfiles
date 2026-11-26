import QtQuick
import QtQuick.Effects
import qs.services

// The big clock of the lockscreen / login screen: centred while idle, moves
// up and shrinks when the password view opens. Text sits on the dimmed
// wallpaper, so it stays white in light themes too.
//
//   LockClock { stage: <LockStage>; seconds: true; date: true }
Column {
    id: root

    required property LockStage stage
    property bool seconds: true
    property bool date: true
    // the login screen only (Q7, TH-D8): in the password view the clock sits directly
    // above the card (`cardTop`, the card's top in the stage; 36 px gap) instead of at
    // 13 % from the top. The lockscreen leaves it off.
    property bool aboveCard: false
    property real cardTop: 0

    anchors.horizontalCenter: parent.horizontalCenter
    // small drop-in from above while showing (scaled from the top: 0.6 high in the password view)
    y: (stage.auth ? (aboveCard ? cardTop - 36 - height * 0.6 : stage.height * 0.13)
                   : stage.height * 0.5 - height / 2 - 60) - (1 - stage.shown) * 30
    scale: stage.auth ? 0.6 : 1
    transformOrigin: Item.Top
    spacing: 0
    Behavior on y { enabled: root.stage.settled; NumberAnimation { duration: 450; easing.type: Anim.standard } }
    Behavior on scale { enabled: root.stage.settled; NumberAnimation { duration: 450; easing.type: Anim.standard } }

    // a theme's clock (Properties.themeLock; {} with Blur = today's): the colon in a palette colour,
    // its own weight, and clockFx = tinted copies of the clock behind it (kit `.lockclock` text-shadow):
    // split ±3 px in two colours, stroke an outline + a hard 6 px shadow, glow / soft a blurred copy
    readonly property var look: Properties.themeLock ?? {}
    readonly property string fx: look.clockFx ?? ""
    // split: two tinted copies (below); the others: one shadow of the digits (MultiEffect layer)
    readonly property var copies: fx === "split" ? [{ x: 3, color: look.clockFxColor ?? "#8cff3b6b" },
                                                     { x: -3, color: look.clockFxColor2 ?? "#8c00e5ff" }] : []
    readonly property var shadow: fx === "stroke" ? { x: 6, y: 6, blur: 0, color: look.clockFxColor ?? "#05060c" }
                                : fx === "glow" ? { x: 0, y: 0, blur: 1, color: look.clockFxColor ?? "#99b4a0ff" }
                                : fx === "soft" ? { x: 0, y: 2, blur: 0.45, color: look.clockFxColor ?? "#591e3c64" }
                                : null
    readonly property int weight: look.clockWeight ?? Tokens.font.clockWeight(Font.Bold)

    Item {
        anchors.horizontalCenter: parent.horizontalCenter
        implicitWidth: digits.implicitWidth
        implicitHeight: digits.implicitHeight

        // the copies: the clock as a texture, tinted, moved, blurred (nothing is created without a theme effect)
        ShaderEffectSource {
            id: digitsTex
            sourceItem: root.copies.length > 0 ? digits : null
            live: true
            hideSource: false
            visible: false
            width: digits.width
            height: digits.height
        }
        Repeater {
            model: root.copies
            delegate: MultiEffect {
                required property var modelData
                x: modelData.x
                width: digits.width
                height: digits.height
                source: digitsTex
                colorization: 1
                colorizationColor: modelData.color
                opacity: Qt.color(modelData.color).a
            }
        }

        Row {
            id: digits
            spacing: Tokens.space.s4
            // a theme's shadow / glow (kit text-shadow; blur 1 ≈ 30 px); no layer without one
            layer.enabled: root.shadow !== null
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: root.shadow?.color ?? "transparent"
                shadowHorizontalOffset: root.shadow?.x ?? 0
                shadowVerticalOffset: root.shadow?.y ?? 0
                shadowBlur: root.shadow?.blur ?? 0
                blurMax: 32
            }
            Text {
                id: hours
                text: Time.format("HH")
                color: "white"
                font.pixelSize: 168
                font.weight: root.weight
                font.family: Tokens.font.displayFamily
                font.italic: Tokens.font.displayItalic
                style: root.fx === "stroke" ? Text.Outline : Text.Normal
                styleColor: root.look.clockFxColor ?? "transparent"
            }
            Text {
                text: ":"
                color: root.look.colon ?? Colors.onWallpaper(0.45)
                font.pixelSize: 168
                font.family: Tokens.font.displayFamily
                font.italic: Tokens.font.displayItalic
                style: root.fx === "stroke" ? Text.Outline : Text.Normal
                styleColor: root.look.clockFxColor ?? "transparent"
            }
            Text {
                text: Time.format("mm")
                color: Colors.onWallpaper(0.55)
                font.pixelSize: 168
                font.weight: root.weight
                font.family: Tokens.font.displayFamily
                font.italic: Tokens.font.displayItalic
                style: root.fx === "stroke" ? Text.Outline : Text.Normal
                styleColor: root.look.clockFxColor ?? "transparent"
            }
            Text {
                visible: root.seconds
                anchors.baseline: hours.baseline
                text: Time.format("ss")
                color: Colors.onWallpaper(0.35)
                font.pixelSize: 40
                font.family: Tokens.font.displayFamily
                font.italic: Tokens.font.displayItalic
            }
        }
    }
    Text {
        visible: root.date
        anchors.horizontalCenter: parent.horizontalCenter
        text: Time.format("dddd, d. MMMM")
        color: Colors.onWallpaper(0.8)
        font.pixelSize: 26
        // a theme's date is in its own font (kit: lockSans false), today's in the system font
        font.family: Properties.themeLock.words !== undefined ? Properties.fontFamily : Qt.application.font.family
    }
}
