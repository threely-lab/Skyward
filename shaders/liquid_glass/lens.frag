#version 460 core

// Ported from bilalgursen/liquid-glass@476bd84 (MIT), the FRAGMENT shader of
// src/components/liquid-glass/engine.ts. Constants and expressions are the
// kit's own. What changed for Flutter is listed in
// third_party/liquid-glass/NOTICE: the backdrop comes from a BackdropFilter
// instead of a painted texture, mip reads become a four-tap box, fwidth()
// becomes one device pixel, and the frost picture pass is left out. Glass
// that melts into other glass (COHESION, uNear*), droplets (uDrop*) and the
// kit's smooth union melt() are the kit's; the uniform arrays are unrolled
// into four named uniforms each. uCookie (a scalloped circle, the M3 cookie)
// is Skyward's own.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
// The canvas's top left in the input texture, in device pixels, when the
// texture is the whole render target; and the canvas's size in device pixels,
// against which uSize tells the two cases apart.
uniform vec2 uGlobal;
uniform vec2 uCanvasPx;
uniform vec2 uCenter;
uniform vec2 uHalf;
uniform vec2 uLightDir;
uniform float uUnit;
uniform float uDevicePx;
uniform float uCssPx;
uniform float uBevel;
uniform float uBand;
uniform vec4 uCorners;
uniform vec4 uFieldCorners;
uniform float uRim;
uniform float uCaustic;
uniform float uInner;
uniform float uTopRefl;
uniform float uTopBase;
uniform float uRimWidth;
uniform float uFresnel;
uniform float uShadow;
uniform float uShadowSoft;
uniform float uShadowOffset;
uniform float uShadowFlush;
uniform float uLightMix;
uniform float uEdgeClear;
uniform vec3 uSurface;
uniform vec3 uColor;
uniform vec3 uBorder;
uniform float uBorderWidth;
uniform float uBorderAlpha;
uniform vec4 uOutline;
uniform float uOutlineWidth;
uniform float uTextured;
uniform float uRefract;
uniform float uMag;
uniform float uDisp;
uniform float uBlurCenter;
uniform float uBlurEdge;
uniform float uBlurShift;
uniform float uFrost;
uniform float uFrostBlur;
uniform float uFrostMix;
uniform float uFrostEdge;
uniform float uSaturation;
uniform float uBendCurve;
uniform float uEdgeBand;
uniform vec2 uRadial;
uniform vec4 uBezel;
uniform float uBezelShine;
uniform vec4 uGlow;
uniform vec2 uGlowHalo;
uniform vec4 uLight;
uniform vec4 uMirror;
uniform vec4 uSeen;
uniform vec2 uBounce;
uniform float uFall;
uniform float uSoft;
uniform vec2 uUnder;
uniform float uReach;
// 1: the input is already frosted by a blur filter ahead of this one.
uniform float uPreBlurred;
uniform float uOpacity;
// The glass this one melts into (COHESION), up to four, in design units from
// the lens centre. uNear: centre and half size. uNearShape: corner radius, the
// radius its bend follows, the bridge's softness, and whose canvas draws the
// bridge (0 = this one: the same body; 1 = this one, a little past the line;
// 2 = the other one, this one fades out over the line).
uniform float uNearCount;
uniform vec4 uNear0;
uniform vec4 uNearShape0;
uniform vec4 uNear1;
uniform vec4 uNearShape1;
uniform vec4 uNear2;
uniform vec4 uNearShape2;
uniform vec4 uNear3;
uniform vec4 uNearShape3;
// Droplets (GlassLens.droplets), four at most, each melted into the body and
// the droplets before it: centre, radius, bridge softness.
uniform float uDropCount;
uniform vec4 uDrop0;
uniform vec4 uDrop1;
uniform vec4 uDrop2;
uniform vec4 uDrop3;
// A cookie in place of the rounded box: lobes, how deep the scallops are and
// how far it has turned (radians). uCookie.y = 0: the rounded box.
uniform vec4 uCookie;
uniform vec2 uViewportPx;

uniform sampler2D uBack;

out vec4 fragColor;

// Whether uBack is the whole render target, read at global coordinates, or
// only the canvas. A blur composed ahead of the shader pads the texture on the
// right and bottom only, so the whole target can be a few pixels larger than
// the viewport but never smaller.
bool wholeTarget() {
  if (uViewportPx.x <= 0.0 || uViewportPx.y <= 0.0) {
    vec2 canvasOff = abs(uSize - uCanvasPx);
    return canvasOff.x >= 2.0 || canvasOff.y >= 2.0;
  }
  return uSize.x > uViewportPx.x - 2.0 && uSize.y > uViewportPx.y - 2.0;
}

vec2 origin() {
  return wholeTarget() ? uGlobal : vec2(0.0);
}

vec2 toUv(vec2 d) {
  vec2 q = (d * uUnit + origin()) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  q.y = 1.0 - q.y;
#endif
  return clamp(q, vec2(0.0005), vec2(0.9995));
}

// textureLod(uBack, st, lod): a box of four taps a mip texel apart.
vec4 readLod(vec2 st, float lod) {
  if (lod < 0.25) return texture(uBack, st);
  vec2 o = 0.5 * exp2(lod) / uSize;
  return 0.25 * (texture(uBack, st + vec2(-o.x, -o.y)) + texture(uBack, st + vec2(o.x, -o.y)) +
                 texture(uBack, st + vec2(-o.x, o.y)) + texture(uBack, st + vec2(o.x, o.y)));
}

vec3 backdrop(vec2 st, float lod) {
  vec4 c = readLod(st, uPreBlurred > 0.5 ? 0.0 : lod);
  return c.rgb + (1.0 - c.a) * uSurface;
}

vec3 around(vec2 d, float spread) {
  return backdrop(toUv(d), log2(max(spread * uUnit, 1.0)));
}

vec3 frosted(vec2 p, float sigma) {
  if (uPreBlurred > 0.5) return backdrop(toUv(p), 0.0);
  float lod = max(log2(sigma * 0.8 * uUnit) - 0.5, 0.0);
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < 32; i++) {
    float f = float(i) + 0.5;
    float r = sqrt(f / 32.0) * 2.5 * sigma;
    float a = f * 2.39996323;
    float w = exp(-0.5 * r * r / (sigma * sigma));
    sum += backdrop(toUv(p + r * vec2(cos(a), sin(a))), lod) * w;
    total += w;
  }
  return sum / total;
}

vec3 bent(vec2 p, vec2 bend, float split, float lod) {
  return vec3(
    backdrop(toUv(p + bend * (1.0 + split)), lod).r,
    backdrop(toUv(p + bend), lod).g,
    backdrop(toUv(p + bend * (1.0 - split)), lod).b);
}

float roundRect(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float bodyRect(vec2 p, vec4 r) {
  return roundRect(p, uHalf, p.x < 0.0 ? (p.y < 0.0 ? r.x : r.w) : (p.y < 0.0 ? r.y : r.z));
}

float melt(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
  return mix(a, b, h) - k * h * (1.0 - h);
}

vec4 nearOf(int i) {
  return i == 0 ? uNear0 : (i == 1 ? uNear1 : (i == 2 ? uNear2 : uNear3));
}

vec4 nearShapeOf(int i) {
  return i == 0 ? uNearShape0 : (i == 1 ? uNearShape1 : (i == 2 ? uNearShape2 : uNearShape3));
}

vec4 dropOf(int i) {
  return i == 0 ? uDrop0 : (i == 1 ? uDrop1 : (i == 2 ? uDrop2 : uDrop3));
}

// A circle scalloped into uCookie.x lobes: the radius dips by uCookie.y
// between them. The distance is divided by the slope of the outline, so it
// stays a distance where the scallops turn.
float cookie(vec2 p) {
  float big = min(uHalf.x, uHalf.y);
  float r = length(p);
  float t = atan(p.y, p.x) + uCookie.z;
  float n = uCookie.x;
  float rim = big - uCookie.y * (0.5 - 0.5 * cos(n * t));
  float slope = 0.5 * uCookie.y * n * sin(n * t) / max(r, 1e-3);
  return (r - rim) / sqrt(1.0 + slope * slope);
}

// The glass's own shape: the body and its droplets.
float bodyShape(vec2 p, vec4 corners) {
  float body = uCookie.y > 0.0 ? cookie(p) : bodyRect(p, corners);
  for (int i = 0; i < 4; i++) {
    if (float(i) >= uDropCount) break;
    vec4 d = dropOf(i);
    body = melt(length(p - d.xy) - d.z, body, max(d.w, 1e-3));
  }
  return body;
}

float nearBox(int i, vec2 p, float r) {
  vec4 n = nearOf(i);
  return roundRect(p - n.xy, n.zw, r);
}

// The shape: its own, melted into every glass within reach.
float shape(vec2 p) {
  float s = bodyShape(p, uCorners);
  for (int i = 0; i < 4; i++) {
    if (float(i) >= uNearCount) break;
    vec4 m = nearShapeOf(i);
    s = melt(nearBox(i, p, m.x), s, max(m.z, 1e-3));
  }
  return s;
}

float field(vec2 p) {
  float f = bodyShape(p, uFieldCorners);
  for (int i = 0; i < 4; i++) {
    if (float(i) >= uNearCount) break;
    vec4 m = nearShapeOf(i);
    f = melt(nearBox(i, p, m.y), f, max(m.z, 1e-3));
  }
  return f;
}

// How much of the glass this canvas draws here: past the line where a
// neighbour with a canvas of its own is as near, that canvas draws the body.
float coverOf(vec2 p) {
  float cover = 1.0;
  if (uNearCount <= 0.0) return cover;
  float mine = bodyShape(p, uCorners);
  float fade = 4.0 * uCssPx;
  for (int i = 0; i < 4; i++) {
    if (float(i) >= uNearCount) break;
    vec4 m = nearShapeOf(i);
    if (m.w < 0.5) continue;
    float s = mine - nearBox(i, p, m.x);
    if (m.w < 1.5) cover *= step(s, fade + 2.0 * uDevicePx);
    else cover *= smoothstep(fade, -fade, s);
  }
  return cover;
}

vec2 tapAt(int i, vec2 a, vec2 b, vec2 c) {
  return i == 0 ? a : (i == 1 ? b : c);
}

// The shape (or the field) at three points. Under Vulkan the points go
// through one loop, so the pipeline holds a single inlined copy of the shape
// rather than one per point: inlined at every tap, an SDF shader grows past
// what some mobile Vulkan drivers can link (Adreno 830) and the glass draws
// nothing. The approach is liquid_glass_widgets 1.25.1's (sdf.glsl, #590);
// see third_party/liquid-glass/NOTICE. Other backends keep the plain calls.
#ifdef VULKAN
vec3 shapeTaps(vec2 a, vec2 b, vec2 c, int count) {
  vec3 d = vec3(0.0);
  for (int i = 0; i < 3; i++) {
    if (i >= count) break;
    float s = shape(tapAt(i, a, b, c));
    if (i == 0) {
      d.x = s;
    } else if (i == 1) {
      d.y = s;
    } else {
      d.z = s;
    }
  }
  return d;
}

vec3 fieldTaps(vec2 a, vec2 b, vec2 c) {
  vec3 d = vec3(0.0);
  for (int i = 0; i < 3; i++) {
    float s = field(tapAt(i, a, b, c));
    if (i == 0) {
      d.x = s;
    } else if (i == 1) {
      d.y = s;
    } else {
      d.z = s;
    }
  }
  return d;
}
#else
vec3 shapeTaps(vec2 a, vec2 b, vec2 c, int count) {
  return vec3(shape(a), shape(b), count > 2 ? shape(c) : 0.0);
}

vec3 fieldTaps(vec2 a, vec2 b, vec2 c) {
  return vec3(field(a), field(b), field(c));
}
#endif

float dim1(float k) { return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2); }
vec3 dim3(vec3 k) { return pow(clamp(k, 0.0, 1.0), vec3(1.0 / 2.2)); }

// The bevel's height where the shape's distance is d.
float height(float d, float bevel) {
  float t = pow(clamp(-d / bevel, 0.0, 1.0), 1.0 / 1.4);
  return sqrt(1.0 - (1.0 - t) * (1.0 - t));
}

float radialRatio(float d) {
  return clamp(1.0 - abs(d) / (min(uHalf.x, uHalf.y) * uEdgeBand / 0.35), 0.0, 1.0);
}

vec2 radialBend(vec2 q, float d) {
  vec2 c = q;
  float k = pow(radialRatio(d), uBendCurve) * smoothstep(1.5 * uCssPx, -0.5 * uCssPx, d);
  return -c / max(length(c), 1e-4) * k * uRadial;
}

vec3 frostedRadial(vec2 q, float dq, float sigma) {
  if (uPreBlurred > 0.5) return backdrop(toUv(uCenter + q + radialBend(q, dq)), 0.0);
  float lod = max(log2(sigma * 0.8 * uUnit) - 0.5, 0.0);
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < 32; i++) {
    float f = float(i) + 0.5;
    float r = sqrt(f / 32.0) * 2.5 * sigma;
    float a = f * 2.39996323;
    vec2 t = q + r * vec2(cos(a), sin(a));
    float dt = shape(t);
    float w = exp(-0.5 * r * r / (sigma * sigma)) * step(dt, 0.0);
    sum += backdrop(toUv(uCenter + t + radialBend(t, dt)), lod) * w;
    total += w;
  }
  return total > 1e-4 ? sum / total : backdrop(toUv(uCenter + q + radialBend(q, dq)), lod);
}

vec3 vivid(vec3 glass, float s) {
  return max(mix(vec3(dot(glass, vec3(0.2126, 0.7152, 0.0722))), glass, s), 0.0);
}

void main() {
  vec2 o = origin();
  vec2 fc = FlutterFragCoord().xy - o;
  vec2 px = fc;
  vec2 local = px / uUnit - uCenter;

  float scale = 1.0;
  float bevel = uBevel;
  float refract = uRefract;
  float blurShift = uBlurShift;
  float shadowAmount = uShadow;
  float shadowSoft = uShadowSoft;
  float shadowOffset = uShadowOffset;
  float ny = local.y / uHalf.y;
  float nx = local.x / uHalf.x;
  float ly = local.y;
  vec2 lightDir = uLightDir;
  vec3 lineColor = uBorder;
  float lineAlpha = step(1e-4, uBorderWidth) * uBorderAlpha;
  float lineWidth = uBorderWidth;
  vec3 mirrorShape = vec3(uMirror.z, uReach, uSoft);
  // The shape here and under the two shadows.
  vec3 taps = shapeTaps(local, local - vec2(0.0, shadowOffset), local - vec2(0.0, shadowOffset * 1.6), 3);
  float dist = taps.x;

  float vFade = smoothstep(-0.1, 0.9, ny) * 0.92 + 0.08;
  float outside = mix(smoothstep(-4.0 * scale, 14.0 * scale, dist), 1.0, uShadowFlush);
  float near = 1.0 - smoothstep(-6.0 * scale, shadowSoft, taps.y);
  float far = 1.0 - smoothstep(-10.0 * scale, shadowSoft * 1.5, taps.z);
  float border = min(min(px.x, px.y), min(uCanvasPx.x - px.x, uCanvasPx.y - px.y));
  float sh = clamp((near + far) * shadowAmount * vFade * outside, 0.0, 0.85) * smoothstep(0.0, 14.0, border);
  vec4 outsideCol = vec4(0.0, 0.0, 0.0, 1.0 - dim1(1.0 - sh));

  float glowAt = 0.0;
  if (uGlow.w > 0.0) {
    vec2 gd = (local - uGlow.xy) / max(uGlow.z, 1.0);
    glowAt = uGlow.w * exp(-dot(gd, gd));
    if (uGlowHalo.x > 0.5) {
      float edgeDist = bodyRect(local, uCorners);
      float halo = glowAt * uGlowHalo.y * exp(-max(edgeDist, 0.0) / 28.0) * smoothstep(0.0, 14.0, border);
      float pageL = max(dot(uSurface, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
      float pageMax = max(max(uSurface.r, uSurface.g), uSurface.b);
      float cover = clamp((pow(pageL, 1.0 / (1.0 + halo)) / pageL - 1.0) * pageMax / max(1.0 - pageMax, 1e-3), 0.0, 1.0);
      outsideCol = vec4(uSurface / max(pageMax, 1e-3) * cover, cover + outsideCol.a * (1.0 - cover));
    }
  }

  float cover = coverOf(local);
  outsideCol *= cover;
  float aa = max(uDevicePx, 1e-4);
  float mask = (1.0 - smoothstep(-aa, aa, dist)) * cover;
  if (mask <= 0.0) {
    fragColor = outsideCol * uOpacity;
    return;
  }

  float lit = 1.0;
  float frostCover = uFrost;
  float frostBlur = uFrostBlur;
  float bendCurve = uBendCurve;
  float edgeBand = uEdgeBand;

  float e = 1.25 * scale;
  // The shape a step right and a step down, shared by the bevel's slope and
  // the edge's direction.
  vec2 beside = shapeTaps(local + vec2(e, 0.0), local + vec2(0.0, e), local, 2).xy;
  float h = height(dist, bevel);
  vec2 grad = vec2(height(beside.x, bevel) - h, height(beside.y, bevel) - h) / e;
  vec3 normal = normalize(vec3(-grad * 42.0 * scale, 1.0));
  float depth = clamp(1.0 - h, 0.0, 1.0);
  float edge = 1.0 - smoothstep(0.0, bevel * edgeBand, -dist);
  vec2 dir = normalize(beside - dist + 1e-6);

  // The field here, a step right and a step down, for the bezel or the band.
  bool radial = uRadial.x > 0.0 || uRadial.y > 0.0;
  vec3 fieldAt = vec3(0.0);
  if (uTextured > 0.5 && (uBezel.x > 0.0 || (!radial && uBand > 0.0))) {
    fieldAt = fieldTaps(local, local + vec2(e, 0.0), local + vec2(0.0, e));
  }
  vec2 fieldDir = normalize(fieldAt.yz - fieldAt.x + 1e-6);

  vec3 glass;
  if (uTextured > 0.5 && uBezel.x > 0.0) {
    vec2 way = fieldDir;
    float x = clamp(-dist / uBezel.x, 0.0, 1.0);
    float pull = uBezel.y * (1.0 - sqrt((2.0 - x) * x));
    vec2 middle = uCenter;
    vec2 base = middle + local / uBezel.z - way * pull;
    vec2 spread = way * pull * uBezel.w;
    bool split = dot(spread, spread) * uUnit * uUnit >= 0.04;
    if (frostBlur > 0.0 && dist < 1.0) {
      glass = split
        ? vec3(frosted(base + spread * 0.7778, frostBlur).r, frosted(base, frostBlur).g, frosted(base - spread * 0.7778, frostBlur).b)
        : frosted(base, frostBlur);
    } else if (split) {
      float wide = max(log2(max(length(spread) * uUnit / 3.0, 1.0)), 0.0);
      vec3 a = backdrop(toUv(base + spread), wide);
      vec3 b = backdrop(toUv(base + spread * 0.6667), wide);
      vec3 c = backdrop(toUv(base + spread * 0.3333), wide);
      vec3 d = backdrop(toUv(base), wide);
      vec3 f = backdrop(toUv(base - spread * 0.3333), wide);
      vec3 g = backdrop(toUv(base - spread * 0.6667), wide);
      vec3 k = backdrop(toUv(base - spread), wide);
      glass = vec3(
        (a.r + b.r * 0.6667 + c.r * 0.3333) * 0.5,
        (b.g * 0.3333 + c.g * 0.6667 + d.g + f.g * 0.6667 + g.g * 0.3333) / 3.0,
        (f.b * 0.3333 + g.b * 0.6667 + k.b) * 0.5);
    } else {
      glass = backdrop(toUv(base), 0.0);
    }
    if (uSaturation != 1.0) glass = vivid(glass, uSaturation);
  } else if (uTextured > 0.5 && radial) {
    float ratio = radialRatio(dist);
    float sharpLod = max(uBlurShift, 0.0);
    if (uFrostBlur > 0.0 && dist < 1.0) {
      vec3 frost = frostedRadial(local, dist, uFrostBlur * mix(1.0, uFrostEdge, pow(ratio, 1.3)));
      glass = uFrostMix < 1.0 ? mix(bent(uCenter + local, radialBend(local, dist), uDisp * 0.35, sharpLod), frost, uFrostMix) : frost;
    } else {
      glass = bent(uCenter + local, radialBend(local, dist), uDisp * 0.35, sharpLod);
    }
    if (uSaturation != 1.0) glass = vivid(glass, uSaturation);
  } else if (uTextured > 0.5) {
    float bendEdge = edge;
    vec2 bendDir = dir;
    if (uBand > 0.0) {
      bendDir = fieldDir;
      bendEdge = 1.0 - smoothstep(0.0, uBand, -fieldAt.x);
    }
    vec2 magnified = local / (uMag * h + 1.0);
    vec2 bend = -bendDir * refract * pow(bendEdge, bendCurve);
    float split = uDisp * 0.35;
    float lod = max(mix(uBlurCenter, uBlurEdge, pow(bendEdge, 1.3)) + blurShift, 0.0);
    vec2 at = uCenter + magnified;
    if (frostBlur > 0.0 && dist < 1.0) {
      vec3 frost = frosted(at + bend, frostBlur * mix(1.0, uFrostEdge, pow(bendEdge, 1.3)));
      glass = uFrostMix < 1.0 ? mix(bent(at, bend, split, lod), frost, uFrostMix) : frost;
    } else {
      glass = bent(at, bend, split, lod);
    }
    if (uSaturation != 1.0) glass = vivid(glass, uSaturation);
  } else {
    glass = mix(uSurface, uColor, 1.0 - edge * uEdgeClear);
  }

  float top = ((1.0 - smoothstep(-0.05, 0.75, ny)) * (1.0 - nx * 0.12) * uTopRefl * 0.6 + uTopBase) * lit;
  vec3 topDim = dim3(1.0 - vec3(1.0, 1.0, 0.72) * top);
  glass *= topDim;

  glass = mix(glass, uColor, frostCover * step(0.5, uTextured));

  float up = clamp(-dir.y, 0.0, 1.0);
  float right = clamp(dir.x, 0.0, 1.0);
  float left = clamp(-dir.x, 0.0, 1.0);
  float down = clamp(dir.y, 0.0, 1.0);
  float inner = uInner * lit;
  float innerBand = smoothstep(bevel * -0.19, bevel * -0.024, dist);
  glass *= dim1(1.0 - innerBand * (up + left * 0.6 + right * 0.3 + down * 0.15) * inner * 2.2);
  float deepBand = smoothstep(bevel * -0.73, bevel * -0.13, dist);
  glass *= dim1(1.0 - deepBand * left * inner * 2.0);
  float hx = (dist + bevel * 0.45) / (bevel * 0.26);
  float ring = exp(-hx * hx);
  glass *= dim1(1.0 - ring * (right * 0.9 + up * 0.5 + left * 0.4 + down * 0.3) * inner * 1.5);

  float fresnel = pow(clamp(1.0 - normal.z, 0.0, 1.0), 6.0);
  float rimW = max(uDevicePx * 1.1, scale) * uRimWidth;
  float rimLine = 1.0 - smoothstep(0.0, rimW * 1.6, abs(dist + rimW * 1.8));
  float fall = exp(-(ly / (30.0 * scale)) * (ly / (30.0 * scale)));
  float studio = right * right * fall * 0.9 + down * down * 0.2 + left * left * 0.55;
  float lightCos = dot(dir, lightDir);
  float facing = clamp(lightCos, 0.0, 1.0);
  float away = clamp(-lightCos, 0.0, 1.0);
  float aimed = facing * facing * 0.9 + away * away * 0.55;
  float lean = uLightMix * 0.4;
  float rimDir = mix(studio, aimed, lean);
  float front = mix(right, facing, lean);
  float back = mix(left, away, lean);

  float into = clamp(-dist / mirrorShape.x, 0.0, 1.0);
  float look = mirrorShape.y * (1.0 - into);
  vec2 rimAt = uCenter + local - dir * dist;
  vec2 across = vec2(-dir.y, dir.x) * mirrorShape.z * 0.7;
  bool mirrors = uMirror.x + uMirror.y > 0.0 && into < 1.0;
  float inside = min(uHalf.x, uHalf.y);
  vec3 seen = vec3(0.0);
  vec3 under = mirrors ? vec3(0.0) : uSurface;
  if (mirrors) {
    for (int i = 0; i < 3; i++) {
      float share = i == 0 ? uSeen.x : (i == 1 ? uSeen.y : uSeen.z);
      float ahead = look * (0.4 + 0.3 * float(i));
      vec2 at = rimAt + dir * ahead;
      seen += (around(at, mirrorShape.z) * 0.4 + around(at + across, mirrorShape.z) * 0.3 + around(at - across, mirrorShape.z) * 0.3) * share;
      vec2 below = rimAt - dir * min(ahead, inside);
      under += (around(below, mirrorShape.z) * 0.4 + around(below + across, mirrorShape.z) * 0.3 + around(below - across, mirrorShape.z) * 0.3) * share;
    }
  } else {
    seen = uSurface;
  }
  vec3 lies = abs(under - uSurface);
  under = mix(uSurface, under, smoothstep(uUnder.x, uUnder.y, max(max(lies.r, lies.g), lies.b)));
  float seenMax = max(max(seen.r, seen.g), seen.b);
  vec3 bounce = mix(vec3(1.0), seen / max(seenMax, 1e-3), smoothstep(0.08, 0.5, seenMax) * uBounce.y);
  vec3 rimCol = mix(vec3(1.0), bounce, down * 0.6);
  rimCol = mix(rimCol, bounce * uBounce.x, back * 0.85);
  glass += rimCol * (rimLine * rimDir * uRim + fresnel * front * uFresnel * step(0.001, uRim)) * lit;

  vec3 differs = (seen - under) * uSeen.w;
  float much = max(max(abs(differs.r), abs(differs.g)), abs(differs.b));
  vec3 hue = differs / max(much, 1e-4);
  much = min(much, 1.0);
  float band = pow(1.0 - into, uFall) * uMirror.y * smoothstep(0.0, rimW * 1.8, -dist);
  float mirror = mirrors ? min(lit * max(rimLine * uMirror.x, band), 1.0) * much : 0.0;
  glass *= 1.0 - max(-hue, 0.0) * mirror * uMirror.w;
  glass += max(clamp(under + hue, 0.0, 1.0) - glass, 0.0) * mirror;

  float glassL = max(dot(glass, vec3(0.2126, 0.7152, 0.0722)), 1e-4);
  float glowHere = glowAt;
  glass *= pow(glassL, 1.0 / (1.0 + glowHere)) / glassL;

  float white = uLight.w > 0.0 ? uLight.w * max(1.0 - length(local - uLight.xy) / max(uLight.z, 1e-3), 0.0) : 0.0;
  if (white > 0.0) glass = mix(glass, vec3(1.0), min(white, 1.0));

  glass += vec3(1.0, 0.92, 0.86) * smoothstep(0.72, 0.98, depth) * down * uCaustic * lit;

  glass = mix(glass, lineColor, smoothstep(-lineWidth - aa, -lineWidth + aa, dist) * lineAlpha);
  if (uOutlineWidth > 0.0) glass = mix(glass, uOutline.rgb, smoothstep(-uOutlineWidth - aa, -uOutlineWidth + aa, dist) * uOutline.a);
  if (uBezelShine > 0.0) {
    float toLight = abs(dir.x + dir.y);
    float along = max(-dist, 0.0) / (1.22 * uCssPx * sqrt(max(1.0, toLight)));
    if (along < 1.0) glass = mix(glass, vec3(1.0), uBezelShine * pow(min(1.0, toLight), 1.5) * (1.0 - pow(along, 1.5)));
  }
  vec4 col = mix(outsideCol, vec4(clamp(glass, 0.0, 1.0), 1.0), mask);
  fragColor = col * uOpacity;
}
