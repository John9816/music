// DuckMusic 液态玻璃真折射（Impeller ImageFilter.shader）。
//
// 坐标约定（Flutter 3.44 实测）：FlutterFragCoord 是全局设备像素坐标，
// u_size 是整屏 backdrop 纹理尺寸，u_texture 是整屏 backdrop。因此边缘
// 可以向玻璃体外采样，把背景线条在边缘处掰弯（与 iOS 液态玻璃一致），
// 中心近直通。玻璃体的全局矩形由 Dart 侧在 paint 时写入 u_rect。
//
// 模型：圆角矩形 SDF 求边缘法线，边缘带内按 smoothstep 剖面沿法线
// 向外偏移采样点（凸透镜边缘折射），附轻微色散、环形多点采样磨砂、
// 饱和度提升、tint 混合与边缘高光。
#include <flutter/runtime_effect.glsl>

precision highp float;

// 引擎写入：backdrop 纹理尺寸（设备 px）。必须是第一个 uniform。
uniform vec2 u_size;
// 玻璃体全局矩形 x, y, w, h（设备 px）。
uniform vec4 u_rect;
uniform float u_radius;     // 圆角半径（设备 px）
uniform float u_band;       // 折射边缘带宽（设备 px）
uniform float u_strength;   // 边缘最大采样偏移（设备 px）
uniform float u_frost;      // 磨砂采样半径（设备 px）
uniform float u_dispersion; // 色散系数（相对偏移量的比例）
uniform float u_tint_amount;
uniform vec4 u_tint;
uniform float u_saturation;
uniform float u_highlight;

// 引擎写入：整屏 backdrop。必须是第一个 sampler。
uniform sampler2D u_texture;

out vec4 frag_color;

float sdRoundRect(vec2 p, vec2 halfSize, float r) {
  vec2 q = abs(p) - (halfSize - r);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec4 sampleBackdrop(vec2 pos) {
  vec2 uv = pos / u_size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(u_texture, uv);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 halfSize = u_rect.zw * 0.5;
  vec2 center = u_rect.xy + halfSize;
  vec2 c = frag - center;
  float r = min(u_radius, min(halfSize.x, halfSize.y));

  float d = sdRoundRect(c, halfSize, r);
  float depth = -d; // 距边缘的内侧距离

  // SDF 数值梯度 = 边缘外法线。
  float e = 1.0;
  vec2 grad = vec2(
      sdRoundRect(c + vec2(e, 0.0), halfSize, r) -
          sdRoundRect(c - vec2(e, 0.0), halfSize, r),
      sdRoundRect(c + vec2(0.0, e), halfSize, r) -
          sdRoundRect(c - vec2(0.0, e), halfSize, r));
  vec2 normal = grad / max(length(grad), 0.0001);

  // 边缘剖面：边缘处 1、带宽内侧 0，两端斜率为 0，背景线条平滑掰弯。
  float t = clamp(1.0 - depth / max(u_band, 1.0), 0.0, 1.0);
  float bend = t * t * (3.0 - 2.0 * t);
  vec2 offset = normal * (u_strength * bend);
  vec2 base = frag + offset;

  // 中心采样带色散：红/蓝通道沿法线反向微错。
  vec2 ca = offset * u_dispersion;
  vec4 centerSample = sampleBackdrop(base);
  vec3 color = vec3(
      sampleBackdrop(base + ca).r,
      centerSample.g,
      sampleBackdrop(base - ca).b);

  // 磨砂：8 向环形采样，权重低于中心，避免重影过强。
  if (u_frost > 0.01) {
    float f = u_frost;
    vec3 ring = vec3(0.0);
    ring += sampleBackdrop(base + vec2(f, 0.0)).rgb;
    ring += sampleBackdrop(base + vec2(-f, 0.0)).rgb;
    ring += sampleBackdrop(base + vec2(0.0, f)).rgb;
    ring += sampleBackdrop(base + vec2(0.0, -f)).rgb;
    float diag = f * 0.7071;
    ring += sampleBackdrop(base + vec2(diag, diag)).rgb;
    ring += sampleBackdrop(base + vec2(-diag, diag)).rgb;
    ring += sampleBackdrop(base + vec2(diag, -diag)).rgb;
    ring += sampleBackdrop(base + vec2(-diag, -diag)).rgb;
    color = mix(color, ring * 0.125, 0.55);
  }

  // 饱和度（液态玻璃透出的背景更鲜活）。
  float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
  color = mix(vec3(luma), color, u_saturation);

  // tint：深浅色由 Dart 侧传入，amount 已按主题调好。
  color = mix(color, u_tint.rgb, u_tint_amount);

  // 边缘高光：整圈弱 rim + 朝上边缘强光（光源在上方）。
  float rim = pow(t, 3.0);
  float topLight = max(dot(normal, vec2(0.0, -1.0)), 0.0);
  color += vec3(1.0) * (rim * (0.35 + 0.65 * topLight) * u_highlight);

  frag_color = vec4(color, centerSample.a);
}
