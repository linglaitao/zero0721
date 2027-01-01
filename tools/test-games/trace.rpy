# Simulator fixture only. Use Ren'Py's own audio clock and control flow.
init python:
    def zero_evidence(kind, value):
        import os
        os.makedirs(config.savedir, exist_ok=True)
        with open(os.path.join(config.savedir, "renpy." + kind), "w") as stream:
            stream.write(str(value))

    def zero_sound_probe():
        pos = renpy.music.get_pos(channel="sound")
        if pos is not None and pos > 0.02:
            zero_evidence("sound-pos", pos)
            renpy.music.stop(channel="sound", fadeout=0)

    config.periodic_callbacks.append(zero_sound_probe)

    def zero_loaded():
        zero_evidence("loaded", "restored")

    config.after_load_callbacks.append(zero_loaded)
