// DuckMusic 播放页封面舞台：上部封面保持清晰，向下渐进模糊并压暗，
// 让歌词/控件区与封面融为一体（设计语言参考 TuneFreeNext 5.0 的
// player_artwork 舞台思路，参数与实现为自研）。
//
// 坐标约定与 liquid_glass.frag 一致：FlutterFragCoord 全局设备像素，
// u_size 整屏 backdrop 尺寸，u_texture 整屏 backdrop。
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 u_size;
// 舞台矩形 x, y, w, h（设备 px）。
uniform vec4 u_rect;
// 模糊起始/结束位置（相对舞台高度 0..1）。
uniform float u_blur_start;
uniform float u_blur_end;
// 最大模糊半径（设备 px）。
uniform float u_max_radius;
// 底部压暗强度 0..1。
uniform float u_darken;
// 饱和度提升。
uniform float u_saturation;

uniform sampler2D u_texture;

out vec4 frag_color;

vec4 sampleBackdrop(vec2 pos) {
  vec2 uv = clamp(pos / u_size, vec2(0.001), vec2(0.999));
  return texture(u_texture, uv);
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  float t = clamp((pos.y - u_rect.y) / max(u_rect.w, 1.0), 0.0, 1.0);
  float ramp = smoothstep(u_blur_start, u_blur_end, t);
  float radius = u_max_radius * pow(ramp, 1.6);

  vec4 color;
  if (radius < 0.75) {
    color = sampleBackdrop(pos);
  } else {
    // 双环 12 点采样近似高斯，半径随 t 渐进增大。
    vec4 sum = sampleBackdrop(pos) * 0.20;
    float weight = 0.20;
    for (int i = 0; i < 8; i++) {
      float a = float(i) * 0.7853981;
      vec2 off = vec2(cos(a), sin(a)) * radius;
      sum += sampleBackdrop(pos + off) * 0.075;
      weight += 0.075;
    }
    for (int i = 0; i < 4; i++) {
      float a = float(i) * 1.5707963 + 0.3926991;
      vec2 off = vec2(cos(a), sin(a)) * radius * 0.5;
      sum += sampleBackdrop(pos + off) * 0.05;
      weight += 0.05;
    }
    color = sum / weight;
  }

  float lum = dot(color.rgb, vec3(0.2126, 0.7152, 0.0722));
  color.rgb = mix(vec3(lum), color.rgb, u_saturation);
  color.rgb *= 1.0 - u_darken * ramp;
  frag_color = color;
}
