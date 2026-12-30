#!/bin/sh
# OBS with one source, the phone camera, the way "Video Capture Device" sets it up.
cam=/dev/$(grep -l 'Phone camera' /sys/class/video4linux/*/name | cut -d/ -f5)
c=~/.config/obs-studio; mkdir -p $c/basic/scenes $c/basic/profiles/Phones
for f in global.ini user.ini; do printf '[General]\nFirstRun=true\nInfoIncrement=99\n[Basic]\nProfile=Phones\nProfileDir=Phones\nSceneCollection=Phones\nSceneCollectionFile=Phones\n' > $c/$f; done
printf '[General]\nName=Phones\n' > $c/basic/profiles/Phones/basic.ini
cat > $c/basic/scenes/Phones.json <<J
{"name":"Phones","current_scene":"Scene","current_program_scene":"Scene","scene_order":[{"name":"Scene"}],"sources":[
{"id":"v4l2_input","name":"Phone camera","settings":{"device_id":"$cam"},"enabled":true},
{"id":"scene","name":"Scene","settings":{"id_counter":1,"custom_size":false,"items":[{"name":"Phone camera","id":1,"visible":true,"locked":false,"rot":0.0,"align":5,"bounds_type":0,"pos":{"x":0.0,"y":0.0},"scale":{"x":1.5,"y":1.5}}]}}]}
J
exec obs --disable-shutdown-check --disable-updater
