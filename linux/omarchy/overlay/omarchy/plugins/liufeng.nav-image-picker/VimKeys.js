// Menu-local Vim aliases. Bare letters and mixed modifier chords stay native.
function direction(event, qt) {
  if (event.modifiers !== qt.ControlModifier) return event.key
  switch (event.key) {
    case qt.Key_H: return qt.Key_Left
    case qt.Key_J: return qt.Key_Down
    case qt.Key_K: return qt.Key_Up
    case qt.Key_L: return qt.Key_Right
    default: return event.key
  }
}
