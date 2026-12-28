import os
stage = defines["stage"]
name = defines["app"]
files = [os.path.join(stage, "root", entry) for entry in [name, "README.rtf"]]
symlinks = {"Applications": "/Applications"}
background = os.path.join(stage, "install.png")
icon_locations = {name: (196, 135), "Applications": (624, 135), "README.rtf": (196, 383)}
# Reserve 68 pt above and 58 pt below when Finder restores all bars.
window_rect = ((120, 120), (820, 510 + 68 + 58))
icon_size = 112
text_size = 14
format = "UDZO"
filesystem = "HFS+"
