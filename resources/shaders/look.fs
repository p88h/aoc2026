#version 330
// Retro looks and screens (vis/core/look.nim), one pass over the finished frame:
// the look (pixelation, colour depth / palette with ordered dithering), the UI
// layer on top in palette colours, an LCD grid, then the screen (curvature,
// glow, scanlines, aperture grille, colour fringes, noise, vignette).

in vec2 fragTexCoord;
uniform sampler2D texture0;  // the scene
uniform sampler2D uiTex;     // UI layer: one texel per look pixel, premultiplied alpha
uniform int useUi;
uniform vec2 uiSize;

uniform vec2 size;           // scene size in px
uniform float pixel;         // block size in px (1 = off)
uniform float levels;        // per-channel levels (0 = off), e.g. 8 for 3 bits
uniform int palN;            // palette entries (0 = off)
uniform vec3 pal[64];
uniform int byLuma;          // 1: palette is a dark→light ramp, map by brightness
uniform float black;         // black point: darker input becomes black
uniform float gamma;
uniform float dither;        // ordered dither 0..1 (0 = nearest colour)
uniform float grid;          // LCD pixel grid darkness

uniform float scan;          // scanline darkness
uniform float lineH;         // scanline pitch in px
uniform float mask;          // aperture grille strength
uniform float curve;         // screen curvature
uniform float vignette;
uniform float aberr;         // chromatic aberration in px at the edges
uniform float bloom;         // glow
uniform float noise;
uniform float bright;        // brightness compensation
uniform float frame;

out vec4 finalColor;

const float bayer[16] = float[](0., 8., 2., 10., 12., 4., 14., 6., 3., 11., 1., 9., 15., 7., 13., 5.);

float redmean(vec3 a, vec3 b) {  // cheap, close to perceptual colour distance
  vec3 d = a - b;
  float r = (a.r + b.r) * 0.5;
  return (2.0 + r) * d.r * d.r + 4.0 * d.g * d.g + (3.0 - r) * d.b * d.b;
}

float luma(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

int rampIndex(float l, float thr) {  // position 0..1 on a dark→light palette ramp
  float x = clamp(l, 0.0, 1.0) * float(palN - 1);
  return min(int(floor(x)) + (fract(x) > thr ? 1 : 0), palN - 1);
}

vec3 toPalette(vec3 c, float thr) {
  // ordered dither between the two nearest entries: where c sits on the segment
  // between them, against the Bayer threshold. Colours near an entry stay solid.
  int a = 0, b = 0;
  float da = 1e9, db = 1e9;
  for (int i = 0; i < palN; i++) {
    float e = redmean(c, pal[i]);
    if (e < da) { db = da; b = a; da = e; a = i; }
    else if (e < db) { db = e; b = i; }
  }
  vec3 s = pal[b] - pal[a];
  float t = clamp(dot(c - pal[a], s) / max(dot(s, s), 1e-6), 0.0, 1.0);
  return t > thr ? pal[b] : pal[a];
}

vec3 quantize(vec3 c, float thr) {
  c = clamp(c, 0.0, 1.0);
  if (levels > 0.0) {
    vec3 v = c * (levels - 1.0);
    c = (floor(v) + step(vec3(thr), fract(v))) / (levels - 1.0);
  }
  if (palN > 0) c = toPalette(c, thr);
  return c;
}

// texture coordinates (v = 1 at the top) <-> scene px from the top left
vec2 toPx(vec2 uv) { return vec2(uv.x, 1.0 - uv.y) * size; }
vec2 toUv(vec2 px) { px /= size; return vec2(px.x, 1.0 - px.y); }

vec3 grade(vec3 c) {
  return black > 0.0 || gamma != 1.0 ? pow(clamp((c - black) / (1.0 - black), 0.0, 1.0), vec3(gamma)) : c;
}

vec3 block(vec2 cell, vec2 off) {
  // the block's colour: the medoid of 5 taps (centre and quadrants) – a thin
  // line hit by one tap is an outlier (no moiré), a block on an edge takes one
  // side (no blended colours to dither)
  vec2 c = (cell + 0.5) * pixel + off;
  float o = pixel * 0.25;
  vec3 t[5] = vec3[](texture(texture0, toUv(c)).rgb,
                     texture(texture0, toUv(c + vec2(-o, -o))).rgb, texture(texture0, toUv(c + vec2(o, -o))).rgb,
                     texture(texture0, toUv(c + vec2(-o, o))).rgb, texture(texture0, toUv(c + vec2(o, o))).rgb);
  int best = 0;
  float bd = 1e9;
  for (int i = 0; i < 5; i++) {
    float d = 0.0;
    for (int j = 0; j < 5; j++) d += dot(t[i] - t[j], t[i] - t[j]);
    if (d < bd - 1e-6) { bd = d; best = i; }
  }
  return t[best];
}

vec4 ui(vec2 cell) {
  if (useUi == 0) return vec4(0.0);
  vec2 t = (cell + 0.5) / uiSize;
  return texture(uiTex, vec2(t.x, 1.0 - t.y));
}

vec3 plain(vec2 uv) {  // scene + UI before colour reduction (what glows)
  vec2 cell = floor(toPx(uv) / pixel);
  vec3 c = texture(texture0, pixel > 1.0 ? toUv((cell + 0.5) * pixel) : uv).rgb;
  vec4 u = ui(cell);
  return c * (1.0 - u.a) + u.rgb;
}

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(12.9898, 78.233)) + frame * 0.6180339) * 43758.5453);
}

void main() {
  vec2 q = fragTexCoord * 2.0 - 1.0;
  if (curve > 0.0) q *= 1.0 + curve * 0.08 * dot(q, q);  // barrel: the picture bulges
  vec2 uv = q * 0.5 + 0.5;
  if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { finalColor = vec4(0.0, 0.0, 0.0, 1.0); return; }

  vec2 px = toPx(uv);
  vec2 cell = floor(px / pixel);
  vec3 c;
  vec2 o = q * aberr;                // colour fringes, px
  if (pixel > 1.0) {
    c = block(cell, vec2(0.0));
    vec2 po = vec2(o.x, -o.y);       // (px run top-down)
    if (aberr > 0.0) c = vec3(block(cell, po).r, c.g, block(cell, -po).b);
  } else if (aberr > 0.0) {
    c = vec3(texture(texture0, uv + o / size).r, texture(texture0, uv).g, texture(texture0, uv - o / size).b);
  } else {
    c = texture(texture0, uv).rgb;
  }

  bool ramp = palN > 1 && byLuma == 1;
  bool quant = levels > 0.0 || palN > 0;
  c = grade(c);
  float thr = 0.5;
  if (dither > 0.0) {
    int i = int(mod(cell.y, 4.0)) * 4 + int(mod(cell.x, 4.0));
    thr = mix(0.5, (bayer[i] + 0.5) / 16.0, dither);
  }
  int ri = 0;
  if (ramp) { ri = rampIndex(luma(c), thr); c = pal[ri]; }
  else if (quant) c = quantize(c, thr);

  // text and widgets over it: graded like the scene, nearest colour, never dithered
  vec4 u = ui(cell);
  if (u.a > 0.0) {
    vec3 uc = grade(u.rgb / u.a);
    if (ramp) c = pal[rampIndex(mix(float(ri) / float(palN - 1), luma(uc), u.a), 0.5)];
    else {
      c = mix(c, uc, u.a);
      if (quant) c = quantize(c, 0.5);
    }
  }

  if (grid > 0.0 && pixel > 2.0) {   // LCD: thin dark gaps between pixels
    vec2 f = px - cell * pixel;
    c *= 1.0 - grid * step(pixel - 1.0, max(f.x, f.y));
  }
  if (bloom > 0.0) {                 // glow: two rings of taps around the pixel
    vec3 g = vec3(0.0);
    float r = size.y * 0.005;
    for (int i = 0; i < 16; i++) {
      float a = float(i) * 0.7854 + (i >= 8 ? 0.3927 : 0.0);
      g += plain(uv + vec2(cos(a), sin(a)) * (i >= 8 ? 2.5 * r : r) / size);
    }
    g = grade(g / 16.0);           // glowing in the look's colours
    if (ramp) g = pal[rampIndex(luma(g), 0.5)];
    else if (quant) g = quantize(g, 0.5);
    c += max(g - 0.2, 0.0) * bloom;
  }
  if (scan > 0.0) {                  // brightest in the middle of each line
    float w = sin(3.14159265 * fract(px.y / lineH));
    c *= mix(1.0 - scan, 1.0, w * w);
  }
  if (mask > 0.0) {                  // aperture grille: R, G, B columns
    int col = int(mod(px.x, 3.0));
    vec3 m = vec3(1.0 - mask);
    m[col] = 1.0;
    c *= m;
  }
  if (noise > 0.0) c += (hash(floor(px)) - 0.5) * noise;
  if (vignette > 0.0) c *= 1.0 - vignette * 0.5 * dot(q, q);
  finalColor = vec4(c * bright, 1.0);
}
