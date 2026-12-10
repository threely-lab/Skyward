#version 460 core

// Ported from bilalgursen/liquid-glass@476bd84 (MIT), the FRAGMENT shader of
// src/components/liquid-glass/controls/glass/runtime.ts, which the kit asks
// to keep as written: expressions and constants are untouched. For Flutter
// the control's own layer arrives as the input of an ImageFiltered instead of
// a texture, mip reads become a four-tap box, fwidth() becomes one device
// pixel, and the foreground layer is painted by Flutter above the filter.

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

uniform sampler2D uBack;

out vec4 fragColor;

vec2 origin() {
  vec2 off = abs(uSize - uCanvasPx);
  return (off.x < 2.0 && off.y < 2.0) ? vec2(0.0) : uGlobal;
}

vec2 texAt(vec2 at) {
  vec2 q = (at + origin()) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  q.y = 1.0 - q.y;
#endif
  return q;
}

vec4 readLod(vec2 st, float lod) {
  if (lod < 0.25) return texture(uBack, st);
  vec2 o = 0.5 * exp2(lod) / uSize;
  return 0.25 * (texture(uBack, st + vec2(-o.x, -o.y)) + texture(uBack, st + vec2(o.x, -o.y)) +
                 texture(uBack, st + vec2(-o.x, o.y)) + texture(uBack, st + vec2(o.x, o.y)));
}

void main() {
  vec2 o = origin();
  vec2 px = FlutterFragCoord().xy - o;
  vec2 p = ( px / vec2( uUnit ) );
  vec4 base = texture( uBack, texAt( px ) );

  vec2 local = ( ( p - uCenter ) / uStretch );
  vec2 q = ( ( abs( local ) - uHalf ) + vec2( uRadius ) );
  float dist = ( ( length( max( q, 0.0 ) ) + min( max( q.x, q.y ), 0.0 ) ) - uRadius );

  vec2 qH = ( ( abs( local ) - uHalf ) + vec2( uRadius ) );
  float h = sqrt( ( 1.0 - pow( ( 1.0 - pow( clamp( ( ( - ( ( length( max( qH, 0.0 ) ) + min( max( qH.x, qH.y ), 0.0 ) ) - uRadius ) ) / uBevel ), 0.0, 1.0 ), 0.7142857142857143 ) ), 2.0 ) ) );
  vec2 qHx = ( ( abs( ( local + vec2( 1.25, 0.0 ) ) ) - uHalf ) + vec2( uRadius ) );
  vec2 qHy = ( ( abs( ( local + vec2( 0.0, 1.25 ) ) ) - uHalf ) + vec2( uRadius ) );
  vec3 normal = normalize( vec3( ( - ( ( vec2( ( sqrt( ( 1.0 - pow( ( 1.0 - pow( clamp( ( ( - ( ( length( max( qHx, 0.0 ) ) + min( max( qHx.x, qHx.y ), 0.0 ) ) - uRadius ) ) / uBevel ), 0.0, 1.0 ), 0.7142857142857143 ) ), 2.0 ) ) ) - h ), ( sqrt( ( 1.0 - pow( ( 1.0 - pow( clamp( ( ( - ( ( length( max( qHy, 0.0 ) ) + min( max( qHy.x, qHy.y ), 0.0 ) ) - uRadius ) ) / uBevel ), 0.0, 1.0 ), 0.7142857142857143 ) ), 2.0 ) ) ) - h ) ) / vec2( 1.25 ) ) * vec2( 42.0 ) ) ), 1.0 ) );
  float depth = clamp( ( 1.0 - h ), 0.0, 1.0 );
  float edge = smoothstep( ( uBevel * 0.35 ), 0.0, ( - dist ) );
  vec2 qDx = ( ( abs( ( local + vec2( 1.25, 0.0 ) ) ) - uHalf ) + vec2( uRadius ) );
  vec2 qDy = ( ( abs( ( local + vec2( 0.0, 1.25 ) ) ) - uHalf ) + vec2( uRadius ) );
  vec2 sdfDir = normalize( vec2( ( ( ( length( max( qDx, 0.0 ) ) + min( max( qDx.x, qDx.y ), 0.0 ) ) - uRadius ) - dist ), ( ( ( length( max( qDy, 0.0 ) ) + min( max( qDy.x, qDy.y ), 0.0 ) ) - uRadius ) - dist ) ) );

  vec2 refr = ( - ( ( sdfDir * vec2( uRefract ) ) * vec2( pow( edge, 1.6 ) ) ) );
  vec2 origin = ( uCenter + uShift );
  vec2 magnified = ( local * vec2( ( 1.0 / ( ( uMag * h ) + 1.0 ) ) ) );
  vec2 atG = ( ( ( origin + magnified ) + refr ) * vec2( uUnit ) );
  float disp = ( uDisp * 0.35 );
  vec2 atR = ( ( ( origin + magnified ) + ( refr * vec2( ( disp + 1.0 ) ) ) ) * vec2( uUnit ) );
  vec2 atB = ( ( ( origin + magnified ) + ( refr * vec2( ( 1.0 - disp ) ) ) ) * vec2( uUnit ) );
  vec2 lo = vec2( 0.0005 ) * uCanvasPx;
  vec2 hi = vec2( 0.9995 ) * uCanvasPx;
  float lod = max( ( mix( uBlurC, uBlurE, pow( edge, 1.3 ) ) + uBlurShift ), 0.0 );
  vec4 texelR = readLod( texAt( clamp( atR, lo, hi ) ), lod );
  vec4 texelG = readLod( texAt( clamp( atG, lo, hi ) ), lod );
  vec4 texelB = readLod( texAt( clamp( atB, lo, hi ) ), lod );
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

  vec2 qNear = ( ( abs( ( local - vec2( 0.0, uShOff ) ) ) - uHalf ) + vec2( uRadius ) );
  vec2 qFar = ( ( abs( ( local - vec2( 0.0, ( uShOff * 1.6 ) ) ) ) - uHalf ) + vec2( uRadius ) );
  float keep = pow( clamp( ( 1.0 - ( ( clamp( ( ( ( ( ( 1.0 - smoothstep( -6.0, uShSoft, ( ( length( max( qNear, 0.0 ) ) + min( max( qNear.x, qNear.y ), 0.0 ) ) - uRadius ) ) ) * uShOp ) + ( ( 1.0 - smoothstep( -10.0, ( uShSoft * 1.5 ), ( ( length( max( qFar, 0.0 ) ) + min( max( qFar.x, qFar.y ), 0.0 ) ) - uRadius ) ) ) * uShOp ) ) * ( ( smoothstep( -0.1, 0.9, ( local.y / uHalf.y ) ) * 0.92 ) + 0.08 ) ) * smoothstep( -4.0, 14.0, dist ) ), 0.0, 0.85 ) * smoothstep( 0.0, 14.0, min( min( px.x, px.y ), min( ( uCanvasPx.x - px.x ), ( uCanvasPx.y - px.y ) ) ) ) ) * uLensOn ) ), 0.0, 1.0 ), 0.45454545454545453 );

  vec4 col = mix( vec4( ( base.xyz * vec3( keep ) ), ( base.w + ( ( 1.0 - base.w ) * ( 1.0 - keep ) ) ) ), vec4( clamp( glass, vec3( 0.0 ), vec3( 1.0 ) ), 1.0 ), mask );
  fragColor = max( vec4( col.xyz, col.w ), 0.0 );
}
