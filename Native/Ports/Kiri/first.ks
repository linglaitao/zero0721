*start|Observatory
@cm
@macro name=bg
@image layer=base page=fore storage=%storage visible=true
@endmacro
@macro name=ch
@image layer=0 page=fore storage=%storage left=438 top=18 visible=true
@endmacro
@bg storage=night.jpg
@ch storage=contact.png
@playse storage=contact.ogg
@eval exp="f.clock = 23"
@eval exp="Debug.message('ZERO_KAG_CLOCK=' + f.clock)"
The last signal arrived at [emb exp="f.clock"]:59.[r]
[link target=*wait]Wait for the morning[endlink][r]
[link target=*send]Send an answer[endlink]
[s]
*wait|Morning
@cm
@eval exp="f.clock = 6"
@bg storage=dawn.jpg
@eval exp="Debug.message('ZERO_KAG_DAWN=' + f.clock)"
The observatory wakes at [emb exp="f.clock"]:00.[p]
@jump target=*start
*send|Signal
@cm
@playse storage=contact.ogg
@eval exp="Debug.message('ZERO_KAG_SIGNAL=' + f.clock)"
One flash crosses the valley.[p]
@jump target=*start
