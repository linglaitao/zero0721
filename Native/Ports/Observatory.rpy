# Original free test story. Audio and backgrounds come from Catalog/midnight.zip.
define config.name = "After Midnight"
define config.version = "1.0"
define config.screen_width = 1280
define config.screen_height = 720
define config.save_directory = "ZeroObservatory"
define config.default_text_cps = 0
define config.developer = False

style default:
    font "font.ttf"
    size 36
    color "#ffffff"
    outlines [(2, "#092038", 0, 1)]

screen say(who, what):
    window:
        id "window"
        xfill True
        yalign 1.0
        ysize 180
        padding (60, 38)
        background "#09182aba"
        text what id "what"

screen choice(items):
    vbox:
        align (0.5, 0.5)
        spacing 18
        for item in items:
            textbutton item.caption action item.action:
                background "#112238e0"
                hover_background "#2b548e"
                xsize 500
                padding (24, 16)

screen quick_menu():
    hbox:
        align (0.98, 0.03)
        spacing 28
        textbutton "Save" action QuickSave()
        textbutton "Load" action QuickLoad(confirm=False)
init python:
    config.overlay_screens.append("quick_menu")
    config.underlay.append(renpy.Keymap(K_F5=QuickSave(), K_F9=QuickLoad(confirm=False)))

image observatory = "bg/night.jpg"
image dawn = "bg/dawn.jpg"
default route = ""
label main_menu:
    return

label start:
    scene observatory
    play sound "se/contact.ogg"
    "At 23:59, the telescope caught one last pulse."
    menu:
        "Wait for sunrise":
            $ route = "dawn"
            scene dawn with dissolve
            "At dawn the signal faded. The sky was quiet again."
        "Send an answer":
            $ route = "echo"
            play sound "se/contact.ogg"
            "Our answer crossed the valley. Another flash came back."
    jump start
