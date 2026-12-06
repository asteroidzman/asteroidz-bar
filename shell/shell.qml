// asteroidz-bar: the asteroidz shell, out of the compositor.
//
// One bar per output, plus the wallpaper. Started by the compositor's autostart
// or by hand:
//
//     qs -p /usr/share/asteroidz-bar/shell.qml
//
// The compositor is reached over its own IPC socket, whose path it exports as
// ASTEROIDZ_INSTANCE_SIGNATURE. Without it the shell still runs -- with
// defaults and no compositor state -- because being able to start this under
// any compositor is what makes it developable without logging out.

import Quickshell
import QtQuick
import Asteroidz.Bar
import "."

ShellRoot {
    id: root

    Component.onCompleted: {
        // Touching the singleton is what creates it. A Singleton nothing ever
        // refers to is never instantiated, and the wallpaper would simply
        // never start -- silently, because there is nothing to fail.
        //
        // The property has to be one that EXISTS. This read `Wallpaper.binary`
        // until qmllint noticed: `binary` was added in 6f68564, when the shell
        // still launched asteroidzbg as a separate program, and removed in
        // 6cb1d65 when the shell took over drawing in its own process. The
        // touch line was not updated with it, and kept working purely by
        // accident -- resolving the identifier is what constructs the
        // singleton, so the failed lookup afterwards cost nothing, which is
        // why nothing caught it for so long.
        void Wallpaper.path;
        // Same for the idle service, which is a set of timers and no pixels at
        // all -- exactly the shape of thing that goes missing without a
        // reference. It does nothing until `bar { idle { enable true } }`.
        void IdleService.enabled;
        // And the lock screen, which is an IpcHandler and a WlSessionLock that
        // is not locked -- no pixels at all until something asks for it. The
        // idle service reaches it too, but only on a timeout that may never
        // come, and `ipc call lock lock` has to work on a desktop that has
        // been busy all day.
        void LockScreen.active;
        // And the launcher, which is the same shape again: an IpcHandler and a
        // window that does not exist until a bind asks for it.
        void Launcher.open;
        // And the notification server. This shell IS
        // org.freedesktop.Notifications -- a singleton nothing refers to is
        // never constructed, so without this the bus name would simply never
        // be taken and every notification on the desktop would go nowhere.
        void NotificationService.count;
        // And the calendar's command surface, which is nothing but an
        // IpcHandler -- so if it is never constructed, `ipc call calendar
        // authorize` simply reports an unknown target, with nothing anywhere
        // to suggest why. The panel refers to the C++ Calendar singleton, not
        // to this one, so there is no other reference to rely on.
        void CalendarService.objectName;
        // And the agents tracker, which Claude Code's hooks call through `ipc
        // call agents report` whether or not its pill is on any bar -- an
        // agent that started while the pill was not placed should still be
        // there once it is.
        void AgentsService.count;
        // One font setting, pushed to the toolkits that each keep their own.
        //
        // `theme { font }` is where a font is chosen, and nothing else on the
        // desktop reads it: GTK has settings.ini, GTK under a portal has
        // gsettings, Qt has qt6ct's file. Before this they simply disagreed --
        // four sources, four answers.
        fontSync.push();
        if (!Ipc.connected)
            console.warn("asteroidz-bar: ASTEROIDZ_INSTANCE_SIGNATURE not set;"
                         + " running with defaults and no compositor state");
    }

    // Re-pushed whenever the compositor's font changes, not only at startup:
    // a config reload is exactly when someone has just edited it.
    Connections {
        id: fontSync
        target: Cfg
        function onFontDescChanged() { fontSync.push(); }
        function push() {
            if (Cfg.fontDesc !== "")
                FontSync.apply(Cfg.fontDesc);
        }
    }

    Variants {
        model: Quickshell.screens

        Bar {}
    }

    // The toasts, one overlay per screen. Separate from the bar because a
    // notification is not part of the strip: it arrives without anybody
    // clicking anything, and it must not reserve space or take the keyboard.
    Variants {
        model: Quickshell.screens

        NotificationPopups {}
    }
}
