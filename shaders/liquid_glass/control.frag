#version 460 core

// Ported from bilalgursen/liquid-glass@476bd84 (MIT), the FRAGMENT shader of
// src/components/liquid-glass/controls/glass/runtime.ts, which the kit asks
// to keep as written: expressions and constants are untouched. For Flutter
// the backdrop arrives through a BackdropFilter instead of a texture, mip
// reads become a four-tap box, fwidth() becomes one device pixel, and Flutter
// paints the control's track below the filter and its foreground above it.
// The rounded box's distance is gathered into boxD() as written, and a
// droplet (uDrop) melts into it with the kit's smooth union (engine.ts melt).

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uGlobal;
uniform vec2 uCanvasPx;
uniform float uUnit;
uniform vec2 uCenter;
uniform vec2 uStretch;
uniform vec2 uHalf;
uniform float uRadius;
uniform float uBevel;
uniform float uRefract;
uniform vec2 uShift;
uniform float uMag;
uniform float uDisp;
uniform float uBlurC;
uniform float uBlurE;
uniform float uBlurShift;
uniform vec3 uSurface;
uniform float uTopRefl;
uniform vec3 uFrostCenter;
uniform vec3 uFrostEdge;
uniform float uFrost;
uniform float uInner;
uniform vec2 uLightDir;
uniform float uLightMix;
uniform float uDevicePx;
uniform float uRim;
uniform float uCaustic;
uniform vec4 uLight;
uniform float uLensOn;
uniform float uShSoft;
uniform float uShOff;
uniform float uShOp;
// A droplet left behind by the lens: centre from the lens centre, radius and
// bridge softness, in design units. uDrop.z = 0: none.
uniform vec4 uDrop;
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

vec2 texAt(vec2 at) {
  vec2 q = (at + origin()) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  q.y = 1.0 - q.y;
#endif
  return q;
}

vec2 clampTexAt(vec2 at) {
  vec2 o = origin();
  // Keep reads off the blur padding past the viewport's right and bottom.
  vec2 hi = wholeTarget() && uViewportPx.x > 0.0 && uViewportPx.y > 0.0
      ? min(uSize, uViewportPx)
      : uSize;
  return clamp(at + o, vec2(0.5), hi - vec2(0.5)) - o;
}

vec4 readLod(vec2 st, float lod) {
  if (lod < 0.25) return texture(uBack, st);
  vec2 o = 0.5 * exp2(lod) / uSize;
  return 0.25 * (texture(uBack, st + vec2(-o.x, -o.y)) + texture(uBack, st + vec2(o.x, -o.y)) +
                 texture(uBack, st + vec2(-o.x, o.y)) + texture(uBack, st + vec2(o.x, o.y)));
}

float boxD(vec2 l) {
  vec2 q = ( ( abs( l ) - uHalf ) + vec2( uRadius ) );
  return ( ( length( max( q, 0.0 ) ) + min( max( q.x, q.y ), 0.0 ) ) - uRadius );
}

float melt(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
  return mix(a, b, h) - k * h * (1.0 - h);
}

float lensD(vec2 l) {
  float d = boxD(l);
  if (uDrop.z <= 0.0) return d;
  return melt(length(l * uStretch - uDrop.xy) - uDrop.z, d, max(uDrop.w, 1e-3));
}

float heightAt(vec2 l) {
  return sqrt( ( 1.0 - pow( ( 1.0 - pow( clamp( ( ( - lensD( l ) ) / uBevel ), 0.0, 1.0 ), 0.7142857142857143 ) ), 2.0 ) ) );
}

void main() {
  vec2 o = origin();
  vec2 px = FlutterFragCoord().xy - o;
  vec2 p = ( px / vec2( uUnit ) );
  vec4 base = texture( uBack, texAt( px ) );

  vec2 local = ( ( p - uCenter ) / uStretch );
  float dist = lensD( local );

  float h = heightAt( local );
  vec3 normal = normalize( vec3( ( - ( ( vec2( ( heightAt( local + vec2( 1.25, 0.0 ) ) - h ), ( heightAt( local + vec2( 0.0, 1.25 ) ) - h ) ) / vec2( 1.25 ) ) * vec2( 42.0 ) ) ), 1.0 ) );
  float depth = clamp( ( 1.0 - h ), 0.0, 1.0 );
  float edge = smoothstep( ( uBevel * 0.35 ), 0.0, ( - dist ) );
  vec2 sdfDir = normalize( vec2( ( lensD( local + vec2( 1.25, 0.0 ) ) - dist ), ( lensD( local + vec2( 0.0, 1.25 ) ) - dist ) ) );

  vec2 refr = ( - ( ( sdfDir * vec2( uRefract ) ) * vec2( pow( edge, 1.6 ) ) ) );
  vec2 origin = ( uCenter + uShift );
  vec2 magnified = ( local * vec2( ( 1.0 / ( ( uMag * h ) + 1.0 ) ) ) );
  vec2 atG = ( ( ( origin + magnified ) + refr ) * vec2( uUnit ) );
  float disp = ( uDisp * 0.35 );
  vec2 atR = ( ( ( origin + magnified ) + ( refr * vec2( ( disp + 1.0 ) ) ) ) * vec2( uUnit ) );
  vec2 atB = ( ( ( origin + magnified ) + ( refr * vec2( ( 1.0 - disp ) ) ) ) * vec2( uUnit ) );
  float lod = max( ( mix( uBlurC, uBlurE, pow( edge, 1.3 ) ) + uBlurShift ), 0.0 );
  vec4 texelR = readLod( texAt( clampTexAt( atR ) ), lod );
  vec4 texelG = readLod( texAt( clampTexAt( atG ) ), lod );
  vec4 texelB = readLod( texAt( clampTexAt( atB ) ), lod );
  vec3 glass = vec3( ( texelR.xyz + ( vec3( ( 1.0 - texelR.w ) ) * uSurface ) ).x, ( texelG.xyz + ( vec3( ( 1.0 - texelG.w ) ) * uSurface ) ).y, ( texelB.xyz + ( vec3( ( 1.0 - texelB.w ) ) * uSurface ) ).z );

  float nx = ( local.x / uHalf.x );
  glass = ( glass * pow( clamp( ( vec3( 1.0 ) - ( vec3( 1.0, 1.0, 0.72 ) * vec3( ( ( ( ( smoothstep( 0.75, -0.05, ( local.y / uHalf.y ) ) * ( ( nx * -0.12 ) + 1.0 ) ) * uTopRefl ) * 0.6 ) + 0.02 ) ) ) ), vec3( 0.0 ), vec3( 1.0 ) ), vec3( 0.45454545454545453 ) ) );

  glass = mix( glass, mix( uFrostCenter, uFrostEdge, pow( depth, 1.6 ) ), uFrost );

  float up = clamp( ( - sdfDir.y ), 0.0, 1.0 );
  float left = clamp( ( - sdfDir.x ), 0.0, 1.0 );
  float right = clamp( sdfDir.x, 0.0, 1.0 );
  float down = clamp( sdfDir.y, 0.0, 1.0 );
  glass = ( glass * vec3( pow( clamp( ( 1.0 - ( ( ( smoothstep( ( uBevel * -0.19 ), ( uBevel * -0.024 ), dist ) * ( ( ( up + ( left * 0.6 ) ) + ( right * 0.3 ) ) + ( down * 0.15 ) ) ) * uInner ) * 2.2 ) ), 0.0, 1.0 ), 0.45454545454545453 ) ) );
  glass = ( glass * vec3( pow( clamp( ( 1.0 - ( ( ( smoothstep( ( uBevel * -0.73 ), ( uBevel * -0.13 ), dist ) * left ) * uInner ) * 2.0 ) ), 0.0, 1.0 ), 0.45454545454545453 ) ) );
  glass = ( glass * vec3( pow( clamp( ( 1.0 - ( ( ( exp( ( - pow( ( ( dist + ( uBevel * 0.45 ) ) / ( uBevel * 0.26 ) ), 2.0 ) ) ) * ( ( ( ( right * 0.9 ) + ( up * 0.5 ) ) + ( left * 0.4 ) ) + ( down * 0.3 ) ) ) * uInner ) * 1.5 ) ), 0.0, 1.0 ), 0.45454545454545453 ) ) );

  float lightCos = dot( sdfDir, uLightDir );
  float facing = clamp( lightCos, 0.0, 1.0 );
  vec3 rimCol = mix( vec3( 1.0, 1.0, 1.0 ), mix( vec3( 0.82, 0.9, 1.08 ), vec3( 1.2, 0.95, 0.78 ), smoothstep( 0.1, -0.5, nx ) ), ( down * 0.6 ) );
  float away = clamp( ( - lightCos ), 0.0, 1.0 );
  float lean = ( uLightMix * 0.4 );
  rimCol = mix( rimCol, vec3( 0.12, 0.6, 1.2 ), ( mix( left, away, lean ) * 0.85 ) );
  float rimW = max( ( uDevicePx * 1.1 ), 1.0 );
  glass = ( glass + ( rimCol * vec3( ( ( ( smoothstep( ( rimW * 1.6 ), 0.0, abs( ( dist + ( rimW * 1.8 ) ) ) ) * mix( ( ( ( ( pow( right, 2.0 ) * exp( ( - pow( ( local.y / 30.0 ), 2.0 ) ) ) ) * 0.9 ) + ( pow( down, 2.0 ) * 0.2 ) ) + ( pow( left, 2.0 ) * 0.55 ) ), ( ( pow( facing, 2.0 ) * 0.9 ) + ( pow( away, 2.0 ) * 0.55 ) ), lean ) ) * uRim ) + ( ( pow( clamp( ( 1.0 - normal.z ), 0.0, 1.0 ), 6.0 ) * mix( right, facing, lean ) ) * 0.02 ) ) ) ) );

  glass = ( glass + ( vec3( 1.0, 0.92, 0.86 ) * vec3( ( ( smoothstep( 0.72, 0.98, depth ) * down ) * uCaustic ) ) ) );

  glass = mix( glass, vec3( 1.0, 1.0, 1.0 ), ( uLight.w * max( ( 1.0 - ( length( ( ( p - uCenter ) - uLight.xy ) ) / max( uLight.z, 0.001 ) ) ), 0.0 ) ) );

  float aa = max( uDevicePx, 0.0001 );
  float mask = ( smoothstep( aa, ( - aa ), dist ) * uLensOn );

  float keep = pow( clamp( ( 1.0 - ( ( clamp( ( ( ( ( ( 1.0 - smoothstep( -6.0, uShSoft, lensD( local - vec2( 0.0, uShOff ) ) ) ) * uShOp ) + ( ( 1.0 - smoothstep( -10.0, ( uShSoft * 1.5 ), lensD( local - vec2( 0.0, ( uShOff * 1.6 ) ) ) ) ) * uShOp ) ) * ( ( smoothstep( -0.1, 0.9, ( local.y / uHalf.y ) ) * 0.92 ) + 0.08 ) ) * smoothstep( -4.0, 14.0, dist ) ), 0.0, 0.85 ) * smoothstep( 0.0, 14.0, min( min( px.x, px.y ), min( ( uCanvasPx.x - px.x ), ( uCanvasPx.y - px.y ) ) ) ) ) * uLensOn ) ), 0.0, 1.0 ), 0.45454545454545453 );

  vec4 col = mix( vec4( ( base.xyz * vec3( keep ) ), ( base.w + ( ( 1.0 - base.w ) * ( 1.0 - keep ) ) ) ), vec4( clamp( glass, vec3( 0.0 ), vec3( 1.0 ) ), 1.0 ), mask );
  fragColor = max( vec4( col.xyz, col.w ), 0.0 );
}
