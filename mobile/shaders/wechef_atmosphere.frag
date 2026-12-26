#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uNight; // 0.0 = Luminous Silk Peach-Porcelain Day, 1.0 = Velvet Dusk-Plum Night

out vec4 fragColor;

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
    mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
    f.y
  );
}

float fbm(vec2 p) {
  float v = 0.0;
  float amp = 0.5;
  for (int i = 0; i < 4; i++) {
    v += amp * noise(p);
    p = p * 2.02 + vec2(13.7, 7.4);
    amp *= 0.5;
  }
  return v;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));
  float aspect = uSize.x / max(uSize.y, 1.0);
  vec2 p = vec2((uv.x - 0.5) * aspect, uv.y);

  // Smooth seamless periodic phase (uTime arrives in 0..2*PI) so the flowing gradient loops with zero jump
  float phase = uTime;
  vec2 flowOffset1 = vec2(cos(phase) * 0.32, sin(phase) * 0.24);
  vec2 flowOffset2 = vec2(sin(phase * 1.0 + 1.4) * 0.28, -cos(phase * 1.0 + 0.8) * 0.22);

  float drift = fbm(vec2(uv.x * 1.45, uv.y * 1.65) + flowOffset1);
  float silk = fbm(vec2(uv.x * 2.35, uv.y * 2.20) + flowOffset2 + vec2(drift * 0.55, -drift * 0.35));
  // Diagonal fluid silk ribbons that glide gracefully across the viewport
  float ribbonA = sin((uv.x * 2.4 - uv.y * 1.9) * 3.14159 + phase + drift * 2.2) * 0.5 + 0.5;
  float ribbonB = cos((uv.x * 1.8 + uv.y * 2.6) * 3.14159 - phase + silk * 1.9) * 0.5 + 0.5;
  ribbonA = smoothstep(0.18, 0.88, ribbonA);
  ribbonB = smoothstep(0.22, 0.90, ribbonB);

  // === DAY: Luminous Morning Silk-Peach Porcelain with Flowing Liquid-Light Currents ===
  // #FDFBF9 ivory top -> #FCECE1 peach-blossom glow -> #F9DFCE champagne-apricot -> #F5ECE6 porcelain-rose mist
  vec3 dayTop = vec3(0.992, 0.984, 0.976);      // #FDFBF9
  vec3 dayUpper = vec3(0.988, 0.922, 0.876);    // #FCEBE0
  vec3 dayCenter = vec3(0.978, 0.862, 0.788);   // #F9DCC9
  vec3 dayLow = vec3(0.961, 0.918, 0.896);      // #F5EAE4

  vec3 dayCol = mix(dayTop, dayUpper, smoothstep(0.02, 0.36, uv.y));
  dayCol = mix(dayCol, dayCenter, smoothstep(0.26, 0.58, uv.y) * (1.0 - smoothstep(0.62, 0.92, uv.y)) * 0.66);
  dayCol = mix(dayCol, dayLow, smoothstep(0.56, 0.98, uv.y));

  // Flowing apricot-silk & rose-pearl aurora currents (clearly visible fluid silk bands)
  dayCol = mix(dayCol, vec3(0.996, 0.858, 0.768), ribbonA * 0.34);
  dayCol = mix(dayCol, vec3(0.984, 0.916, 0.904), ribbonB * 0.28);

  // Drifting sunlit silk orbs gliding softly across upper-center, window-right & lower-left
  vec2 bloomCenter = vec2(0.18 * sin(phase), 0.38 + 0.11 * cos(phase));
  float centerBloom = exp(-length((p - bloomCenter) * vec2(1.00, 1.28)) * 1.85);
  dayCol = mix(dayCol, vec3(0.998, 0.862, 0.775), centerBloom * 0.56);

  vec2 windowPos = vec2(0.30 * aspect + 0.12 * cos(phase + 0.8), 0.12 + 0.09 * sin(phase));
  float windowGlow = exp(-length(p - windowPos) * 1.95);
  dayCol = mix(dayCol, vec3(1.0, 0.988, 0.972), windowGlow * 0.60);

  vec2 rosePos = vec2(-0.28 * aspect + 0.14 * sin(phase + 2.1), 0.80 + 0.09 * cos(phase + 1.2));
  float roseBounce = exp(-length(p - rosePos) * 1.85);
  dayCol = mix(dayCol, vec3(0.972, 0.868, 0.848), roseBounce * 0.48);

  // Ethereal silk-light caustic ripple
  dayCol += vec3(0.020, 0.014, 0.010) * (drift - 0.5) + vec3(0.013, 0.009, 0.007) * (silk - 0.5);

  // === NIGHT: Flowing Graphite Starlight -> Silver Moon-Mist -> Warm Champagne Hearth ===
  // Rich, unmistakably layered gradient with flowing liquid-silk currents (zero garish blue!)
  // #07080B deep night zenith -> #1D212A silver-slate mist -> #2A2E37 luminous moon-smoke -> #241D18 warm hearth bronze
  vec3 nightTop = vec3(0.028, 0.032, 0.044);    // #07080B
  vec3 nightUpper = vec3(0.118, 0.132, 0.162);  // #1E2229
  vec3 nightMid = vec3(0.168, 0.182, 0.214);    // #2B2E37
  vec3 nightLow = vec3(0.148, 0.118, 0.098);    // #261E19 (subtle warm bronze dusk base)

  vec3 nightCol = mix(nightTop, nightUpper, smoothstep(0.00, 0.36, uv.y));
  nightCol = mix(nightCol, nightMid, smoothstep(0.24, 0.56, uv.y) * (1.0 - smoothstep(0.62, 0.92, uv.y)) * 0.82);
  nightCol = mix(nightCol, nightLow, smoothstep(0.56, 0.99, uv.y));

  // Visibly flowing diagonal silver-pearl & champagne-smoke liquid-silk currents
  nightCol += vec3(0.115, 0.125, 0.148) * ribbonA * 0.62;
  nightCol += vec3(0.145, 0.118, 0.094) * ribbonB * 0.46;

  // Flowing silver-ivory moonlit cloud halo drifting gently from the upper-right sky
  vec2 moonPos = vec2(0.30 * aspect + 0.08 * sin(phase), 0.15 + 0.06 * cos(phase));
  float moonHalo = exp(-length(p - moonPos) * 1.72);
  nightCol += vec3(0.38, 0.41, 0.47) * moonHalo * 0.36;

  // Drifting mid-left pearl-graphite aurora swell (gives clear diagonal depth & flow)
  vec2 nebulaCenter = vec2(-0.20 * aspect + 0.15 * cos(phase), 0.45 + 0.11 * sin(phase));
  float nebula = exp(-length((p - nebulaCenter) * vec2(0.95, 1.25)) * 1.78);
  nightCol += vec3(0.20, 0.215, 0.255) * nebula * 0.40;

  // Breathing warm champagne-amber hearth glow sweeping across the lower third
  vec2 hearthPos = vec2(0.18 * sin(phase + 1.4), 0.86 + 0.07 * cos(phase));
  float hearthGlow = exp(-length((p - hearthPos) * vec2(0.85, 1.35)) * 1.85);
  nightCol += vec3(0.72, 0.50, 0.30) * hearthGlow * 0.22;

  nightCol += vec3(0.022, 0.024, 0.028) * (drift - 0.5) + vec3(0.015, 0.016, 0.019) * (silk - 0.5);

  vec3 col = mix(dayCol, nightCol, clamp(uNight, 0.0, 1.0));
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
