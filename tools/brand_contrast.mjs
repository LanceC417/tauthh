/** Contrast-safe theme colors for the bundled brand marks only. */
import fs from 'node:fs';

export const MIN_DARK_BRAND_CONTRAST = 3.5;

function rgb(hex) {
  if (!/^#(?:[0-9a-f]{3}|[0-9a-f]{6})$/i.test(hex)) throw new Error('Unsupported brand paint: ' + hex);
  const normal = hex.length === 4 ? hex.slice(1).replace(/./g, (ch) => ch + ch) : hex.slice(1);
  return normal.match(/../g).map((channel) => parseInt(channel, 16));
}

function luminance(hex) {
  const c = rgb(hex).map((v) => {
    const s = v / 255;
    return s <= 0.04045 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}

export function contrast(foreground, background) {
  const values = [luminance(foreground), luminance(background)].sort((a, b) => a - b);
  return (values[1] + 0.05) / (values[0] + 0.05);
}

export function parsePalette(file, name) {
  const value = JSON.parse(fs.readFileSync(file, 'utf8')).color.find((item) => item.name === name)?.value;
  if (!value) throw new Error('Missing palette color: ' + name);
  return value;
}

export function brandInk(ink, background) {
  if (contrast(ink, background) >= MIN_DARK_BRAND_CONTRAST) return ink;
  const channels = rgb(ink);
  // Monochrome logos (especially black marks) intentionally use light neutral ink.
  if (Math.max(...channels) - Math.min(...channels) <= 12 && contrast('#BCC2CB', background) >= MIN_DARK_BRAND_CONTRAST) {
    return '#BCC2CB';
  }
  // Only insufficient colors are lightened; keep the channel order and hue family.
  for (let step = 1; step <= 255; step++) {
    const hex = '#' + channels.map((c) => Math.round(c + (255 - c) * step / 255).toString(16).padStart(2, '0')).join('');
    if (contrast(hex, background) >= MIN_DARK_BRAND_CONTRAST) return hex.toUpperCase();
  }
  throw new Error('Cannot adapt brand ink over ' + background);
}

const PAINT = /\b(fill|stroke)="([^"]+)"/g;

function inspectSvg(svg) {
  // Current pre-colored marks are flat, opaque fills/strokes. Fail closed on
  // new SVG features so an unaudited gradient/style/opacity cannot pass unnoticed.
  if (/<(?:style|linearGradient|radialGradient|image|use)\b|\b(?:style|opacity|fill-opacity|stroke-opacity)=/i.test(svg)) {
    throw new Error('Unreviewed SVG paint format');
  }
  const paints = [...svg.matchAll(PAINT)].map((entry) => entry[2]).filter((paint) => paint !== 'none');
  paints.forEach(rgb);
  return paints.length === 0 ? ['#000000'] : paints;
}

export function svgPaints(svg) {
  return inspectSvg(svg);
}

export function darkSvgVariant(svg, background) {
  inspectSvg(svg);
  if (![...svg.matchAll(PAINT)].some((entry) => entry[1] === 'fill')) {
    // SVG default paint is black (e.g. OKX). Preserve the path and set ink on its root.
    return svg.replace(/<svg\b/, '<svg fill="' + brandInk('#000000', background) + '"');
  }
  return svg.replace(PAINT, (original, property, paint) =>
    paint === 'none' ? original : property + '="' + brandInk(paint, background) + '"');
}
