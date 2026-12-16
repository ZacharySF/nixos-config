// Login greeter for greetd, drawn by Quickshell inside a throwaway niri
// (see ./default.nix). Same layout as the hyprlock lock screen
// (home/niri/hyprlock.conf) minus the wallpaper: the clock runs up the left
// edge, a card in the middle holds an initial, the name, the date and a
// terminal-style `password ›` prompt.
//
// Every output gets the full design; the hidden text field lives on one of
// them (eDP-1 when present) and grabs the keyboard exclusively, so typing
// works whichever screen you look at.
//
// Sizes are the lock screen's numbers, which are physical pixels on the
// laptop's 1920x1200 panel; `u` scales them to each screen (0.8 logical px
// per unit at 1536x960).

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    readonly property string user: "xelo"
    readonly property var sessionCommand: ["niri-session"]

    readonly property color ink: "#f3f3f6"
    readonly property color accent: "#8ba6ee"
    readonly property color failColor: "#ff8a9a"

    // What has been typed (mirrored from the hidden TextInput).
    property string typed: ""
    // Prompt label: "password" for the usual PAM "Password:" question,
    // otherwise the question itself (e.g. "new password").
    property string promptLabel: "password"
    // Whether the current answer is shown in clear text (non-secret prompt).
    property bool echo: false
    // "idle" | "auth" (waiting for greetd) | "fail" (message shown)
    property string phase: "idle"
    property string message: ""
    property color messageColor: failColor

    // greetd has asked a question and is waiting for the answer.
    property bool awaiting: false
    // Enter was pressed before greetd's question arrived; answer on arrival.
    property bool pending: false
    // At least one answer was sent in the current greetd session.
    property bool responded: false
    // Quickshell has just cancelled a session; greetd's reply to that cancel
    // is a bare "success" that must not be read as a finished login.
    property bool cancelInFlight: false

    property date now: new Date()

    signal clearInput()

    readonly property var inputScreen: {
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++)
            if (screens[i].name === "eDP-1") return screens[i];
        return screens.length > 0 ? screens[0] : null;
    }

    function startSession() {
        awaiting = false;
        pending = false;
        responded = false;
        promptLabel = "password";
        echo = false;
        Greetd.createSession(user);
    }

    function showMessage(text, color) {
        message = text;
        messageColor = color;
        phase = "fail";
        messageTimer.restart();
    }

    function submit() {
        if (phase === "auth" || typed.length === 0) return;
        if (awaiting) {
            sendAnswer();
        } else {
            pending = true;
            phase = "auth";
        }
    }

    function sendAnswer() {
        awaiting = false;
        pending = false;
        responded = true;
        phase = "auth";
        Greetd.respond(typed);
    }

    function labelFor(question, echoResponse) {
        const q = question.trim().replace(/:$/, "").trim().toLowerCase();
        if (!echoResponse && (q === "" || q === "password")) return "password";
        return q;
    }

    Component.onCompleted: startSession()

    Connections {
        target: Greetd

        function onAuthMessage(text, error, responseRequired, echoResponse) {
            root.cancelInFlight = false;
            if (error) {
                root.showMessage(text.toLowerCase(), root.failColor);
                return;
            }
            if (!responseRequired) {
                if (text.trim() !== "") root.showMessage(text.toLowerCase(), Qt.rgba(0.953, 0.953, 0.965, 0.62));
                return;
            }
            if (root.responded) {
                // A follow-up question (e.g. a new password): start a fresh answer.
                root.clearInput();
                root.phase = "idle";
            }
            root.promptLabel = root.labelFor(text, echoResponse);
            root.echo = echoResponse;
            root.awaiting = true;
            if (root.pending) root.sendAnswer();
        }

        function onReadyToLaunch() {
            if (root.cancelInFlight) {
                // Stray reply to Quickshell's cancel_session; greetd is still
                // working on the new session. Throw both away and start over.
                Greetd.cancelSession();
                restartTimer.restart();
                return;
            }
            root.phase = "auth";
            Greetd.launch(root.sessionCommand, [], true);
        }

        function onAuthFailure(text) {
            root.clearInput();
            root.cancelInFlight = true;
            root.awaiting = false;
            root.pending = false;
            root.showMessage("wrong password", root.failColor);
            restartTimer.restart();
        }

        function onError(text) {
            root.clearInput();
            root.awaiting = false;
            root.pending = false;
            root.showMessage(text.toLowerCase(), root.failColor);
            restartTimer.restart();
        }
    }

    // Quickshell cancels the greetd session itself after a failure. Wait for
    // greetd's reply to that cancel before asking for a new session.
    Timer {
        id: restartTimer
        interval: 600
        onTriggered: root.startSession()
    }

    Timer {
        id: messageTimer
        interval: 2000
        onTriggered: if (root.phase === "fail") root.phase = "idle"
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            readonly property bool hasInput: modelData === root.inputScreen
            readonly property real u: Math.min(width / 1920, height / 1200)

            screen: modelData
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            color: "#08080b"
            WlrLayershell.namespace: "quickshell-greeter"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: hasInput ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#101016" }
                    GradientStop { position: 1; color: "#08080b" }
                }
            }

            // CLOCK: up the left edge, read bottom to top; accent colon.
            Item {
                x: 46 * win.u
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 58 * win.u
                width: clock.implicitHeight
                height: clock.implicitWidth

                Text {
                    id: clock
                    anchors.centerIn: parent
                    rotation: -90
                    textFormat: Text.StyledText
                    text: Qt.formatDateTime(root.now, "HH") + "<font color=\"" + root.accent + "\">:</font>" + Qt.formatDateTime(root.now, "mm")
                    color: root.ink
                    // Glyph-atlas text breaks up when rotated at this size.
                    renderType: Text.CurveRendering
                    font.family: "Syne"
                    font.weight: Font.ExtraBold
                    font.pixelSize: 224 * win.u
                }
            }

            // CARD
            Rectangle {
                id: card
                anchors.centerIn: parent
                width: 400 * win.u
                height: 324 * win.u
                radius: 24 * win.u
                color: Qt.rgba(1, 1, 1, 0.05)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.14)

                // Initial in a ring
                Rectangle {
                    id: ring
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.top
                    anchors.verticalCenterOffset: 87 * win.u
                    width: 92 * win.u
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 2 * win.u
                    border.color: root.ink

                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -2 * win.u
                        text: root.user.charAt(0)
                        color: root.ink
                        font.family: "Outfit"
                        font.pixelSize: 45 * win.u
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.top
                    anchors.verticalCenterOffset: 165 * win.u
                    text: root.user
                    color: root.ink
                    font.family: "Outfit"
                    font.pixelSize: 26.7 * win.u
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.verticalCenter: parent.top
                    anchors.verticalCenterOffset: 202 * win.u
                    text: Qt.formatDate(root.now, "dddd, d MMMM")
                    color: root.ink
                    opacity: 0.62
                    font.family: "Outfit"
                    font.pixelSize: 16 * win.u
                }

                // PROMPT: `password ›`, then dots (or the clear answer for a
                // visible question), then a blinking block cursor.
                Item {
                    id: prompt
                    x: 45 * win.u
                    anchors.verticalCenter: parent.top
                    anchors.verticalCenterOffset: 268 * win.u
                    width: card.width - 2 * x
                    height: label.implicitHeight

                    readonly property real gap: 10 * win.u
                    readonly property real dot: 6 * win.u
                    readonly property int maxDots: Math.max(0, Math.floor((width - label.implicitWidth - gap * 2 - cursor.implicitWidth + dot) / (dot * 2)))

                    property bool blinkOn: true

                    Timer {
                        interval: 550
                        running: true
                        repeat: true
                        onTriggered: prompt.blinkOn = !prompt.blinkOn
                    }

                    Connections {
                        target: root
                        function onTypedChanged() {
                            prompt.blinkOn = true;
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.phase === "fail"
                        text: root.message
                        color: root.messageColor
                        elide: Text.ElideRight
                        width: parent.width
                        font.family: "JetBrainsMono Nerd Font"
                        font.pixelSize: 14.7 * win.u
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.phase !== "fail"
                        spacing: prompt.gap

                        Text {
                            id: label
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.promptLabel + " ›"
                            color: root.accent
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14.7 * win.u
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.echo && root.typed.length > 0
                            spacing: prompt.dot

                            Repeater {
                                model: Math.min(root.typed.length, prompt.maxDots)

                                Rectangle {
                                    width: prompt.dot
                                    height: prompt.dot
                                    radius: prompt.dot / 2
                                    color: root.phase === "auth" ? root.accent : root.ink
                                }
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.echo && root.typed.length > 0
                            width: Math.min(implicitWidth, prompt.width - label.implicitWidth - prompt.gap * 2 - cursor.implicitWidth)
                            elide: Text.ElideLeft
                            text: root.typed
                            color: root.phase === "auth" ? root.accent : root.ink
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14.7 * win.u
                        }

                        Text {
                            id: cursor
                            anchors.verticalCenter: parent.verticalCenter
                            text: "▌"
                            color: root.accent
                            opacity: prompt.blinkOn && root.phase !== "auth" ? 1 : 0
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14.7 * win.u
                        }
                    }
                }
            }

            // The real (invisible) password field.
            TextInput {
                id: input
                enabled: win.hasInput
                focus: win.hasInput
                width: 1
                height: 1
                opacity: 0
                echoMode: root.echo ? TextInput.Normal : TextInput.Password
                readOnly: root.phase === "auth"
                onTextChanged: {
                    if (!win.hasInput) return;
                    root.typed = text;
                    if (text.length > 0 && root.phase === "fail") root.phase = "idle";
                }
                onAccepted: root.submit()
                Keys.onEscapePressed: text = ""

                Connections {
                    target: root
                    function onClearInput() {
                        input.text = "";
                    }
                }
            }
        }
    }
}
