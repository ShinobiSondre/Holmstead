# Music made in code

`windward_strings.py` composes "Windward Strings" (an original piece: a plucked lute (synthesised in `lute.py`), ocarina, flute, violin, strings and harp, 3/4 at 72 bpm, 80 s, loops seamlessly) and renders it with the free GeneralUser GS SoundFont (https://github.com/mrbumpy409/GeneralUser-GS, free for commercial use).

    pip install pyfluidsynth   # needs libfluidsynth
    python3 windward_strings.py GeneralUser-GS.sf2 out.npy 0.75   # last number: lute loudness
    # then write out.npy as wav and: ffmpeg -i out.wav -af loudnorm=I=-18:TP=-1.5 -c:a aac -b:a 160k windward_strings.m4a
