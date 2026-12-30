#include "glyphs.h"
#include <QHash>
#include <QPainter>
#include <QSvgRenderer>

using namespace Qt::StringLiterals;

namespace {
const QHash<QString, QString> &shapes()
{
    static const QHash<QString, QString> s{
        {u"search"_s, u"M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM16 16l5 5"_s},
        {u"bell"_s, u"M6 16V11a6 6 0 0 1 12 0v5l2 2H4zM10 21h4"_s},
        {u"wifi"_s, u"M2 9a15 15 0 0 1 20 0M5.5 12.5a10 10 0 0 1 13 0M9 16a5 5 0 0 1 6 0M12 19.5h.01"_s},
        {u"wifi-off"_s, u"M2 9a15 15 0 0 1 6-3.6M12 5a15 15 0 0 1 10 4M9 16a5 5 0 0 1 6 0M12 19.5h.01M4 3l16 18"_s},
        {u"cable"_s, u"M4 5h16v10H4zM9 19h6M12 15v4"_s},
        {u"sound"_s, u"M4 9v6h4l5 4V5L8 9zM16.5 9a4 4 0 0 1 0 6M19 6.5a8 8 0 0 1 0 11"_s},
        {u"mute"_s, u"M4 9v6h4l5 4V5L8 9zM17 9.5l5 5M22 9.5l-5 5"_s},
        {u"sun"_s, u"M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.4 1.4M17.6 17.6L19 19M19 5l-1.4 1.4M6.4 17.6L5 19"_s},
        {u"sliders"_s, u"M4 7h9M17 7h3M4 17h3M11 17h9M15 4.5v5M9 14.5v5"_s},
        {u"grid"_s, u"M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z"_s},
        {u"lock"_s, u"M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3"_s},
        {u"shield-ask"_s, u"M12 3.5l7 2.6v5.4c0 4.3-2.9 7.4-7 9-4.1-1.6-7-4.7-7-9V6.1zM12 8.2v4.6M12 15.8h.01"_s},
        {u"back"_s, u"M15 5l-7 7 7 7"_s},
        {u"next"_s, u"M9 5l7 7-7 7"_s},
        {u"restart"_s, u"M20 12a8 8 0 1 1-2.5-5.8M20 4v4h-4"_s},
        {u"power"_s, u"M12 4v8M7 6.8a7.5 7.5 0 1 0 10 0"_s},
        {u"sleep"_s, u"M20 14.5A8.5 8.5 0 0 1 9.5 4a8.5 8.5 0 1 0 10.5 10.500z"_s},
        {u"minimize"_s, u"M6 18h12"_s},
        {u"maximize"_s, u"M5 5h14v14H5z"_s},
        {u"close"_s, u"M6 6l12 12M18 6L6 18"_s},
        {u"plus"_s, u"M12 5v14M5 12h14"_s},
        {u"check"_s, u"M5 12.5l4.500 4.500L19 7.500"_s},
        {u"trash"_s, u"M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"_s},
        {u"erase"_s, u"M9 6h11v12H9l-6-6zM12.5 9.5l5 5M17.5 9.5l-5 5"_s},
        {u"paint"_s, u"M12 3a9 9 0 1 0 0 18c1.5 0 2-1 1.5-2.2-.6-1.600.3-2.800 2-2.800H18a3 3 0 0 0 3-3c0-5.500-4-10-9-10zM7.5 11h.01M11 7.5h.01M15.5 8.5h.01"_s},
        {u"dock"_s, u"M3 5h18v14H3zM7 15.500h10"_s},
        {u"touchpad"_s, u"M4 5h16v14H4zM4 14h16M12 14v5"_s},
        {u"keyboard"_s, u"M3 7h18v11H3zM7 11h.01M11 11h.01M15 11h.01M8 14.500h8"_s},
        {u"info"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 11v5M12 8h.01"_s},
        {u"clock"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 7v5l3 2"_s},
        {u"usb"_s, u"M9 9h6v11H9zM10 4h4v5h-4z"_s},
        {u"up"_s, u"M12 20V5M5 12l7-7 7 7"_s},
        {u"down"_s, u"M12 4v12M6 11l6 6 6-6M5 21h14"_s},
        {u"home"_s, u"M4 11l8-7 8 7v9h-5v-6H9v6H4z"_s},
        {u"desktop"_s, u"M3 5h18v12H3zM8 21h8M12 17v4"_s},
        {u"files"_s, u"M3 6h6l2 2h10v11H3z"_s},
        {u"lines"_s, u"M5 6h14M5 12h14M5 18h9"_s},
        {u"music"_s, u"M9 18V5l11-2v13M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0zM20 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0z"_s},
        {u"picture"_s, u"M3 5h18v14H3zM3 16l5-5 4 4 3-3 6 6M15 9h.01"_s},
        {u"play"_s, u"M7 4l13 8-13 8z"_s},
        {u"pause"_s, u"M8 5v14M16 5v14"_s},
        {u"eject"_s, u"M5 15l7-9 7 9zM5 20h14"_s},
        {u"zip"_s, u"M6 3h12v18H6zM12 3v3M12 9v2M12 14v3"_s},
        {u"record"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 14a2 2 0 1 0 0-4 2 2 0 0 0 0 4z"_s},
        {u"crop"_s, u"M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"_s},
        {u"camera"_s, u"M4 8h3l1.500-2.500h7L17 8h3v11H4zM12 16.500a3.200 3.200 0 1 0 0-6.400 3.200 3.200 0 0 0 0 6.400z"_s},
        {u"video"_s, u"M3 7h12v10H3zM15 11l6-3.500v9L15 13z"_s},
        {u"window"_s, u"M3 5h18v14H3zM3 9h18"_s},
        {u"mic"_s, u"M12 15a3.500 3.500 0 0 0 3.500-3.500v-5a3.500 3.500 0 0 0-7 0v5A3.500 3.500 0 0 0 12 15zM5 11a7 7 0 0 0 14 0M12 18v3"_s},
        {u"full"_s, u"M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"_s},
        {u"save"_s, u"M5 4h11l4 4v12H4V4zM8 4v5h7V4M8 20v-6h8v6"_s},
        {u"banner"_s, u"M3 4h18v10H3zM3 18h5M10 18h5M17 18h4"_s},
        {u"news"_s, u"M4 10v4h3l9 5V5L7 10zM19 9.500a3.500 3.500 0 0 1 0 5M7 14l1.500 6h2.500l-1-4.500"_s},
        {u"chart"_s, u"M4 4v16h16M8 16v-4M12 16V8M16 16v-6"_s},
        {u"book"_s, u"M12 6.500C10 5 7 4.500 3 5v14c4-.5 7 0 9 1.500 2-1.500 5-2 9-1.500V5c-4-.5-7 0-9 1.500zM12 6.500v14"_s},
        {u"film"_s, u"M4 4h16v16H4zM8 4v16M16 4v16M4 9h4M4 15h4M16 9h4M16 15h4"_s},
        {u"upload"_s, u"M12 16V4M7 9l5-5 5 5M4 16v4h16v-4"_s},
        {u"live"_s, u"M12 13a1 1 0 1 0 0-2 1 1 0 0 0 0 2zM8.5 8.500a5 5 0 0 0 0 7M15.5 8.500a5 5 0 0 1 0 7M5.500 5.500a9.200 9.200 0 0 0 0 13M18.500 5.500a9.200 9.200 0 0 1 0 13"_s},
        {u"script"_s, u"M6 3h9l4 4v14H6zM14 3v5h5M9 12h7M9 16h7"_s},
        {u"place"_s, u"M12 21s7-6.500 7-11.500a7 7 0 0 0-14 0C5 14.500 12 21 12 21zM12 12a2.500 2.500 0 1 0 0-5 2.500 2.500 0 0 0 0 5z"_s},
        {u"edit"_s, u"M4 20h4L19 9l-4-4L4 16zM13 7l4 4"_s},
        {u"person"_s, u"M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4.500 21a7.500 7.500 0 0 1 15 0"_s},
        {u"warn"_s, u"M12 4l9 16H3zM12 10v4M12 17h.01"_s},
        {u"motion"_s, u"M9 6h11v12H9zM5 8v8M2 10v4"_s},
        {u"hotspot"_s, u"M12 14a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM8 16a5.6 5.6 0 0 1 0-8M16 8a5.6 5.600 0 0 1 0 8M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14"_s},
        {u"half"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 3v18M15 6v12M18 9v6"_s},
        {u"warm"_s, u"M4 17h16M12 13a4 4 0 0 0-4 4M12 13a4 4 0 0 1 4 4M12 6v3M5 10l2 2M19 10l-2 2M8 21h8"_s},
        {u"bolt"_s, u"M13 3L5 14h6l-1 7 8-11h-6z"_s},
        {u"contrast"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 3v18"_s},
        {u"zoom"_s, u"M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM16 16l5 5M11 8v6M8 11h6"_s},
        {u"voice"_s, u"M4 10v4M8 7v10M12 4v16M16 8v8M20 10v4"_s},
        {u"minus"_s, u"M5 12h14"_s},
        {u"previous"_s, u"M18 5l-10 7 10 7zM5 5v14"_s},
        {u"skip"_s, u"M6 5l10 7-10 7zM19 5v14"_s},
        {u"screen"_s, u"M3 5h18v12H3zM9 21h6"_s},
        {u"pin"_s, u"M9 4h6l-1 6 3 3H7l3-3zM12 13v7"_s},
        {u"clipboard"_s, u"M8 4h8v4H8zM8 6H5v15h14V6h-3M9 12h6M9 16h4"_s},
        {u"plug"_s, u"M9 3v5M15 3v5M7 8h10v3a5 5 0 0 1-10 0zM12 16v5"_s},
        {u"pulse"_s, u"M3 12h4l3-8 4 16 3-8h4"_s},
        {u"pin"_s, u"M9 3h6l-1 6 4 4H6l4-4zM12 13v8"_s},
        {u"tick"_s, u"M4 5h16v14H4zM8 12l3 3 5-6"_s},
        {u"alarm"_s, u"M12 20.500a7.500 7.500 0 1 0 0-15 7.500 7.500 0 0 0 0 15zM12 9v4l2.500 2M4 6l3-3M20 6l-3-3"_s},
        {u"timer"_s, u"M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 9v4M9.500 2h5"_s},
        {u"calendar"_s, u"M4 6h16v14H4zM4 10.500h16M8 3v4M16 3v4"_s},
        {u"help"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.500 9.500a2.500 2.500 0 1 1 3.500 2.300c-.7.300-1 .8-1 1.700M12 16.500h.01"_s},
        {u"font"_s, u"M5 20l6-16h2l6 16M7.500 14h9"_s},
        {u"mail"_s, u"M3 5h18v14H3zM3 6.500l9 7 9-7"_s},
        {u"send"_s, u"M21 3L10 14M21 3l-7 18-4-7-7-4z"_s},
        {u"star"_s, u"M12 3.500l2.600 5.500 6 .8-4.400 4.200 1.100 6-5.300-3-5.300 3 1.100-6L3.400 9.800l6-.8z"_s},
        {u"reply"_s, u"M10 5l-6 6 6 6M4 11h9c4 0 7 3 7 7"_s},
        {u"attach"_s, u"M19 11l-7.500 7.500a4.500 4.500 0 0 1-6.400-6.400L13 4.200a3 3 0 0 1 4.300 4.300l-7.800 7.800a1.500 1.500 0 0 1-2.100-2.100L14.500 7"_s},
        {u"drive"_s, u"M4 13h16v6H4zM4 13l3-8h10l3 8M16.500 16h.01"_s},
        {u"edit"_s, u"M4 20l1-4L16.500 4.500l3 3L8 19z"_s},
        {u"side"_s, u"M3 5h18v14H3zM9 5v14"_s},
        {u"rise"_s, u"M6 15l6-6 6 6"_s},
        {u"less"_s, u"M6 9l6 6 6-6"_s},
        {u"inbox"_s, u"M3 13l3-8h12l3 8v6H3zM3 13h5l1.500 2.500h5L16 13h5"_s},
        {u"archive"_s, u"M3 4h18v5H3zM5 9v11h14V9M10 13h4"_s},
        {u"flip"_s, u"M4 12a8 8 0 0 1 14-5.300M20 12a8 8 0 0 1-14 5.300M18 2.500v4.200h-4.200M6 21.500v-4.200h4.200"_s},
        {u"gear"_s, u"M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM12 2.500v3M12 18.500v3M2.500 12h3M18.500 12h3M5.300 5.300l2.100 2.100M16.600 16.600l2.100 2.100M18.700 5.300l-2.100 2.100M7.400 16.600l-2.100 2.100"_s},
        {u"people"_s, u"M9 11.500a3.500 3.500 0 1 0 0-7 3.500 3.500 0 0 0 0 7zM2.500 20c.5-3.500 3-5 6.500-5s6 1.500 6.500 5M16 5a3.500 3.500 0 0 1 0 6.500M18 15.300c2 .7 3.200 2.200 3.500 4.700"_s},
        {u"calc"_s, u"M5 3h14v18H5zM8.500 7.500h7M9 12h.01M12 12h.01M15 12h.01M9 16.500h.01M12 16.500h.01M15 16.500h.01"_s},
        {u"code"_s, u"M4 5h16v14H4zM8 10l3 2.500L8 15M13 15h3.500"_s},
        {u"text"_s, u"M5 19L11.500 5h1L19 19M7.500 14h9"_s},
        {u"disk"_s, u"M4 6c0-1.700 3.600-3 8-3s8 1.300 8 3-3.600 3-8 3-8-1.300-8-3zM4 6v12c0 1.700 3.600 3 8 3s8-1.300 8-3V6M4 12c0 1.700 3.600 3 8 3s8-1.300 8-3"_s},
        {u"chip"_s, u"M7 7h10v10H7zM10 3.500V7M14 3.500V7M10 17v3.500M14 17v3.500M3.500 10H7M3.500 14H7M17 10h3.500M17 14h3.500"_s},
        {u"bluetooth"_s, u"M7 7.500l10 9L12 21V3l5 4.500-10 9"_s},
        {u"mouse"_s, u"M12 21a6 6 0 0 1-6-6V9a6 6 0 0 1 12 0v6a6 6 0 0 1-6 6zM12 7v4"_s},
        {u"printer"_s, u"M7 8V3h10v5M7 17H4V8h16v9h-3M7 14h10v7H7z"_s},
        {u"globe"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM3 12h18M12 3c3 3 3.500 6 3.500 9s-.5 6-3.500 9c-3-3-3.500-6-3.500-9s.5-6 3.500-9z"_s},
        {u"access"_s, u"M12 5.500a1.500 1.500 0 1 0 0-3 1.500 1.500 0 0 0 0 3zM4.500 8.500L10 10v4.500L8 21.500M19.500 8.500L14 10v4.500l2 7M10 10h4"_s},
        {u"bar"_s, u"M3 5h18v14H3zM3 9.500h18"_s},
        {u"windows"_s, u"M8 4h12v11H8zM4 9v11h12"_s},
        {u"eye"_s, u"M2.500 12S6 5.500 12 5.500 21.500 12 21.500 12 18 18.500 12 18.500 2.500 12 2.500 12zM12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z"_s},
        {u"undo"_s, u"M8 5L4 9l4 4M4 9h10a6 6 0 0 1 0 12h-4"_s},
        {u"rocket"_s, u"M12 3c4 3 5 7 5 11l-2 3H9l-2-3c0-4 1-8 5-11zM12 11h.01M9 17l-2 4M15 17l2 4"_s},
        {u"list"_s, u"M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01"_s},
        {u"laptop"_s, u"M5 5h14v10H5zM2.500 19h19"_s},
        {u"phone"_s, u"M7 2.500h10v19H7zM11 18.500h2"_s},
        {u"headphones"_s, u"M4 15v-3a8 8 0 0 1 16 0v3M4 14h3v6H4zM17 14h3v6h-3z"_s},
        {u"game"_s, u"M7 8h10a4.500 4.500 0 0 1 4 6l-1 4-4-3H8l-4 3-1-4a4.500 4.500 0 0 1 4-6zM8 11v3M6.500 12.500h3M16 12h.01"_s},
        {u"more"_s, u"M5 12h.01M12 12h.01M19 12h.01"_s},
        {u"moon"_s, u"M20 14.500A8.500 8.500 0 0 1 9.500 4a8.500 8.500 0 1 0 10.500 10.500z"_s},
        {u"plane"_s, u"M3 13l18-9-6 17-3-7zM12 14l9-10"_s},
        {u"battery"_s, u"M3 8h15v8H3zM21 11v2M6 11v2M9 11v2"_s},
        {u"shield"_s, u"M12 3l8 3v6c0 5-3.500 8-8 9.500C7.500 20 4 17 4 12V6z"_s},
        {u"phone-call"_s, u"M6 3.500h3l1.500 4.500-2 1.500a12 12 0 0 0 6 6l1.500-2 4.500 1.500v3a2.500 2.500 0 0 1-2.800 2.500A17 17 0 0 1 3.500 6.300 2.500 2.500 0 0 1 6 3.500z"_s},
        {u"hangup"_s, u"M3 14.500c5-5 13-5 18 0l-2 2.500-4-1.500v-2.800a13 13 0 0 0-6 0v2.800L5 17z"_s},
        {u"mic-off"_s, u"M8.500 8.500v3a3.500 3.500 0 0 0 5.500 2.900M15.500 11V6.500a3.500 3.500 0 0 0-6.800-1.100M5 11a7 7 0 0 0 11 5.700M19 11a7 7 0 0 1-.6 2.800M12 18v3M4 3l16 18"_s},
        {u"video-off"_s, u"M8.500 7H15v6M15 11l6-3.500v9L17.500 14.500M13.500 17H3V7h1.500M4 3l16 18"_s},
        {u"thumb"_s, u"M8 11l4-7.500c1.700 0 2.500 1.200 2.200 2.800L13.500 9.500h5a2 2 0 0 1 2 2.400l-1.300 6.500a2 2 0 0 1-2 1.600H8zM8 11H4v9h4"_s},
        {u"heart"_s, u"M12 20S4 15 4 9.300A4.300 4.300 0 0 1 12 7a4.300 4.300 0 0 1 8 2.300C20 15 12 20 12 20z"_s},
        {u"laugh"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM7.500 13h9a4.500 4.500 0 0 1-9 0zM9 9h.01M15 9h.01"_s},
        {u"smile"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM8 14a4.800 4.800 0 0 0 8 0M9 9.500h.01M15 9.500h.01"_s},
        {u"ask"_s, u"M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9.500 9.500a2.500 2.500 0 1 1 3.700 2.200c-.8.400-1.200.900-1.200 1.800M12 16.500h.01"_s},
        {u"reply"_s, u"M9 6l-5 5 5 5M4 11h9a7 7 0 0 1 7 7"_s},
        {u"arrow-down"_s, u"M12 4v15M5 12l7 7 7-7"_s},
        {u"help"_s, u"M5 4l5.500 15 2.300-6.200L19 10.500zM13 13l6 6"_s},
        {u"message"_s, u"M4 5h16v11H11l-5 4v-4H4zM8 9.500h8M8 12.500h5"_s},
        {u"share"_s, u"M3 5h18v12H3zM9 21h6M12 14V8.500M9.500 10.500L12 8l2.500 2.500"_s},
    };
    return s;
}
}

bool Glyphs::has(const QString &name) { return shapes().contains(name); }

QImage Glyphs::requestImage(const QString &id, QSize *size, const QSize &requested)
{
    const QString name = id.section(u'/', 0, 0), color = id.section(u'/', 1, 1);
    const int side = requested.width() > 0 ? requested.width() : 24;
    QImage img(side, side, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    if (size)
        *size = img.size();
    const QString svg = u"<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 24 24\"><path fill=\"none\" stroke=\"#%1\" "
                        "stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" d=\"%2\"/></svg>"_s
                            .arg(color, shapes().value(name));
    QSvgRenderer r(svg.toUtf8());
    QPainter p(&img);
    r.render(&p);
    return img;
}
