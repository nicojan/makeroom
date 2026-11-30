# Generates the Make Room app icon (Ruling 54): light, dark and tinted SVGs, rendered to 1024 px PNGs with
# headless Chrome, then copied into MakeRoom/Resources/Assets.xcassets/AppIcon.appiconset (see the rulings file).
import sys
P={
 'light':dict(bg=('#FFFBF4','#EFE4D3'),recess='rgba(64,52,40,0.16)',rim='rgba(64,52,40,0.10)',
   tiles=[('#E2694A','#C44D30'),('#37A39B','#23786F'),('#F3BB4E','#DC9A25')],lift=('#3E74B8','#26518F'),glyph='#FFF8EE',shadow=0.28,gloss=0.22),
 'dark':dict(bg=('#2C2E34','#141519'),recess='rgba(255,255,255,0.09)',rim='rgba(255,255,255,0.10)',
   tiles=[('#EC7655','#CF5636'),('#43B3AA','#2A877E'),('#F6C45D','#E0A12E')],lift=('#5087CC','#30609F'),glyph='#FFF8EE',shadow=0.55,gloss=0.18),
 'tinted':dict(bg=('#000000','#000000'),recess='rgba(255,255,255,0.13)',rim='rgba(255,255,255,0.12)',
   tiles=[('#8E8E8E','#787878'),('#B4B4B4','#9C9C9C'),('#6E6E6E','#5C5C5C')],lift=('#F2F2F2','#D6D6D6'),glyph='#000000',shadow=0.6,gloss=0.0),
}
def tile(x,y,c,i,glyph,gloss,op=1):
    return f'''<g transform="translate({x} {y})">
<rect width="300" height="300" rx="68" fill="url(#t{i})"/>
<rect width="300" height="150" rx="68" fill="url(#gl)" opacity="{gloss}"/>
<circle cx="208" cy="92" r="34" fill="{glyph}" opacity="{0.95*op}"/>
<path d="M40 248 L124 138 L180 208 L214 168 L262 248 Z" fill="{glyph}" opacity="{0.95*op}" stroke="{glyph}" stroke-width="18" stroke-linejoin="round" stroke-opacity="{0.95*op}"/>
</g>'''
def svg(name):
    p=P[name]
    grads=''.join(f'<linearGradient id="t{i}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>' for i,(a,b) in enumerate(p['tiles']+[p['lift']]))
    out=f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{p['bg'][0]}"/><stop offset="1" stop-color="{p['bg'][1]}"/></linearGradient>
<linearGradient id="gl" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="1"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>
{grads}
<filter id="sh" x="-30%" y="-30%" width="160%" height="170%"><feDropShadow dx="0" dy="26" stdDeviation="26" flood-color="#000" flood-opacity="{p['shadow']}"/></filter>
</defs>
<rect width="1024" height="1024" fill="url(#bg)"/>
<rect x="512" y="512" width="300" height="300" rx="68" fill="{p['recess']}" stroke="{p['rim']}" stroke-width="6"/>
{tile(160,160,None,0,p['glyph'],p['gloss'])}
{tile(512,160,None,1,p['glyph'],p['gloss'])}
{tile(160,512,None,2,p['glyph'],p['gloss'])}
<g filter="url(#sh)" transform="rotate(12 770 750)">{tile(620,600,None,3,p['glyph'],p['gloss'])}</g>
</svg>'''
    open(f'{name}.svg','w').write(out)
    open(f'{name}.html','w').write(f'<html><body style="margin:0">{out}</body></html>')
for n in P: svg(n)
