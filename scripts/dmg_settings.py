# Settings file for dmgbuild (loaded from scripts/dmg_settings.py, not stdin).
import os

app_bundle = os.environ["APP_BUNDLE"]
bg_image = os.environ.get("BG_IMAGE", "")
vol_icon = os.environ.get("VOL_ICON", "")

format = "UDZO"
filesystem = "HFS+"

files = [app_bundle]
symlinks = {"Applications": "/Applications"}

# Window and layout settings (window 660x420 matches background.png)
window_rect = ((200, 120), (660, 420))
default_view = "icon-view"
icon_size = 112
text_size = 13

if bg_image and os.path.exists(bg_image):
    background = bg_image
if vol_icon and os.path.exists(vol_icon):
    icon = vol_icon

# Icon centers (x, y from top-left of 660x420 window)
icon_locations = {
    "KeyThock.app": (162, 205),
    "Applications": (498, 205),
}

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
