shader_type canvas_item;

// D4 统一 1px 外描边：六层部件先合成到同一张 SubViewport，再由这一层着色器
// 在最终图层统一加边。这样拼接口不会累加描边（构想 §4 的工程坑 1）。
//
// 注意：描边像素取自「纹理里本来透明的邻格」，因此 SubViewport 必须比 48×48
// 角色画布四周各留出 ≥1px 边距（本原型留 4px），否则贴边处会被裁掉。

uniform bool outline_enabled = true;
uniform vec4 outline_color : source_color = vec4(0.106, 0.082, 0.125, 1.0);
uniform float outline_alpha : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 base = COLOR;
	if (!outline_enabled || base.a > 0.5) {
		COLOR = base;
	} else {
		vec2 step_px = TEXTURE_PIXEL_SIZE;
		float neighbor_alpha = 0.0;
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				if (x == 0 && y == 0) {
					continue;
				}
				vec2 offset = vec2(float(x), float(y)) * step_px;
				neighbor_alpha = max(neighbor_alpha, texture(TEXTURE, UV + offset).a);
			}
		}
		if (neighbor_alpha > 0.5) {
			COLOR = vec4(outline_color.rgb, outline_alpha);
		} else {
			COLOR = base;
		}
	}
}
