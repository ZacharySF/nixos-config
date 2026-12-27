import QtQuick
import qs.components
import qs.config
import qs.services

// omp's work and sleep mode; click to switch. Plain in work mode, a filled accent
// moon in sleep mode, when omp may slow the desktop down. The number counts tests
// that wait for their turn.
BarButton {
    id: root

    readonly property bool asleep: OmpMode.mode === "sleep"
    readonly property int waiting: OmpMode.waiting.length

    visible: OmpMode.mode !== ""
    tooltip: [
        asleep ? "Sleep mode: omp may use the whole machine" : "Work mode: omp stays out of your way",
        ...OmpMode.waiting.slice(0, 5).map(test => `Waiting: ${test.what} in ${test.where}`),
        ...(waiting > 5 ? [`and ${waiting - 5} more`] : []),
        asleep ? "Click when you are back" : "Click when you leave the computer",
    ].join("\n")
    onClicked: OmpMode.toggle()

    Icon {
        anchors.verticalCenter: parent.verticalCenter
        name: root.asleep ? "bedtime" : "computer"
        fill: root.asleep ? 1 : 0
        color: root.asleep ? Theme.accent : Theme.textMuted
    }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        visible: root.waiting > 0
        text: root.waiting
    }
}
