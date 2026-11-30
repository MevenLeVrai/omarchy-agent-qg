import QtQuick
import qs.Commons

// A small monochrome cartoon robot whose face and pose follow an agent's mood.
// Drawn on a 24-unit grid and scaled to `size`, in a single colour (`ink`).
Item {
  id: robot

  // sleeping idle thinking coding cooking searching done approval question angry
  property string mood: "sleeping"
  property color ink: Color.foreground
  property real size: 16
  // A quota nearly spent: the robot flickers now and then like a dying bulb.
  property bool lowPower: false

  readonly property bool animating: visible && !Style.reduceMotion
  readonly property bool angry: mood === "angry"
  readonly property bool alarmed: mood === "approval" || mood === "question"
  readonly property bool happy: mood === "done"
  readonly property bool asleep: mood === "sleeping"

  implicitWidth: size
  implicitHeight: size

  // Eyelids: 1 is open, near 0 a closed line.
  property real lid: asleep ? 0.18 : angry ? 0.6 : 1
  property real blink: 1
  property real lookX: mood === "thinking" ? 0.9 : mood === "question" ? -0.6 : 0
  property real lookY: mood === "thinking" || mood === "question" ? -1 : mood === "coding" ? 1 : 0
  Behavior on lid { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
  Behavior on lookX { enabled: robot.mood !== "searching"; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  Behavior on lookY { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

  onMoodChanged: {
    body.rotation = 0
    body.x = 0
    body.y = 0
    lookX = Qt.binding(function() { return mood === "thinking" ? 0.9 : mood === "question" ? -0.6 : 0 })
  }

  Item {
    id: art
    width: 24
    height: 24
    anchors.centerIn: parent
    scale: robot.size / 24

    Item {
      id: body
      width: 24
      height: 24
      transformOrigin: Item.Bottom

      // ---------- antenna, or a chef's hat while cooking ----------
      Rectangle {
        visible: robot.mood !== "cooking"
        x: 11.25; y: 3.5; width: 1.5; height: 3
        color: robot.ink
      }
      Rectangle {
        id: bulb
        visible: robot.mood !== "cooking"
        x: 10; y: 0.5; width: 4; height: 4; radius: 2
        color: robot.ink
      }

      Item {
        visible: robot.mood === "cooking"
        Rectangle { x: 6.5; y: 1; width: 5; height: 5; radius: 2.5; color: robot.ink }
        Rectangle { x: 9.5; y: -0.5; width: 5; height: 5; radius: 2.5; color: robot.ink }
        Rectangle { x: 12.5; y: 1; width: 5; height: 5; radius: 2.5; color: robot.ink }
        Rectangle { x: 8; y: 4; width: 8; height: 3; color: robot.ink }
      }

      // ---------- head ----------
      Rectangle {
        x: 3; y: 6.5; width: 18; height: 14; radius: 4
        color: "transparent"
        border.width: 2
        border.color: robot.ink
      }
      Rectangle { x: 0.5; y: 11; width: 2; height: 5; radius: 1; color: robot.ink }
      Rectangle { x: 21.5; y: 11; width: 2; height: 5; radius: 1; color: robot.ink }

      // ---------- eyes ----------
      Repeater {
        model: [9, 15]
        Item {
          required property real modelData
          x: modelData + robot.lookX
          y: 12.5 + robot.lookY

          // Open eye: a rounded block that squashes into a line to blink or sleep.
          Rectangle {
            visible: !robot.happy
            readonly property real full: robot.alarmed ? 3.8 : 3
            width: full
            height: Math.max(0.9, full * robot.lid * robot.blink)
            radius: Math.min(width, height) / 2
            x: -width / 2
            y: -height / 2
            color: robot.ink
          }

          // Happy eye: ^
          Item {
            visible: robot.happy
            Rectangle { x: -2; y: -0.2; width: 2.4; height: 1.3; radius: 0.6; rotation: -40; color: robot.ink }
            Rectangle { x: -0.4; y: -0.2; width: 2.4; height: 1.3; radius: 0.6; rotation: 40; color: robot.ink }
          }
        }
      }

      // Angry brows
      Rectangle { visible: robot.angry; x: 6.3; y: 9.4; width: 4.6; height: 1.5; radius: 0.5; rotation: 28; color: robot.ink }
      Rectangle { visible: robot.angry; x: 13.1; y: 9.4; width: 4.6; height: 1.5; radius: 0.5; rotation: -28; color: robot.ink }

      // ---------- mouth ----------
      // A plain line, a wide grin when happy, an "o" when alarmed, a zigzag when angry.
      Rectangle {
        visible: !robot.alarmed && !robot.angry && !robot.happy
        x: robot.asleep ? 10.5 : 9.5; y: 16.3
        width: robot.asleep ? 3 : 5; height: 1.4; radius: 0.7
        color: robot.ink
      }
      Item {
        visible: robot.happy
        Rectangle { x: 8; y: 15.6; width: 8; height: 2.4; radius: 1.2; color: robot.ink }
      }
      Rectangle {
        visible: robot.alarmed
        x: 10.6; y: 15.4; width: 2.8; height: 2.8; radius: 1.4
        color: "transparent"; border.width: 1.1; border.color: robot.ink
      }
      Item {
        visible: robot.angry
        Repeater {
          model: 4
          Rectangle {
            required property int index
            x: 8.4 + index * 1.9; y: 16.4
            width: 2.4; height: 1.2; radius: 0.4
            rotation: index % 2 ? -40 : 40
            color: robot.ink
          }
        }
      }
    }

    // ---------- extras around the head ----------

    // Zzz while asleep
    Repeater {
      model: robot.asleep ? 3 : 0
      Item {
        id: zee
        required property int index
        property real t: 0
        readonly property real zs: 2.4 + index * 0.8
        x: 19 + index * 2.4 + t * 1.5
        y: 4 - index * 3.2 - t * 2
        opacity: robot.animating ? Math.sin(Math.PI * t) : (index === 2 ? 1 : 0.6)
        width: zs; height: zs
        Rectangle { width: zee.zs; height: 0.9; color: robot.ink }
        Rectangle { y: zee.zs - 0.9; width: zee.zs; height: 0.9; color: robot.ink }
        Rectangle {
          width: Math.SQRT2 * zee.zs; height: 0.9
          x: (zee.zs - width) / 2; y: (zee.zs - 0.9) / 2
          rotation: -45; color: robot.ink
        }
        SequentialAnimation on t {
          running: robot.animating
          loops: Animation.Infinite
          PauseAnimation { duration: zee.index * 600 }
          NumberAnimation { from: 0; to: 1; duration: 1800 }
          PauseAnimation { duration: (2 - zee.index) * 600 }
        }
      }
    }

    // Thought dots while thinking
    Repeater {
      model: robot.mood === "thinking" ? 3 : 0
      Rectangle {
        id: dot
        required property int index
        x: 17 + index * 2.6; y: 3 - index * 1.6
        width: 1.4 + index * 0.4; height: width; radius: width / 2
        color: robot.ink
        opacity: robot.animating ? 0 : 1
        SequentialAnimation on opacity {
          running: robot.animating
          loops: Animation.Infinite
          PauseAnimation { duration: dot.index * 300 }
          NumberAnimation { from: 0; to: 1; duration: 200 }
          PauseAnimation { duration: 900 - dot.index * 300 }
          NumberAnimation { from: 1; to: 0; duration: 250 }
          PauseAnimation { duration: 250 }
        }
      }
    }

    // Steam off the pot while cooking, off the ears while angry
    Repeater {
      model: robot.mood === "cooking" ? [[19.5, 3], [2.5, 3]] : robot.angry ? [[0, 6], [22, 6]] : []
      Rectangle {
        id: puff
        required property var modelData
        required property int index
        property real t: robot.animating ? 0 : 0.5
        x: modelData[0] + Math.sin(t * Math.PI * 2) * 0.8
        y: modelData[1] - t * 5
        width: 2 + t * 1.5; height: width; radius: width / 2
        color: "transparent"
        border.width: 0.9; border.color: robot.ink
        opacity: 1 - t
        NumberAnimation on t {
          running: robot.animating
          loops: Animation.Infinite
          from: 0; to: 1
          duration: robot.angry ? 700 : 1500
        }
      }
    }

    // "!" while waiting for approval, "?" for a question
    Item {
      id: mark
      visible: robot.alarmed
      x: 20.5; y: -1
      width: 3; height: 8
      Rectangle { visible: robot.mood === "approval"; x: 0.6; width: 1.8; height: 5; radius: 0.9; color: robot.ink }
      Rectangle { visible: robot.mood === "approval"; x: 0.6; y: 6.1; width: 1.8; height: 1.8; radius: 0.9; color: robot.ink }
      Text {
        visible: robot.mood === "question"
        textFormat: Text.PlainText
        text: "?"
        y: -2.5
        color: robot.ink
        font.pixelSize: 10
        font.bold: true
      }
      SequentialAnimation on opacity {
        running: robot.animating && robot.alarmed
        loops: Animation.Infinite
        NumberAnimation { to: 0.25; duration: 350 }
        NumberAnimation { to: 1; duration: 350 }
      }
    }

    // Sparkles while celebrating
    Repeater {
      model: robot.happy ? [[0, 1], [20.5, 0]] : []
      Item {
        id: sparkle
        required property var modelData
        required property int index
        x: modelData[0]; y: modelData[1]
        width: 3.5; height: 3.5
        scale: robot.animating ? 0 : 1
        Rectangle { x: 1.35; width: 0.8; height: 3.5; color: robot.ink }
        Rectangle { y: 1.35; width: 3.5; height: 0.8; color: robot.ink }
        SequentialAnimation on scale {
          running: robot.animating
          loops: Animation.Infinite
          PauseAnimation { duration: sparkle.index * 450 }
          NumberAnimation { from: 0; to: 1; duration: 250; easing.type: Easing.OutCubic }
          NumberAnimation { from: 1; to: 0; duration: 350 }
          PauseAnimation { duration: 450 - sparkle.index * 450 + 300 }
        }
      }
    }
  }

  // ---------- whole-body motion ----------

  // Slow breathing while asleep
  SequentialAnimation {
    running: robot.animating && robot.asleep
    loops: Animation.Infinite
    NumberAnimation { target: body; property: "y"; to: 0.6; duration: 1400; easing.type: Easing.InOutSine }
    NumberAnimation { target: body; property: "y"; to: 0; duration: 1400; easing.type: Easing.InOutSine }
  }

  // Typing bob while coding
  SequentialAnimation {
    running: robot.animating && robot.mood === "coding"
    loops: Animation.Infinite
    NumberAnimation { target: body; property: "y"; to: 0.7; duration: 110 }
    NumberAnimation { target: body; property: "y"; to: 0; duration: 110 }
    PauseAnimation { duration: 90 }
  }

  // Gentle sway at the stove
  SequentialAnimation {
    running: robot.animating && robot.mood === "cooking"
    loops: Animation.Infinite
    NumberAnimation { target: body; property: "rotation"; to: 4; duration: 900; easing.type: Easing.InOutSine }
    NumberAnimation { target: body; property: "rotation"; to: -4; duration: 900; easing.type: Easing.InOutSine }
  }

  // Eyes sweep while searching
  SequentialAnimation {
    running: robot.animating && robot.mood === "searching"
    loops: Animation.Infinite
    NumberAnimation { target: robot; property: "lookX"; to: 1.3; duration: 500; easing.type: Easing.InOutSine }
    NumberAnimation { target: robot; property: "lookX"; to: -1.3; duration: 500; easing.type: Easing.InOutSine }
  }

  // Thinking: the antenna bulb pulses
  SequentialAnimation {
    running: robot.animating && robot.mood === "thinking"
    loops: Animation.Infinite
    onStopped: bulb.opacity = 1
    NumberAnimation { target: bulb; property: "opacity"; to: 0.3; duration: 500 }
    NumberAnimation { target: bulb; property: "opacity"; to: 1; duration: 500 }
  }

  // Dance: rock and bounce, then strike a dab pose
  SequentialAnimation {
    running: robot.animating && robot.happy
    loops: Animation.Infinite
    ParallelAnimation {
      NumberAnimation { target: body; property: "rotation"; to: -12; duration: 220; easing.type: Easing.OutCubic }
      NumberAnimation { target: body; property: "y"; to: -1.2; duration: 220; easing.type: Easing.OutCubic }
    }
    NumberAnimation { target: body; property: "y"; to: 0; duration: 160 }
    ParallelAnimation {
      NumberAnimation { target: body; property: "rotation"; to: 12; duration: 220; easing.type: Easing.OutCubic }
      NumberAnimation { target: body; property: "y"; to: -1.2; duration: 220; easing.type: Easing.OutCubic }
    }
    NumberAnimation { target: body; property: "y"; to: 0; duration: 160 }
    NumberAnimation { target: body; property: "rotation"; to: -24; duration: 140; easing.type: Easing.OutCubic }
    PauseAnimation { duration: 600 }
    NumberAnimation { target: body; property: "rotation"; to: 0; duration: 200 }
  }

  // Waiting on you: a little hop every second
  SequentialAnimation {
    running: robot.animating && robot.alarmed
    loops: Animation.Infinite
    NumberAnimation { target: body; property: "y"; to: -1.5; duration: 140; easing.type: Easing.OutCubic }
    NumberAnimation { target: body; property: "y"; to: 0; duration: 160; easing.type: Easing.InCubic }
    PauseAnimation { duration: 700 }
  }

  // Angry: shake in bursts
  SequentialAnimation {
    running: robot.animating && robot.angry
    loops: Animation.Infinite
    NumberAnimation { target: body; property: "x"; to: -0.9; duration: 50 }
    NumberAnimation { target: body; property: "x"; to: 0.9; duration: 50 }
    NumberAnimation { target: body; property: "x"; to: -0.9; duration: 50 }
    NumberAnimation { target: body; property: "x"; to: 0.9; duration: 50 }
    NumberAnimation { target: body; property: "x"; to: 0; duration: 50 }
    PauseAnimation { duration: 650 }
  }

  // Low power: every few seconds the robot browns out, flickers and comes back
  Timer {
    running: robot.animating && robot.lowPower
    repeat: true
    interval: 4000 + Math.random() * 5000
    onTriggered: {
      interval = 4000 + Math.random() * 5000
      flicker.restart()
    }
  }
  SequentialAnimation {
    id: flicker
    onStopped: art.opacity = 1
    NumberAnimation { target: art; property: "opacity"; to: 0.15; duration: 40 }
    NumberAnimation { target: art; property: "opacity"; to: 0.9; duration: 40 }
    NumberAnimation { target: art; property: "opacity"; to: 0.05; duration: 60 }
    PauseAnimation { duration: 180 }
    NumberAnimation { target: art; property: "opacity"; to: 0.7; duration: 30 }
    NumberAnimation { target: art; property: "opacity"; to: 0.2; duration: 50 }
    NumberAnimation { target: art; property: "opacity"; to: 1; duration: 120 }
  }

  // Blinking while awake
  Timer {
    running: robot.animating && !robot.asleep && !robot.happy
    repeat: true
    interval: 2600 + Math.random() * 2400
    onTriggered: {
      interval = 2600 + Math.random() * 2400
      blinkAnim.restart()
    }
  }
  SequentialAnimation {
    id: blinkAnim
    NumberAnimation { target: robot; property: "blink"; to: 0.1; duration: 70 }
    NumberAnimation { target: robot; property: "blink"; to: 1; duration: 90 }
  }
}
