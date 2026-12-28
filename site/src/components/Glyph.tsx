// One of the app's own icons, as an SVG in the text's colour.
export default function Glyph({
  icon,
  size = 13,
}: {
  icon: { w: number; d: string };
  size?: number;
}) {
  return (
    <svg
      aria-hidden="true"
      viewBox={`0 0 ${icon.w} 13`}
      width={(icon.w * size) / 13}
      height={size}
      fill="currentColor"
    >
      <path d={icon.d} fillRule="evenodd" />
    </svg>
  );
}
