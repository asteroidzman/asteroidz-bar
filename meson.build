project(
	'asteroidz-bar',
	['c', 'cpp'],
	version: '0.9.0',
	license: 'MIT',
	meson_version: '>=0.59.0',
	default_options: ['cpp_std=c++20'],
)

# The wallpaper.
#
# asteroidzbg is here rather than beside it because a shell that cannot set the
# wallpaper is not a shell -- and because the two are already coupled: the bar
# is what will offer the wallpaper menu, and the palette the bar draws itself
# with is generated FROM the wallpaper by matugen. One project, one package,
# one version.
#
# It is not a program any more. asteroidzbg is built here as a static library
# and linked into the QML plugin below, so the wallpaper goes up on the
# shell's own Wayland connection, in the shell's own process -- there is no
# second binary to launch, supervise or keep in step.
#
# What could not be rewritten in QML, and is the reason this code is still C:
# HDR. asteroidzbg tags its surface through wp_color_manager_v1 with BT.2020
# primaries and the PQ transfer function, and decodes 10-bit AVIF and JPEG XL
# to match (color-management.c, hdr-image.c). Qt exposes none of that.
wallpaper = subproject('asteroidzbg')
asteroidzbg_dep = wallpaper.get_variable('asteroidzbg_dep')

qmldir = get_option('datadir') / 'asteroidz-bar'
# The QML module's own directory, put on the import path by the launcher.
qmlplugindir = get_option('datadir') / 'asteroidz-bar' / 'qml' / 'Asteroidz' / 'Bar'

install_data(
	[
		'shell/shell.qml',
		'shell/qmldir',
		'shell/Bar.qml',
		'shell/Cfg.qml',
		'shell/Ipc.qml',
		'shell/Panel.qml',
		'shell/Pill.qml',
		'shell/MpdService.qml',
		'shell/MpdPanel.qml',
		'shell/MpdList.qml',
		'shell/Popover.qml',
		'shell/Popovers.qml',
		'shell/Section.qml',
		'shell/SectionWindow.qml',
		'shell/Icon.qml',
		'shell/Compositor.qml',
		'shell/Metrics.qml',
		'shell/BatteryService.qml',
		'shell/Wallpaper.qml',
		'shell/Location.qml',
		'shell/BarConfig.qml',
		'shell/NotificationService.qml',
		'shell/NotificationCard.qml',
		'shell/NotificationCentre.qml',
		'shell/CalendarPanel.qml',
		'shell/CalendarService.qml',
		'shell/ClipboardPanel.qml',
		'shell/ProcessPanel.qml',
		'shell/AgentsPanel.qml',
		'shell/AgentsService.qml',
		'shell/ClipboardService.qml',
		'shell/AudioPanel.qml',
		'shell/AudioDeviceRow.qml',
		'shell/NotificationPopups.qml',
		'shell/ToastWindow.qml',
		'shell/Logo.qml',
		'shell/IdleService.qml',
		'shell/LockScreen.qml',
		'shell/Launcher.qml',
		'shell/Frecency.qml',
		'shell/Arrange.qml',
		'shell/FormRow.qml',
		'shell/Picker.qml',
		'shell/Toggle.qml',
		'shell/Slider.qml',
		'shell/Field.qml',
		'shell/WhatsAppService.qml',
		'shell/HomeAssistant.qml',
		'shell/WeatherService.qml',
		'shell/WhatsAppPanel.qml',
	],
	install_dir: qmldir,
)

# Icons this shell owns.
#
# The compositor ships the bar's icon set (assets/bar-icons there, installed to
# /usr/share/asteroidz/bar-icons), which is right for the ones a bar and a
# compositor both have opinions about -- tags, layouts, the logo. An icon that
# exists only because a module here exists belongs with the module.
#
# Installed into the shell's own datadir, which needs no change to the search
# path: Cfg.iconDir ends with /usr/share, so `asteroidz-bar/clipboard.svg`
# resolves to /usr/share/asteroidz-bar/clipboard.svg through that last root.
install_data(
	['assets/clipboard.svg', 'assets/mpd.svg', 'assets/agents.svg',
	 'assets/whatsapp.svg',
	 'assets/fan.svg'],
	install_dir: qmldir,
)

# D-Bus activation for org.freedesktop.Notifications -- see the file's own
# header for why its Exec waits rather than starting anything.
#
# Deliberately NOT named org.freedesktop.Notifications.service: the file name
# is free-form and only the Name= inside it binds, so naming it after this
# package keeps it from colliding on disk with the KDE and GNOME files that
# claim the same bus name. Those do collide with each other in MEANING -- a
# system carrying two of them lets D-Bus pick, and on this desktop the KDE one
# is what answers today.
install_data(
	['dbus/org.asteroidz.Bar.Notifications.service'],
	install_dir: get_option('datadir') / 'dbus-1' / 'services',
)

install_data(
	[
		'shell/modules/qmldir',
		'shell/modules/Clock.qml',
		'shell/modules/ModuleLoader.qml',
		'shell/modules/Tags.qml',
		'shell/modules/Layout.qml',
		'shell/modules/Title.qml',
		'shell/modules/Metric.qml',
		'shell/modules/Battery.qml',
		'shell/modules/Network.qml',
		'shell/modules/Volume.qml',
		'shell/modules/Idle.qml',
		'shell/modules/Notify.qml',
		'shell/modules/Weather.qml',
		'shell/modules/Media.qml',
		'shell/modules/Spectrum.qml',
		'shell/modules/Tray.qml',
		'shell/modules/Custom.qml',
		'shell/modules/Power.qml',
		'shell/modules/Mpd.qml',
		'shell/modules/Clipboard.qml',
		'shell/modules/Agents.qml',
		'shell/modules/WhatsApp.qml',
		'shell/modules/Home.qml',
	],
	install_dir: qmldir / 'modules',
)

# The settings window.
#
# Its own directory because it is its own module: a qmldir is what lets a
# singleton be registered at all, and Schema and Settings are both singletons.
#
# A .qml file missing from this list still works from the source tree and
# vanishes when packaged -- the one failure mode that cannot be caught while
# developing -- so every file in shell/settings/ belongs here.
install_data(
	[
		'shell/settings/qmldir',
		'shell/settings/Settings.qml',
		'shell/settings/Schema.qml',
		'shell/settings/SettingsWindow.qml',
		'shell/settings/OptionRow.qml',
		'shell/settings/ColorField.qml',
		'shell/settings/SmallButton.qml',
		'shell/settings/DisplaysPage.qml',
		'shell/settings/WallpaperPage.qml',
		'shell/settings/ModulesPage.qml',
		'shell/settings/Rules.qml',
		'shell/settings/LayoutsPage.qml',
		'shell/settings/TagCard.qml',
		'shell/settings/RulesPage.qml',
		'shell/settings/BindsPage.qml',
		'shell/settings/RuleCard.qml',
		'shell/settings/BindCard.qml',
		'shell/settings/RuleFieldRow.qml',
		'shell/settings/Matugen.qml',
		'shell/settings/MatugenPage.qml',
		'shell/settings/DiscordPage.qml',
		'shell/settings/NotificationsPage.qml',
	],
	install_dir: qmldir / 'settings',
)

# ── the QML plugin ───────────────────────────────────────────────────────────
#
# `import Asteroidz.Bar` -- the two things QML cannot do: draw an HDR
# wallpaper (Backdrop) and ask whether a file exists (Paths).
#
# It is loaded through an import path the launcher sets, NOT installed into
# Qt's own qml directory. Writing into /usr/lib/qt6/qml would tie this package
# to a Qt version in a way that breaks silently on the next Qt rebuild, and
# would put a module nothing else can use where every Qt application looks.
qt6 = import('qt6')
# Network is here for the calendar: token refresh and the Google Calendar API
# are HTTPS, and QNetworkAccessManager is already in the process rather than
# being a curl subprocess per request.
qt6_dep = dependency('qt6', modules: ['Core', 'Gui', 'Qml', 'Quick', 'Network'])

# The calendar's credentials live in the Secret Service, which is where dcal
# put them -- so they are read rather than copied to a file, and they survive
# dcal being uninstalled because gnome-keyring owns them, not the package.
libsecret_dep = dependency('libsecret-1')
# Asked for by name here as well as through asteroidzbg: Paths::imageExtensions
# reports what the decoder can read, so the plugin includes its header directly
# rather than relying on a transitive dependency it does not declare.
gdkpixbuf_dep = dependency('gdk-pixbuf-2.0')

# Apple dynamic wallpapers: several images in one HEIC with a schedule saying
# which of them belongs to the time of day. libheif rather than gdk-pixbuf,
# because gdk-pixbuf only ever hands back the PRIMARY image -- which is exactly
# why such a file looks like an ordinary still.
heif_dep = dependency('libheif')
png_dep = dependency('libpng')

# Their own library, so gdk-pixbuf's include paths never reach the C++ side:
# with them on the same target Qt's `#define signals Q_SIGNALS` fails to
# compile.
imageformats_lib = static_library(
	'azbarimageformats',
	['plugin/imageformats.c', 'plugin/dynwall.c'],
	dependencies: [gdkpixbuf_dep, heif_dep, png_dep],
	pic: true,
)

# ext-data-control-v1, for the clipboard.
#
# The wallpaper's protocols are generated inside the asteroidzbg subproject
# because that is where they are spoken. This one is spoken by the C++ plugin
# directly, so it is generated here -- same scanner, same shape.
#
# ext-data-control rather than the older zwlr-data-control: asteroidz offers
# both, ext- is the standardised one, and "a privileged client watches every
# selection" is precisely what the protocol exists for.
wl_protos_dep = dependency('wayland-protocols', version: '>=1.41')
wl_scanner_dep = dependency('wayland-scanner', version: '>=1.14.91', native: true)
wl_scanner = find_program(wl_scanner_dep.get_variable('wayland_scanner'), native: true)
wl_protocol_root = wl_protos_dep.get_variable('pkgdatadir')

plugin_proto_code = generator(
	wl_scanner,
	output: '@BASENAME@-protocol.c',
	arguments: ['private-code', '@INPUT@', '@OUTPUT@'],
)
plugin_proto_header = generator(
	wl_scanner,
	output: '@BASENAME@-client-protocol.h',
	arguments: ['client-header', '@INPUT@', '@OUTPUT@'],
)

ext_data_control_xml = wl_protocol_root / 'staging/ext-data-control/ext-data-control-v1.xml'
plugin_protos = [
	plugin_proto_code.process(ext_data_control_xml),
	plugin_proto_header.process(ext_data_control_xml),
]

wayland_client_dep = dependency('wayland-client')

plugin_moc = qt6.preprocess(
	moc_headers: [
		'plugin/wallpaper.hpp',
		'plugin/dirwatcher.hpp',
		'plugin/paths.hpp',
		'plugin/windowicon.hpp',
		'plugin/clipboard.hpp',
		'plugin/calendar.hpp',
		'plugin/processes.hpp',
		'plugin/palette.hpp',
		'plugin/fontsync.hpp',
	],
	# plugin.cpp declares its class in the .cpp and ends with
	# `#include "plugin.moc"`, which is the form moc expects for a type that
	# has no header of its own.
	moc_sources: ['plugin/plugin.cpp'],
	dependencies: qt6_dep,
)

shared_module(
	'asteroidzbarplugin',
	[
		'plugin/plugin.cpp',
		'plugin/wallpaper.cpp',
		'plugin/dirwatcher.cpp',
		'plugin/paths.cpp',
		'plugin/windowicon.cpp',
		'plugin/opticalicon.cpp',
		'plugin/hdrthumb.cpp',
		'plugin/tonemap.cpp',
		'plugin/clipboard.cpp',
		'plugin/calendar.cpp',
		'plugin/processes.cpp',
		'plugin/palette.cpp',
		'plugin/fontsync.cpp',
		plugin_protos,
		plugin_moc,
	],
	dependencies: [qt6_dep, asteroidzbg_dep, wayland_client_dep, libsecret_dep],
	link_with: imageformats_lib,
	install: true,
	install_dir: qmlplugindir,
	# A QML plugin is dlopened by name from its qmldir; the lib prefix is
	# part of that name (`plugin asteroidzbarplugin` finds
	# libasteroidzbarplugin.so), so the default naming is what is wanted here.
	name_prefix: 'lib',
)

install_data('plugin/qmldir', install_dir: qmlplugindir)

# PAM, for the lock screen.
#
# Into /etc, absolutely: PAM reads its configuration from there and nowhere
# else, so a prefix-relative install would produce a lock screen that cannot
# authenticate and says so only at the moment somebody needs to get back in.
install_data(
	'assets/pam/asteroidz-bar',
	install_dir: get_option('sysconfdir') / 'pam.d',
	install_mode: 'rw-r--r--',
)

# The matugen template.
#
# Shipped rather than left to live only in somebody's ~/.config, which is where it
# was: the palette the whole desktop is themed from existed on exactly one machine
# and no installation produced it.
#
# Installed to /usr/share, NOT copied into ~/.config at install time. A package
# that wrote into a home directory would overwrite a template the user had tuned,
# and would do it on every upgrade. The Palette page seeds the user copy from this
# one the first time it is opened and the file is absent, which is the only moment
# where doing so cannot destroy anything.
install_data(
	['matugen/asteroidz-colors.kdl', 'matugen/README.md'],
	install_dir: get_option('datadir') / 'asteroidz-bar' / 'matugen',
)


# The plugins.
#
# They move here with the module that runs them: the protocol is the shell's
# now, and a plugin shipped by the compositor would be a package that installs
# scripts only another package can use.
install_data(
	[
		'plugins/asteroidz-bar-nordvpn',
		'plugins/asteroidz-bar-discord',
		'plugins/asteroidz-bar-reminders',
	],
	install_dir: get_option('bindir'),
	install_mode: 'rwxr-xr-x',
)

# Not a launcher -- an identity.
#
# asteroidz-bar-discord registers a global shortcut through the portal, and
# xdg-desktop-portal refuses GlobalShortcuts to a caller with no app id ("An app
# id is required"). The id it claims must resolve to a .desktop glib can load,
# whose Exec binary EXISTS -- glib returns NULL for a dangling one and the portal
# then answers "App info not found", so push-to-talk never binds and nothing else
# looks wrong. Installed beside the bridge so the two cannot drift apart.
install_data(
	'plugins/org.asteroidzman.DiscordPTT.desktop',
	install_dir: get_option('datadir') / 'applications',
)

# The launcher exists to pin Qt's DPI handling to the compositor's; see the
# script itself. The installed copy needs to know where the QML landed.
conf = configuration_data()
conf.set('SHELLDIR', get_option('prefix') / qmldir)

configure_file(
	input: 'bin/asteroidz-bar',
	output: 'asteroidz-bar',
	configuration: conf,
	format: 'cmake@',
	install: true,
	install_dir: get_option('bindir'),
	install_mode: 'rwxr-xr-x',
)

# Claude Code's hook for the agents tracker. Configured the same way and for the
# same reason as the launcher: it calls the running shell by its path, and the
# installed copy has to name the installed shell.
configure_file(
	input: 'bin/asteroidz-bar-agent-hook',
	output: 'asteroidz-bar-agent-hook',
	configuration: conf,
	format: 'cmake@',
	install: true,
	install_dir: get_option('bindir'),
	install_mode: 'rwxr-xr-x',
)

go = find_program('go')
whatsapp_dir = meson.current_source_dir() / 'whatsapp'
custom_target('asteroidz-whatsapp',
	input: ['whatsapp/main.go', 'whatsapp/go.mod', 'whatsapp/go.sum'],
	output: 'asteroidz-whatsapp',
	command: [go, '-C', whatsapp_dir, 'build', '-trimpath',
	          '-o', meson.current_build_dir() / 'asteroidz-whatsapp', '.'],
	install: true,
	install_dir: get_option('bindir'),
)

# ── tests ────────────────────────────────────────────────────────────────────
#
# Pure functions only. Anything needing a compositor, a bus or a running bar
# lives in contrib/*-test.sh, which is a different kind of slow.
test(
	'tonemap',
	executable(
		'test-tonemap',
		['tests/test_tonemap.cpp', 'plugin/tonemap.cpp'],
		dependencies: [qt6_dep],
		build_by_default: false,
	),
)

test(
	'opticalicon',
	executable(
		'test-opticalicon',
		['tests/test_opticalicon.cpp', 'plugin/opticalicon.cpp'],
		dependencies: [qt6_dep],
		build_by_default: false,
	),
)

test('whatsapp', go, args: ['-C', whatsapp_dir, 'test', '.'])
