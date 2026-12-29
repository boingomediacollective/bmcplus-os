import QtQuick
// Holds windows. A window inside an Item waits for that Item's own window, which never comes.
QtObject { default property list<QtObject> parts }
