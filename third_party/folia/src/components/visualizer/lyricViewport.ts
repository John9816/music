// DuckMusic: reserve native player controls without cropping the canvas background.
export interface LyricInsets { top: number; bottom: number; }
export function lyricViewport(height: number, insets: Partial<LyricInsets> = {}) {
    const top = Math.min(Math.max(0, height - 1), Math.max(0, insets.top || 0));
    const bottom = Math.min(Math.max(0, height - top - 1), Math.max(0, insets.bottom || 0));
    return { top, bottom, height: Math.max(1, height - top - bottom) };
}
export function lyricRegion<T extends { cx: number; cy: number; w: number; h: number }>(region: T, height: number, insets: Partial<LyricInsets>) {
    const viewport = lyricViewport(height, insets);
    const w = Math.min(region.w, .84), h = Math.min(region.h, .88);
    return { ...region, w,
        cx: Math.max(.08 + w / 2, Math.min(.92 - w / 2, region.cx)),
        cy: (viewport.top + Math.max(h / 2, Math.min(1 - h / 2, region.cy)) * viewport.height) / height,
        h: h * viewport.height / height,
    };
}
