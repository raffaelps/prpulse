# dmgbuild settings for the PR Pulse installer (see scripts/create-dmg.sh).
# dmgbuild writes the Finder layout (.DS_Store) directly, so the styled window also
# works on headless CI runners where Finder scripting is unavailable.
import os.path

app = defines["app"]  # noqa: F821 (provided by dmgbuild)
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) if "__file__" in globals() else os.getcwd()

format = "UDZO"
files = [(app, "PR Pulse.app")]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(root, "Resources/AppIcon.icns")
background = os.path.join(root, "Resources/dmg-background.tiff")
hide_extensions = ["PR Pulse.app"]

# Same geometry as the kiro-usage installer and scripts/make-dmg-background.swift.
window_rect = ((200, 140), (660, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {"PR Pulse.app": (170, 190), "Applications": (490, 190)}
