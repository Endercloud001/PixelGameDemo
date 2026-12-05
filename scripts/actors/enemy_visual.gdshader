shader_type canvas_item;

// 敌人占位色块的轻量调色（#12）：受击闪白、死亡灰度 + 透明度渐变。
//
// 只在 fragment 里做逐像素调色，不引入贴图、粒子或额外绘制调用；
// 参数由 Enemy 每物理 tick 写入，shader 自身不做任何计时。
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float grayscale : hint_range(0.0, 1.0) = 0.0;
uniform float alpha : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 base = COLOR;
	float luminance = dot(base.rgb, vec3(0.299, 0.587, 0.114));
	base.rgb = mix(base.rgb, vec3(luminance), grayscale);
	base.rgb = mix(base.rgb, vec3(1.0), flash);
	base.a *= alpha;
	COLOR = base;
}
