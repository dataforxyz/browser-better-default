pragma Singleton
import QtCore

Settings {
    location: StandardPaths.writableLocation(StandardPaths.ConfigLocation)
        + "/browser-picker/bar.ini"
    property bool showBarIcon: false
}
