#!/bin/bash
# drawer.sh <set letter> <file> <atlas>: compute the shade of one drawer and pack it
cd "$(dirname "$0")"; B=/Applications/Blender.app/Contents/MacOS/Blender; PY=$(ls /Applications/Blender.app/Contents/Resources/*/python/bin/python3* | head -1); M=../../public/living/models
SET=$1 nice -n 8 $B -b --factory-startup -P props.py -- "$PWD" > d$1.log 2>&1; grep -E "Error" d$1.log; N=$(sed -n 's/^DONE //p' d$1.log); echo "$N"
$PY pack.py $2.bin $2.webp $3 $N | tail -1 && gzip -9 -n -c $2.bin > $M/$2.bin.gz && cp $2.webp $M/ && ls -la $M/$2.* | awk '{print $5,$9}'
