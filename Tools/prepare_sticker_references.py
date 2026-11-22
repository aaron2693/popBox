"""Rebuild local logo crops from the attributed reference photo. Requires Pillow.
Usage: python prepare_sticker_references.py path/to/source.jpg
Photo URL and provenance: ../STICKER_REFERENCES.md
"""
from PIL import Image
from pathlib import Path
import json, sys, math
entries = {
'chase': [(638,310),(1017,287),(1064,626),(666,654)],
'glow': [(1184,501),(1438,444),(1510,666),(1240,717)],
'gamestop': [(65,650),(489,473),(579,644),(153,825)],
'hottopic': [(496,794),(942,730),(982,934),(518,998)],
'fye': [(1095,824),(1494,872),(1466,1120),(1056,1057)],
 'target': [(268,1040),(912,1134),(885,1310),(227,1207)]}
image = Image.open(sys.argv[1]).convert('RGB')
root = Path(__file__).resolve().parents[1] / 'PopBox/Assets.xcassets'
for name, p in entries.items():
    w, h = round(math.dist(p[0],p[1])), round(math.dist(p[0],p[3]))
    # Pillow QUAD: upper left, lower left, lower right, upper right.
    quad = sum((p[i] for i in [0,3,2,1]), ())
    result = image.transform((w,h),Image.Transform.QUAD,quad,Image.Resampling.BICUBIC)
    result.thumbnail((384,384))
    folder = root / f'sticker-{name}.imageset'
    folder.mkdir(parents=True,exist_ok=True)
    result.save(folder/'reference.png')
    (folder/'Contents.json').write_text(json.dumps({'images':[{'filename':'reference.png','idiom':'universal'}],'info':{'author':'xcode','version':1}}))
