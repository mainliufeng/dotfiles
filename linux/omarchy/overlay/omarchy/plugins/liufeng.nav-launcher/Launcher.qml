import "." as Local
import QtQuick
Local.AppGrid {
  property var shell: null
  appLibrary: shell ? shell.appLibrary : null
}
