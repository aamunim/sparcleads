# Builds android/core-ui/.../AtIcons.kt from Lucide SVGs. Run in a folder holding an unpacked
# `npm pack lucide-static` (package/icons/*.svg): python3 icons.py house,users,phone,... > AtIcons.kt
import re,sys,os
names=sys.argv[1].split(',')
def attrs(s): return dict(re.findall(r'([\w-]+)="([^"]*)"',s))
out=[]
for n in names:
    f=f'package/icons/{n}.svg'
    if not os.path.exists(f): print('MISSING',n,file=sys.stderr); continue
    svg=open(f).read()
    ds=[]
    for tag,body in re.findall(r'<(path|circle|rect|line|polyline|polygon|ellipse)\b([^>]*)/?>',svg):
        a=attrs(body)
        if tag=='path': ds.append(a['d'])
        elif tag=='circle':
            cx,cy,r=float(a['cx']),float(a['cy']),float(a['r'])
            ds.append(f"M{cx-r} {cy}a{r} {r} 0 1 0 {2*r} 0a{r} {r} 0 1 0 {-2*r} 0")
        elif tag=='ellipse':
            cx,cy,rx,ry=[float(a[k]) for k in('cx','cy','rx','ry')]
            ds.append(f"M{cx-rx} {cy}a{rx} {ry} 0 1 0 {2*rx} 0a{rx} {ry} 0 1 0 {-2*rx} 0")
        elif tag=='line': ds.append(f"M{a['x1']} {a['y1']}L{a['x2']} {a['y2']}")
        elif tag in('polyline','polygon'):
            n=re.findall(r'-?[\d.]+',a['points']); p=[f'{n[i]} {n[i+1]}' for i in range(0,len(n),2)]; d='M'+' L'.join(p)
            ds.append(d+('Z' if tag=='polygon' else ''))
        elif tag=='rect':
            x,y,w,h=[float(a.get(k,0)) for k in('x','y','width','height')]
            rx=float(a.get('rx',a.get('ry',0))); ry=float(a.get('ry',rx))
            if rx==0: ds.append(f"M{x} {y}h{w}v{h}h{-w}Z")
            else: ds.append(f"M{x+rx} {y}h{w-2*rx}a{rx} {ry} 0 0 1 {rx} {ry}v{h-2*ry}a{rx} {ry} 0 0 1 {-rx} {ry}h{-(w-2*rx)}a{rx} {ry} 0 0 1 {-rx} {-ry}v{-(h-2*ry)}a{rx} {ry} 0 0 1 {rx} {-ry}Z")
    camel=''.join(p.capitalize() for p in n.split('-'))
    out.append((camel,ds))
print('''package com.sparcleads.atracker.core.ui

import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

// Generated from Lucide (ISC licence, see licenses/LUCIDE.txt), the stroke icons the mockups use.
// Regenerate with docs/mockups/tools/icons.py (needs lucide-static from npm), then ktlint -F.

private fun icon(name: String, vararg paths: String): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
        for (d in paths) {
            addPath(
                pathData = addPathNodes(d),
                fill = null,
                stroke = SolidColor(androidx.compose.ui.graphics.Color.Black),
                strokeLineWidth = 2f,
                strokeLineCap = StrokeCap.Round,
                strokeLineJoin = StrokeJoin.Round
            )
        }
    }.build()

/** App icons. Tint them with Icon(tint = ...); the stroke colour here is replaced by the tint. */
object AtIcons {''')
for camel,ds in out:
    args=',\n            '.join('"'+d+'"' for d in ds)
    print(f'    val {camel}: ImageVector by lazy {{\n        icon(\n            "{camel}",\n            {args}\n        )\n    }}')
print('}')
