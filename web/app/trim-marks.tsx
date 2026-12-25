const corner = (
  <path
    vectorEffect="non-scaling-stroke"
    shapeRendering="crispEdges"
    d="M2 25H25V2 M2 33H25 M33 2V25"
  />
);

export function TrimMarks() {
  return (
    <g className="trim-marks" fill="none" stroke="currentColor" strokeOpacity=".62">
      {corner}
      <g transform="scale(-1 1)">{corner}</g>
      <g transform="scale(1 -1)">{corner}</g>
      <g transform="scale(-1 -1)">{corner}</g>
    </g>
  );
}
