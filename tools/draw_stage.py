"""Build the original stage artwork offline with Python 3 and resvg-py==0.5.0."""
from math import atan2, cos, degrees, pi, sin, tau
from pathlib import Path
from random import Random

from resvg_py import svg_to_bytes

OUT = Path(__file__).resolve().parents[1] / "assets" / "stage"
OUT.mkdir(parents=True, exist_ok=True)
rng = Random(19)
parts = []
put = parts.append


def gradient(name, stops, axis='x2="0" y2="1"', radial=False):
    tag = "radialGradient" if radial else "linearGradient"
    put(f'<{tag} id="{name}" {axis}>')
    for stop in stops.split():
        offset, color = stop.split(":")
        put(f'<stop offset="{offset}%" stop-color="#{color}"/>')
    put(f'</{tag}>')


def begin(w, h):
    parts.clear()
    put(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}"><defs>')
    gradient("steel", "0:fff9fe 12:9d809e 27:fffaff 42:ffcde5 47:ffffff 49:57354c 57:28162c 72:db92b9 81:ffffff 93:a67492 100:ffe6f2")
    gradient("gold", "0:fff9e8 16:fbcb80 31:be6628 41:fff4b3 50:fffcdb 52:7e3113 64:d59639 80:fffca9 100:c87540")
    gradient("candy", "0:ffecfa 6:ff95c2 29:ff3685 48:ff116b 50:ca004a 77:ff136d 94:ff7aab 100:fff1ff")
    gradient("paper", "0:fffcf4 70:ffd9df 100:fba5bb", 'x2=".4" y2="1"')
    gradient("shell", "0:ff62a1 20:d90c5f 48:73123d 75:e60059 100:ff69a1")
    gradient("dark", "0:0b0711 55:28101d 100:0b070e")
    gradient("glass", "0:421029 55:190d1d 100:08060e", 'cx=".4" cy=".3" r=".8"', True)
    put('</defs>')


def save(name, zoom=1):
    put('</svg>')
    (OUT / (name + '.png')).write_bytes(svg_to_bytes(svg_string=''.join(parts), zoom=zoom))


def group(transform, alpha=1):
    put(f'<g transform="{transform}" opacity="{alpha}">')


def end():
    put('</g>')


def path(d, fill, stroke="none", width=1, alpha=1):
    put(f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{width}" stroke-linejoin="round" opacity="{alpha}"/>')


def circle(x, y, r, fill, stroke="none", width=1, alpha=1):
    put(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{fill}" stroke="{stroke}" stroke-width="{width}" opacity="{alpha}"/>')


def shine(x, y, size):
    group(f'translate({x} {y}) scale({size / 40})')
    path('M0 -50 Q2 -3 34 0 Q2 3 0 50 Q-2 3 -34 0 Q-2 -3 0 -50', '#fffce5')
    circle(0, 0, 10, '#fff7da', alpha=.25)
    end()


def heart(x, y, scale, angle):
    group(f'translate({x} {y}) rotate({angle}) scale({scale})')
    d = 'M0 -50 C-42 -118 -136 -58 -94 11 Q-76 42 0 95 Q76 42 94 11 C136 -58 42 -118 0 -50Z'
    for width, ink in [(31, '#21071a'), (25, 'url(#steel)'), (9, '#510926'), (5, '#fff3fe')]:
        path(d, 'url(#candy)', ink, width)
    path('M-90 -22 Q-76 -90 -15 -49 Q-53 -57 -90 -22 M-86 -7 Q-72 23 -44 39 Q-69 16 -86 -7', '#fff6fa', alpha=.9)
    path('M14 -42 Q65 -94 91 -30 Q53 -50 14 -42', '#fffaff', alpha=.55)
    path('M-66 25 Q13 78 84 4 L0 82Z', '#ffb3dc', alpha=.45)
    shine(75, -71, 30)
    end()


def chain(x, y, dx, dy, sag, count):
    for i in range(count):
        t = i / (count - 1)
        angle = degrees(atan2(dy + sag * (1 - 2*t), dx))
        group(f'translate({x + t*dx} {y + t*dy + sag*t*(1-t)}) rotate({angle})')
        for width, color in [(9, '#280819'), (6, 'url(#gold)'), (1, '#ffefbe')]:
            ry = 8 if i % 2 else 4
            put(f'<ellipse rx="18" ry="{ry}" fill="none" stroke="{color}" stroke-width="{width}"/>')
        end()


def print_fabric():
    # Split each irregular rosette into dark crescents.
    for side in [0, 1600]:
        for row in range(20):
            for col in range(7):
                x = side + col * 60 + (row % 2) * 30 + rng.randint(-16, 16) - 35
                y = row * 57 + rng.randint(-12, 12)
                group(f'translate({x} {y}) rotate({rng.randint(0,360)}) scale({rng.uniform(.55,1.25)} {rng.uniform(.42,1.2)})', .79)
                path('M-21 2 C-18 -28 22 -24 20 5 C14 22 -24 21 -21 2', '#ff86a3', alpha=.68)
                path('M-11 -18 C-33 -23 -38 20 -10 20 Q3 18 -11 12 C-24 3 -9 -9 -11 -18 M-3 -20 Q16 -32 22 -13 Q37 7 9 19 C0 19 13 11 10 6 Q14 -12 -3 -20', '#230a1a')
                circle(29, 19, 4, '#270914')
                end()


def checker(y, angle):
    group(f'translate(-150 {y}) rotate({angle})')
    path('M0 -6 H2400 V72 H0Z', '#0b050f', 'url(#steel)', 4)
    for i in range(110):
        for j in range(3):
            if (i+j) % 2:
                path(f'M{i*22} {j*22}h22v22h-22Z', '#ffc6d8')
    end()


def logo():
    # Custom slashed bEAT-!T lettering.
    group('translate(31 80) rotate(-8) skewX(-15) scale(.94 .90)')
    shapes = ['M0 0 L25 -15 L21 20 C67 -6 80 61 26 70 L0 75 Z M23 36 L22 53 Q52 42 35 33Z',
              'M62 5 L118 -4 L107 16 L85 19 L83 27 L107 23 L98 40 L81 43 L80 51 L110 44 L98 65 L55 72Z',
              'M97 65 L133 -6 L160 -15 L166 63 L142 67 L142 53 L126 56 L118 73 Z M133 39 L143 36 L142 16Z',
              'M155 -6 L222 -16 L211 7 L196 8 L186 61 L159 77 L173 12 L161 15Z',
              'M199 33 L231 23 L225 40 L195 49Z',
              'M229 36 L233 -20 L264 -27 L244 34Z M227 45 L245 41 L240 62 L219 68Z',
              'M267 -6 L324 -15 L311 9 L296 10 L284 58 L254 68 L273 14 L259 16Z']
    for ink, width in [('#fff2e1', 13), ('#170512', 9), ('#170512', 3)]:
        for i, d in enumerate(shapes):
            put(f'<path d="{d}" fill-rule="evenodd" fill="url(#{"candy" if i in (0,5) else "steel"})" stroke="{ink}" stroke-width="{width}" stroke-linejoin="round"/>')
    path('M2 91 Q183 62 269 76 L252 89 L317 78 L234 111 L245 94 Q128 81 2 91', 'url(#candy)', '#150511', 4)
    shine(133, -5, 26)
    shine(266, 79, 20)
    end()


def stage():
    begin(1920, 1080)
    path('M0 0H1920V1080H0Z', 'url(#shell)')
    print_fabric()
    checker(645, -10)
    checker(870, 5)
    # Black lacquer console and bevels.
    path('M0 0 H1920 V121 L1858 160 H1642 L1594 212 V816 L1640 882 H1820 L1920 979 V1080 H0 V977 L84 913 H271 L325 825 V229 L260 179 H58 L0 120Z', 'url(#dark)', 'url(#steel)', 10)
    path('M0 140 L38 193 L253 196 L309 243 V791 L247 892 H75 L0 947Z M1920 143 L1863 179 H1652 L1611 230 V801 L1660 864 H1834 L1920 947Z', '#20061c', alpha=.44)
    # Left record sleeve and deck.
    group('translate(129 450) rotate(-12)')
    for offset, color in [(11, '#170617'), (0, 'url(#paper)')]:
        path(f'M-188 {-182+offset}h352v408h-352Z', color, '#190918', 4)
    path('M-170 -164 H147 V161 H-170Z', 'url(#shell)')
    for i in range(14):
        path(f'M-170 {i*19-150}l315 24', 'none', '#ff80b7', 2, .65)
    for i in range(50):
        path(f'M{i*3-153} 178v27', 'none', '#2b0316', rng.choice([1,2,4]))
    heart(113, 190, .24, 8)
    end()
    # Combo sticker with a hand-cut silhouette.
    group('translate(1760 465) rotate(-9)')
    burst = 'M-135 -113 L-72 -94 L-35 -174 L-11 -105 L100 -154 L77 -92 L192 -109 L108 -35 L214 0 L86 34 L160 94 L75 88 L98 144 L12 114 L-59 160 L-52 108 L-138 127 L-104 65 L-154 15 L-100 -24Z'
    for width, color in [(21,'#160614'), (15,'#fff2d2'), (10,'#170617'), (5,'#ff3376')]:
        path(burst, 'url(#glass)', color, width)
    end()
    # Bass driver.
    group('translate(70 906) rotate(-20)')
    for r, color in [(237,'#130812'), (227,'url(#steel)'), (216,'#0e080f'), (203,'url(#dark)'), (184,'#070510'), (167,'url(#steel)'), (161,'url(#glass)'), (107,'#130611'), (94,'url(#candy)'), (86,'#130611'), (80,'url(#steel)')]:
        circle(0,0,r,color)
    for i in range(60):
        group(f'rotate({i*6})')
        path('M0 -198v8','none','#ff65ad',3)
        end()
    for r in range(113,161,6):
        circle(0,0,r,'none','#b37da5',1,.4)
    heart(0, 0, .48, 8)
    end()
    chain(-10, 120, 325, 117, 159, 15)
    chain(1600, 117, 376, 50, 244, 17)
    chain(1870, 198, 0, 86, 0, 5)
    heart(1870, 291, .36, 12)
    chain(1598, 756, 355, -122, 216, 17)
    chain(1774, 743, 0, 114, 0, 6)
    heart(1767, 900, 1.14, 13)
    group('translate(1767 900) rotate(-20)')
    path('M-106 -38 C-250 -18 -196 49 22 33 C224 19 225 -58 122 -40 C231 -28 140 7 16 15 C-150 25 -201 -18 -106 -38', 'url(#gold)', '#470822', 2)
    end()
    for x,y,s in [(264,315,42),(45,580,26),(239,787,30),(1681,186,30),(1862,582,32),(1670,996,32),(1844,839,39),(101,225,15)]:
        shine(x,y,s)
    # Recessed two-channel display, etched scale and split light strips.
    for inset, radius, fill in [(-14,28,'#08030c'),(-11,25,'url(#steel)'),(-6,20,'#0a0611'),(0,15,'#0d0a18')]:
        put(f'<rect x="{360+inset}" y="{166+inset}" width="{1200-2*inset}" height="{700-2*inset}" rx="{radius}" fill="{fill}"/>')
    for i in range(39):
        for j in range(23):
            circle(390+i*30,186+j*30,1.5,'#ebcaff',alpha=.1)
    for i in range(2):
        group(f'translate({1920*i} 0) scale({1-2*i} 1)')
        ink = ['#ff3691','#bd90ff'][i]
        for y in [163, 869]:
            path(f'M388 {y}h556', 'none', ink, 4)
        for j in range(67):
            path(f'M363 {186+j*10}h{14 if j%5 == 0 else 6}', 'none', ink, 2, .65)
        for y in [915, 951]:
            path(f'M352 {y}H438l19 14h37 M838 {y+14}h28l19 -14h39', 'none', ink, 2, .55)
        for j in range(7):
            path(f'M{369+j*11} 943l7 -15h7l-7 15Z', ink, alpha=.75)
        end()
    logo()
    save('stage')


def record():
    begin(360, 360)
    group('translate(180 180)')
    circle(0,0,174,'#0b0712','#170715',5)
    for i in range(68,173,3):
        circle(0,0,i,'none','#987699',1,rng.uniform(.14,.55))
    for angle in [0,180]:
        for a in range(70):
            group(f'rotate({angle+a})')
            path('M0 64V172','none','#f3dfff', 3, .32*sin(a*pi/70)**6)
            end()
    circle(0,0,68,'url(#candy)','#ffafd8',3)
    heart(0,0,.44,12)
    circle(0,0,9,'#100715','#fff0ca',3)
    end()
    save('disc', 2)


if __name__ == "__main__":
    stage()
    record()
