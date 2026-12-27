"""SDF-based Liquid Glass iOS app icon generator for Skylark Wallet."""

from __future__ import annotations

import argparse
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageCms, ImageDraw
from scipy.ndimage import gaussian_filter, map_coordinates

DEFAULT_OUTPUT_DIR = (
    Path(__file__).resolve().parent.parent
    / "ios"
    / "SkylarkWallet"
    / "Resources"
    / "Assets.xcassets"
    / "AppIcon.appiconset"
)

VIEWPORT = 80.0
FINAL_SIZE = 1024
RENDER_SCALE = 2
HI_SIZE = FINAL_SIZE * RENDER_SCALE

# Normalized top-leaning global light direction (matches iOS vertical lighting)
_RAW_LIGHT = np.array([-0.18, -0.98], dtype=np.float32)
LIGHT_DIR: tuple[float, float] = tuple(
    (_RAW_LIGHT / float(np.linalg.norm(_RAW_LIGHT))).tolist()
)

# Base silhouette (centered Android barcode card motif)
CARD_CX = 40.0
CARD_CY = 40.0
CARD_HALF_W = 32.0
CARD_HALF_H = 20.0
CARD_RADIUS = 4.5

BAR_Y0 = 26.0
BAR_Y1 = 50.0
BAR_CY = (BAR_Y0 + BAR_Y1) * 0.5
BAR_HALF_H = (BAR_Y1 - BAR_Y0) * 0.5
BAR_WIDTHS = [3.0, 1.5, 3.0, 1.5, 4.0, 1.5, 3.0, 1.5, 4.0, 1.5, 3.0]
BAR_GAP = 2.0
BAR_START_X = 16.25
BAR_RADIUS = 0.35


@lru_cache(maxsize=1)
def srgb_icc_profile() -> bytes:
    """Return embedded sRGB ICC profile bytes for consistent color reproduction."""
    profile = ImageCms.createProfile("sRGB")
    return ImageCms.ImageCmsProfile(profile).tobytes()


def save_png(img: Image.Image, path: Path) -> None:
    img.save(path, format="PNG", icc_profile=srgb_icc_profile())


def hex_rgb(value: str) -> np.ndarray:
    value = value.lstrip("#")
    return (
        np.array(
            [int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16)],
            dtype=np.float32,
        )
        / 255.0
    )


def clamp01(x: np.ndarray) -> np.ndarray:
    return np.clip(x, 0.0, 1.0)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = clamp01((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def blend_over(
    dst_rgb: np.ndarray, src_rgb: np.ndarray, src_alpha: np.ndarray
) -> np.ndarray:
    a = src_alpha[..., None]
    return dst_rgb * (1.0 - a) + src_rgb * a


def screen_blend(
    dst_rgb: np.ndarray, src_rgb: np.ndarray, strength: np.ndarray
) -> np.ndarray:
    s = src_rgb * strength[..., None]
    return 1.0 - (1.0 - dst_rgb) * (1.0 - s)


def make_grid(size: int) -> tuple[np.ndarray, np.ndarray]:
    coords = (np.arange(size, dtype=np.float32) + 0.5) * (VIEWPORT / size)
    yy, xx = np.meshgrid(coords, coords, indexing="ij")
    return xx, yy


def rounded_rect_sdf_and_normal(
    xx: np.ndarray,
    yy: np.ndarray,
    cx: float,
    cy: float,
    half_w: float,
    half_h: float,
    radius: float,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Exact rounded-box SDF (in viewport units) and outward unit normal."""
    px = xx - cx
    py = yy - cy
    bx = half_w - radius
    by = half_h - radius
    qx = np.abs(px) - bx
    qy = np.abs(py) - by

    ox = np.maximum(qx, 0.0)
    oy = np.maximum(qy, 0.0)
    outside_dist = np.hypot(ox, oy)
    inside_dist = np.minimum(np.maximum(qx, qy), 0.0)
    sdf = outside_dist + inside_dist - radius

    # Analytic outward normal
    sx = np.where(px >= 0.0, 1.0, -1.0).astype(np.float32)
    sy = np.where(py >= 0.0, 1.0, -1.0).astype(np.float32)

    is_outside_corner = outside_dist > 1e-6
    inv_out = np.where(is_outside_corner, 1.0 / np.maximum(outside_dist, 1e-6), 0.0)
    nx_corner = ox * inv_out * sx
    ny_corner = oy * inv_out * sy

    is_x_edge = qx >= qy
    nx_edge = np.where(is_x_edge, sx, 0.0)
    ny_edge = np.where(is_x_edge, 0.0, sy)

    nx = np.where(is_outside_corner, nx_corner, nx_edge)
    ny = np.where(is_outside_corner, ny_corner, ny_edge)
    return sdf, nx, ny


def bar_specs() -> list[tuple[float, float, float, float]]:
    """Return list of (cx, cy, half_w, half_h) for the 11 barcode bars."""
    x = BAR_START_X
    specs = []
    for w in BAR_WIDTHS:
        specs.append((x + w * 0.5, BAR_CY, w * 0.5, BAR_HALF_H))
        x += w + BAR_GAP
    assert abs((x - BAR_GAP) - 63.75) < 1e-6, f"Unexpected bar end x: {x - BAR_GAP}"
    return specs


def combined_bars_sdf_and_normal(
    xx: np.ndarray, yy: np.ndarray
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Union SDF and outward normal across all 11 rounded barcode bars."""
    sdf = np.full(xx.shape, 1e6, dtype=np.float32)
    nx = np.zeros(xx.shape, dtype=np.float32)
    ny = np.zeros(xx.shape, dtype=np.float32)
    for cx, cy, hw, hh in bar_specs():
        d, bnx, bny = rounded_rect_sdf_and_normal(xx, yy, cx, cy, hw, hh, BAR_RADIUS)
        closer = d < sdf
        sdf = np.where(closer, d, sdf)
        nx = np.where(closer, bnx, nx)
        ny = np.where(closer, bny, ny)
    return sdf, nx, ny


def downsample_rgb(rgb: np.ndarray) -> Image.Image:
    u8 = np.clip(np.round(rgb * 255.0), 0, 255).astype(np.uint8)
    img = Image.fromarray(u8, mode="RGB")
    return img.resize((FINAL_SIZE, FINAL_SIZE), Image.Resampling.LANCZOS)


def resize_float_channel(arr: np.ndarray, size: int) -> np.ndarray:
    img = Image.fromarray(arr.astype(np.float32), mode="F")
    resized = img.resize((size, size), Image.Resampling.LANCZOS)
    return np.asarray(resized, dtype=np.float32)


def downsample_grayscale_as_rgb(lum: np.ndarray) -> Image.Image:
    """Downsample single luminance plane and replicate to opaque RGB (R==G==B)."""
    lum_lo = clamp01(resize_float_channel(lum, FINAL_SIZE))
    gray_u8 = np.clip(np.round(lum_lo * 255.0), 0, 255).astype(np.uint8)
    rgb_u8 = np.repeat(gray_u8[..., None], 3, axis=-1)
    return Image.fromarray(rgb_u8, mode="RGB")


def downsample_rgba_premultiplied(rgb: np.ndarray, alpha: np.ndarray) -> Image.Image:
    """Premultiplied float Lanczos downsample with zero-cleared RGB where alpha==0."""
    a_hi = clamp01(alpha)
    a_lo = clamp01(resize_float_channel(a_hi, FINAL_SIZE))

    out_rgb = np.zeros((FINAL_SIZE, FINAL_SIZE, 3), dtype=np.float32)
    safe_a = np.maximum(a_lo, 1e-6)
    for c in range(3):
        pm_hi = rgb[..., c] * a_hi
        pm_lo = resize_float_channel(pm_hi, FINAL_SIZE)
        unpm = np.where(a_lo > (0.5 / 255.0), pm_lo / safe_a, 0.0)
        out_rgb[..., c] = clamp01(unpm)

    rgba = np.concatenate([out_rgb, a_lo[..., None]], axis=-1)
    u8 = np.clip(np.round(rgba * 255.0), 0, 255).astype(np.uint8)
    # Guarantee fully transparent pixels carry zero RGB data
    u8[u8[..., 3] == 0, :3] = 0
    return Image.fromarray(u8, mode="RGBA")


def sample_rgb_bilinear(rgb: np.ndarray, xs: np.ndarray, ys: np.ndarray) -> np.ndarray:
    h, w, _ = rgb.shape
    cx = np.clip(xs, 0.0, w - 1.0)
    cy = np.clip(ys, 0.0, h - 1.0)
    out = np.empty_like(rgb)
    for c in range(3):
        out[..., c] = map_coordinates(rgb[..., c], [cy, cx], order=1, mode="nearest")
    return out


def compute_glass_rim(
    d_px: np.ndarray,
    nx: np.ndarray,
    ny: np.ndarray,
    card_v: np.ndarray,
    light_dir: tuple[float, float] = LIGHT_DIR,
    rim_sharp_w: float = 4.0,
    rim_soft_w: float = 12.0,
    bottom_rim_w: float = 3.0,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Return (top_sharp_rim, top_soft_rim, bottom_bounce_rim) strengths inside card."""
    lx, ly = light_dir
    norm = float(np.hypot(lx, ly))
    lx /= norm
    ly /= norm

    inside_px = -d_px
    edge_sharp = np.exp(-np.square(np.maximum(inside_px - 0.7, 0.0) / rim_sharp_w))
    edge_soft = np.exp(-np.square(np.maximum(inside_px - 0.5, 0.0) / rim_soft_w))
    edge_bottom = np.exp(-np.square(np.maximum(inside_px - 0.6, 0.0) / bottom_rim_w))

    ndotl = nx * lx + ny * ly
    top_facing = smoothstep(-0.08, 0.92, ndotl)
    side_fade = smoothstep(0.95, 0.05, card_v) * (1.0 - np.abs(ny)) * 0.42
    top_weight = clamp01(top_facing + side_fade)

    bottom_facing = smoothstep(0.15, 0.95, -ndotl)
    bottom_weight = clamp01(bottom_facing * smoothstep(0.45, 0.95, card_v))

    corner_boost = smoothstep(0.35, 0.85, np.abs(nx)) * smoothstep(0.15, 0.9, -ny)
    top_sharp = edge_sharp * clamp01(top_weight * 0.95 + corner_boost * 0.25)
    top_soft = edge_soft * clamp01(top_facing * 0.85 + side_fade * 0.55)
    bottom_rim = edge_bottom * bottom_weight
    return top_sharp, top_soft, bottom_rim


def shift_down(mask: np.ndarray, dy_px: int) -> np.ndarray:
    shifted = np.zeros_like(mask)
    shifted[dy_px:, :] = mask[:-dy_px, :]
    return shifted


def render_light_icon() -> Image.Image:
    xx, yy = make_grid(HI_SIZE)
    u = xx / VIEWPORT
    v = yy / VIEWPORT
    lx, ly = LIGHT_DIR

    # --- 1. Rich green Liquid Glass background ---
    c_top = hex_rgb("#3DB852")
    c_mid = hex_rgb("#2E7D32")
    c_bot = hex_rgb("#15471B")
    bg = np.where(
        (v < 0.5)[..., None],
        c_top * (1.0 - (v * 2.0)[..., None]) + c_mid * (v * 2.0)[..., None],
        c_mid * (1.0 - ((v - 0.5) * 2.0)[..., None])
        + c_bot * ((v - 0.5) * 2.0)[..., None],
    )

    dist_top = np.hypot((u - 0.5) * 1.05, (v - 0.16) * 1.35)
    glow_top = np.exp(-np.square(dist_top / 0.48)) * 0.30
    bg = screen_blend(bg, hex_rgb("#6CE37E"), glow_top)

    dist_center = np.hypot(u - 0.5, v - 0.48)
    vignette = smoothstep(0.42, 0.88, dist_center) * 0.20
    bg = bg * (1.0 - vignette[..., None])

    # Background caustics (transmitted emerald glow beneath the card)
    caustic_dist = np.hypot((u - 0.5) * 1.25, (v - 0.72) * 2.4)
    caustic = np.exp(-np.square(caustic_dist / 0.44)) * 0.22
    bg = screen_blend(bg, hex_rgb("#5CE370"), caustic)

    # Save shadow-free background for frosted glass refraction sampling
    bg_clean = bg.copy()

    # SDF for main card
    card_d, card_nx, card_ny = rounded_rect_sdf_and_normal(
        xx, yy, CARD_CX, CARD_CY, CARD_HALF_W, CARD_HALF_H, CARD_RADIUS
    )
    card_d_1024 = card_d * (FINAL_SIZE / VIEWPORT)
    card_mask = smoothstep(0.75, -0.75, card_d_1024 * RENDER_SCALE)
    card_v = clamp01((yy - (CARD_CY - CARD_HALF_H)) / (CARD_HALF_H * 2.0))
    card_u = clamp01((xx - (CARD_CX - CARD_HALF_W)) / (CARD_HALF_W * 2.0))

    # --- 2. Two-layer drop shadow behind card ---
    card_shape_hi = (card_d <= 0.0).astype(np.float32)

    amb_shadow = gaussian_filter(
        shift_down(card_shape_hi, int(round(26 * RENDER_SCALE))),
        sigma=38.0 * RENDER_SCALE,
    )
    bg = blend_over(bg, hex_rgb("#08240B"), clamp01(amb_shadow * 0.34))

    con_shadow = gaussian_filter(
        shift_down(card_shape_hi, int(round(6 * RENDER_SCALE))),
        sigma=9.0 * RENDER_SCALE,
    )
    bg = blend_over(bg, hex_rgb("#051A07"), clamp01(con_shadow * 0.18))

    outer_line = (
        smoothstep(-0.2, 0.8, card_d_1024)
        * smoothstep(2.6, 0.8, card_d_1024)
        * 0.22
    )
    bg = blend_over(bg, hex_rgb("#0B3310"), outer_line)

    # --- 3. Frosted Liquid Glass card with edge refraction (from clean bg) ---
    bg_frosted = np.empty_like(bg_clean)
    for c in range(3):
        bg_frosted[..., c] = gaussian_filter(
            bg_clean[..., c], sigma=24.0 * RENDER_SCALE
        )

    inside_1024 = np.maximum(-card_d_1024, 0.0)
    refract_band = smoothstep(24.0, 0.0, inside_1024) * card_mask
    refract_strength = (refract_band**1.6) * (14.0 * RENDER_SCALE)
    yy_idx, xx_idx = np.indices((HI_SIZE, HI_SIZE), dtype=np.float32)
    refracted_bg = sample_rgb_bilinear(
        bg_frosted,
        xx_idx - card_nx * refract_strength,
        yy_idx - card_ny * refract_strength,
    )

    frost_rgb = (
        hex_rgb("#FFFFFF") * (1.0 - card_v[..., None])
        + hex_rgb("#E4F6E7") * card_v[..., None]
    )
    frost_alpha = 0.90 * (1.0 - card_v) + 0.80 * card_v
    card_rgb = blend_over(refracted_bg, frost_rgb, frost_alpha)

    sheen_y = np.exp(-np.square(card_v / 0.46))
    sheen_x = np.exp(-np.square((card_u - 0.5) / 0.68))
    sheen = sheen_y * (0.68 + 0.32 * sheen_x) * 0.24
    card_rgb = screen_blend(card_rgb, hex_rgb("#FFFFFF"), sheen)

    underglow_y = np.exp(-np.square((1.0 - card_v) / 0.36))
    underglow_x = np.exp(-np.square((card_u - 0.5) / 0.60))
    underglow = underglow_y * underglow_x * 0.17
    card_rgb = screen_blend(card_rgb, hex_rgb("#7CF08E"), underglow)

    inner_bevel = (
        smoothstep(14.0, 0.0, inside_1024) * smoothstep(0.0, 0.9, card_ny) * 0.06
    )
    card_rgb = blend_over(card_rgb, hex_rgb("#1E6327"), inner_bevel)

    top_sharp, top_soft, bottom_rim = compute_glass_rim(
        card_d_1024,
        card_nx,
        card_ny,
        card_v,
        light_dir=LIGHT_DIR,
        rim_sharp_w=4.0,
        rim_soft_w=12.0,
        bottom_rim_w=3.2,
    )
    card_rgb = screen_blend(card_rgb, hex_rgb("#FFFFFF"), top_soft * 0.36)
    card_rgb = blend_over(card_rgb, hex_rgb("#FFFFFF"), clamp01(top_sharp * 0.95))
    card_rgb = screen_blend(card_rgb, hex_rgb("#D8FFE0"), clamp01(bottom_rim * 0.58))

    # --- 4. 3D emerald glass barcode bars (11 rounded bars) ---
    bars_d, bars_nx, bars_ny = combined_bars_sdf_and_normal(xx, yy)
    bars_d_1024 = bars_d * (FINAL_SIZE / VIEWPORT)
    bars_mask = smoothstep(0.75, -0.75, bars_d_1024 * RENDER_SCALE)
    bar_v = clamp01((yy - BAR_Y0) / (BAR_Y1 - BAR_Y0))

    bars_shape_hi = (bars_d <= 0.0).astype(np.float32)
    b_shadow = gaussian_filter(
        shift_down(bars_shape_hi, int(round(3 * RENDER_SCALE))),
        sigma=4.5 * RENDER_SCALE,
    )
    card_rgb = blend_over(card_rgb, hex_rgb("#0B3010"), clamp01(b_shadow * 0.16))

    bar_top = hex_rgb("#237D2E")
    bar_mid = hex_rgb("#195C21")
    bar_bot = hex_rgb("#0F3D15")
    bar_rgb = np.where(
        (bar_v < 0.5)[..., None],
        bar_top * (1.0 - (bar_v * 2.0)[..., None]) + bar_mid * (bar_v * 2.0)[..., None],
        bar_mid * (1.0 - ((bar_v - 0.5) * 2.0)[..., None])
        + bar_bot * ((bar_v - 0.5) * 2.0)[..., None],
    )

    bar_inside = np.maximum(-bars_d_1024, 0.0)
    bar_top_edge = np.exp(-np.square(np.maximum(bar_inside - 0.5, 0.0) / 3.0))
    bar_ndotl = bars_nx * lx + bars_ny * ly
    bar_spec_top = bar_top_edge * smoothstep(-0.05, 0.90, bar_ndotl)
    bar_spec_side = (
        np.exp(-np.square(np.maximum(bar_inside - 0.4, 0.0) / 1.8))
        * smoothstep(0.6, 0.0, bar_v)
        * np.abs(bars_nx)
        * 0.45
    )
    bar_rgb = screen_blend(
        bar_rgb, hex_rgb("#6EE67E"), clamp01((bar_spec_top + bar_spec_side) * 0.34)
    )

    bar_spec_bot = np.exp(
        -np.square(np.maximum(bar_inside - 0.5, 0.0) / 2.6)
    ) * smoothstep(0.2, 0.95, -bar_ndotl)
    bar_rgb = screen_blend(bar_rgb, hex_rgb("#3FA34D"), clamp01(bar_spec_bot * 0.18))

    bar_sheen = smoothstep(0.55, 0.0, bar_v) * 0.08
    bar_rgb = screen_blend(bar_rgb, hex_rgb("#9BFFAA"), bar_sheen)

    card_rgb = blend_over(card_rgb, bar_rgb, bars_mask)
    final_rgb = blend_over(bg, card_rgb, card_mask)

    return downsample_rgb(final_rgb)


def render_dark_icon() -> Image.Image:
    xx, yy = make_grid(HI_SIZE)
    lx, ly = LIGHT_DIR

    card_d, card_nx, card_ny = rounded_rect_sdf_and_normal(
        xx, yy, CARD_CX, CARD_CY, CARD_HALF_W, CARD_HALF_H, CARD_RADIUS
    )
    card_d_1024 = card_d * (FINAL_SIZE / VIEWPORT)
    card_mask = smoothstep(0.75, -0.75, card_d_1024 * RENDER_SCALE)
    card_v = clamp01((yy - (CARD_CY - CARD_HALF_H)) / (CARD_HALF_H * 2.0))
    card_u = clamp01((xx - (CARD_CX - CARD_HALF_W)) / (CARD_HALF_W * 2.0))

    bars_d, bars_nx, bars_ny = combined_bars_sdf_and_normal(xx, yy)
    bars_d_1024 = bars_d * (FINAL_SIZE / VIEWPORT)
    bars_cut = smoothstep(0.75, -0.75, bars_d_1024 * RENDER_SCALE)

    c_top = hex_rgb("#48C45B")
    c_mid = hex_rgb("#2C8C3A")
    c_bot = hex_rgb("#1E6B2A")
    rgb = np.where(
        (card_v < 0.5)[..., None],
        c_top * (1.0 - (card_v * 2.0)[..., None]) + c_mid * (card_v * 2.0)[..., None],
        c_mid * (1.0 - ((card_v - 0.5) * 2.0)[..., None])
        + c_bot * ((card_v - 0.5) * 2.0)[..., None],
    )

    sheen_y = np.exp(-np.square(card_v / 0.48))
    sheen_x = np.exp(-np.square((card_u - 0.5) / 0.68))
    rgb = screen_blend(rgb, hex_rgb("#C8FFD0"), sheen_y * (0.65 + 0.35 * sheen_x) * 0.17)

    top_sharp, top_soft, bottom_rim = compute_glass_rim(
        card_d_1024,
        card_nx,
        card_ny,
        card_v,
        light_dir=LIGHT_DIR,
        rim_sharp_w=4.2,
        rim_soft_w=13.0,
        bottom_rim_w=3.2,
    )
    rgb = screen_blend(rgb, hex_rgb("#9CFFA9"), top_soft * 0.34)
    rgb = blend_over(rgb, hex_rgb("#D4FFDB"), clamp01(top_sharp * 0.92))
    rgb = screen_blend(rgb, hex_rgb("#6BF280"), clamp01(bottom_rim * 0.56))

    # Engraved cutout lighting aligned with -LIGHT_DIR (lower inner wall catches light)
    outer_bar_dist = np.maximum(bars_d_1024, 0.0)
    bar_edge_band = np.exp(-np.square(outer_bar_dist / 2.2)) * smoothstep(
        0.0, 0.6, outer_bar_dist
    )
    bar_edge_ndotl = bars_nx * (-lx) + bars_ny * (-ly)
    bar_lower_refract = bar_edge_band * clamp01(
        0.32 + 0.68 * smoothstep(-0.2, 0.9, bar_edge_ndotl)
    )
    rgb = screen_blend(rgb, hex_rgb("#9CFFA9"), clamp01(bar_lower_refract * 0.32))

    bar_upper_ao = bar_edge_band * smoothstep(0.1, 0.9, bars_nx * lx + bars_ny * ly) * 0.22
    rgb = blend_over(rgb, hex_rgb("#07210B"), bar_upper_ao)

    alpha_body = 0.94 * (1.0 - card_v) + 0.90 * card_v
    alpha_boost = clamp01(top_sharp * 0.12 + bottom_rim * 0.08)
    card_alpha = clamp01(alpha_body + alpha_boost) * card_mask
    final_alpha = card_alpha * (1.0 - bars_cut)

    return downsample_rgba_premultiplied(rgb, final_alpha)


def render_tinted_icon() -> Image.Image:
    """Render opaque grayscale Liquid Glass icon (RGB, R==G==B) for iOS Tinted mode."""
    xx, yy = make_grid(HI_SIZE)
    u = xx / VIEWPORT
    v = yy / VIEWPORT
    lx, ly = LIGHT_DIR

    # --- 1. Dark charcoal grayscale backdrop (#1A1A1A -> #070707) ---
    bg = (0x1A / 255.0) * (1.0 - v) + (0x07 / 255.0) * v
    dist_top = np.hypot((u - 0.5) * 1.1, (v - 0.16) * 1.4)
    bg_glow = np.exp(-np.square(dist_top / 0.48)) * (0x0A / 255.0)
    bg = clamp01(bg + bg_glow)

    card_d, card_nx, card_ny = rounded_rect_sdf_and_normal(
        xx, yy, CARD_CX, CARD_CY, CARD_HALF_W, CARD_HALF_H, CARD_RADIUS
    )
    card_d_1024 = card_d * (FINAL_SIZE / VIEWPORT)
    card_mask = smoothstep(0.75, -0.75, card_d_1024 * RENDER_SCALE)
    card_v = clamp01((yy - (CARD_CY - CARD_HALF_H)) / (CARD_HALF_H * 2.0))
    card_u = clamp01((xx - (CARD_CX - CARD_HALF_W)) / (CARD_HALF_W * 2.0))

    # Soft black drop shadow under the card
    card_shape_hi = (card_d <= 0.0).astype(np.float32)
    amb_shadow = gaussian_filter(
        shift_down(card_shape_hi, int(round(24 * RENDER_SCALE))),
        sigma=34.0 * RENDER_SCALE,
    )
    bg = bg * (1.0 - clamp01(amb_shadow * 0.55))

    # --- 2. Bright grayscale Liquid Glass card (#FFFFFF -> #CFCFCF) ---
    card_lum = 1.0 * (1.0 - card_v) + (0xCF / 255.0) * card_v
    sheen_y = np.exp(-np.square(card_v / 0.46))
    sheen_x = np.exp(-np.square((card_u - 0.5) / 0.68))
    card_lum = clamp01(card_lum + sheen_y * (0.65 + 0.35 * sheen_x) * 0.08)

    top_sharp, top_soft, bottom_rim = compute_glass_rim(
        card_d_1024,
        card_nx,
        card_ny,
        card_v,
        light_dir=LIGHT_DIR,
        rim_sharp_w=4.4,
        rim_soft_w=13.0,
        bottom_rim_w=3.4,
    )
    card_lum = clamp01(card_lum + top_soft * 0.14)
    card_lum = card_lum * (1.0 - top_sharp) + 1.0 * top_sharp
    card_lum = card_lum * (1.0 - bottom_rim * 0.70) + (0xEA / 255.0) * (
        bottom_rim * 0.70
    )

    # --- 3. Recessed dark barcode bars with subtle refractive rim ---
    bars_d, bars_nx, bars_ny = combined_bars_sdf_and_normal(xx, yy)
    bars_d_1024 = bars_d * (FINAL_SIZE / VIEWPORT)
    bars_mask = smoothstep(0.75, -0.75, bars_d_1024 * RENDER_SCALE)
    bar_v = clamp01((yy - BAR_Y0) / (BAR_Y1 - BAR_Y0))

    outer_bar_dist = np.maximum(bars_d_1024, 0.0)
    bar_edge_band = np.exp(-np.square(outer_bar_dist / 2.2)) * smoothstep(
        0.0, 0.6, outer_bar_dist
    )
    bar_edge_ndotl = bars_nx * (-lx) + bars_ny * (-ly)
    bar_refract = bar_edge_band * clamp01(
        0.25 + 0.75 * smoothstep(-0.2, 0.9, bar_edge_ndotl)
    )
    card_lum = clamp01(card_lum + bar_refract * 0.16)

    bar_lum = (0x10 / 255.0) * (1.0 - bar_v) + (0x06 / 255.0) * bar_v
    card_lum = card_lum * (1.0 - bars_mask) + bar_lum * bars_mask

    final_lum = bg * (1.0 - card_mask) + card_lum * card_mask
    return downsample_grayscale_as_rgb(final_lum)


def squircle_mask(size: int) -> Image.Image:
    """Approximate iOS continuous-corner app icon mask (superellipse n=5)."""
    hi = size * 2
    coords = np.linspace(-1.0, 1.0, hi, dtype=np.float32)
    yy, xx = np.meshgrid(coords, coords, indexing="ij")
    n = 5.0
    d = (np.abs(xx) ** n + np.abs(yy) ** n) ** (1.0 / n)
    alpha = smoothstep(1.003, 0.994, d)
    mask_hi = Image.fromarray(np.round(alpha * 255).astype(np.uint8), mode="L")
    return mask_hi.resize((size, size), Image.Resampling.LANCZOS)


def make_gradient_bg(w: int, h: int, top_hex: str, bot_hex: str) -> Image.Image:
    v = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    ct = hex_rgb(top_hex)
    cb = hex_rgb(bot_hex)
    rgb = ct * (1.0 - v[..., None]) + cb * v[..., None]
    arr = np.broadcast_to(rgb, (h, w, 3)).copy()
    return Image.fromarray(np.round(arr * 255).astype(np.uint8), mode="RGB")


def apply_tint_preview(tinted_rgb: Image.Image, tint_hex: str) -> Image.Image:
    """Simulate iOS Tinted mode luminance-based tinting on opaque grayscale icon."""
    lum = np.asarray(tinted_rgb, dtype=np.float32)[..., 0:1] / 255.0
    tint = hex_rgb(tint_hex)
    # Dark base with slight tint, bright foreground saturated by tint
    comp = np.clip(tint * (lum**0.95) * 1.05, 0.0, 1.0)
    return Image.fromarray(np.round(comp * 255).astype(np.uint8), mode="RGB")


def render_preview(
    light: Image.Image, dark: Image.Image, tinted: Image.Image, preview_path: Path
) -> None:
    """Build a side-by-side home screen preview (Light / Dark / Tinted, large + 120px)."""
    w, h = 1500, 740
    canvas = Image.new("RGB", (w, h), (22, 24, 28))

    panels = [
        ("Light (Default)", make_gradient_bg(500, h, "#DCE9E0", "#9ABFA5"), (20, 40, 24)),
        ("Dark Mode", make_gradient_bg(500, h, "#141A16", "#090C0A"), (225, 245, 230)),
        ("Tinted (Green)", make_gradient_bg(500, h, "#101812", "#070B08"), (170, 240, 185)),
    ]
    for i, (_, bg, _) in enumerate(panels):
        canvas.paste(bg, (i * 500, 0))

    draw = ImageDraw.Draw(canvas)

    dark_tile_base = make_gradient_bg(1024, 1024, "#2A2F2C", "#131715")
    dark_comp = Image.alpha_composite(dark_tile_base.convert("RGBA"), dark).convert(
        "RGB"
    )
    tinted_comp = apply_tint_preview(tinted, "#4BE064")

    tiles = [light, dark_comp, tinted_comp]
    mask_lg = squircle_mask(300)
    mask_sm = squircle_mask(120)

    for i, (label, _, text_color) in enumerate(panels):
        cx = i * 500 + 250
        tile = tiles[i]

        sh_lg = Image.new("RGBA", (340, 340), (0, 0, 0, 0))
        sh_lg.paste((0, 0, 0, 75), (20, 26), mask_lg)
        sh_arr = np.asarray(sh_lg, dtype=np.float32)
        for c in range(4):
            sh_arr[..., c] = gaussian_filter(sh_arr[..., c], sigma=12.0)
        sh_lg = Image.fromarray(np.clip(sh_arr, 0, 255).astype(np.uint8), mode="RGBA")
        canvas.paste(sh_lg, (cx - 170, 100), sh_lg)

        lg = tile.resize((300, 300), Image.Resampling.LANCZOS)
        canvas.paste(lg, (cx - 150, 110), mask_lg)

        if i > 0:
            ring_arr = np.asarray(mask_lg, dtype=np.float32) / 255.0
            edge = np.clip(4.0 * ring_arr * (1.0 - ring_arr), 0.0, 1.0)
            edge_img = Image.fromarray(np.round(edge * 68).astype(np.uint8), mode="L")
            canvas.paste((255, 255, 255), (cx - 150, 110), edge_img)

        sm = tile.resize((120, 120), Image.Resampling.LANCZOS)
        canvas.paste(sm, (cx - 60, 495), mask_sm)

        draw.text((cx - 58, 56), label, fill=text_color)
        draw.text((cx - 32, 430), "300 x 300", fill=text_color)
        draw.text((cx - 32, 635), "120 x 120", fill=text_color)

    preview_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(preview_path, format="PNG")
    print("Saved preview:", preview_path)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate Liquid Glass iOS app icons (Light, Dark, Tinted)."
    )
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=DEFAULT_OUTPUT_DIR,
        help="Target AppIcon.appiconset directory.",
    )
    parser.add_argument(
        "--preview",
        type=Path,
        default=None,
        help="Optional path to save a side-by-side home screen preview PNG.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    out_dir: Path = args.output_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    light = render_light_icon()
    save_png(light, out_dir / "AppIcon.png")
    print("Saved AppIcon.png:", light.size, light.mode)

    dark = render_dark_icon()
    save_png(dark, out_dir / "AppIcon-Dark.png")
    print("Saved AppIcon-Dark.png:", dark.size, dark.mode)

    tinted = render_tinted_icon()
    save_png(tinted, out_dir / "AppIcon-Tinted.png")
    print("Saved AppIcon-Tinted.png:", tinted.size, tinted.mode)

    if args.preview is not None:
        render_preview(light, dark, tinted, args.preview)


if __name__ == "__main__":
    main()
