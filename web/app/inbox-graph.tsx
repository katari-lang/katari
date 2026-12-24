const branches = [
  { row: 96, x: 142, y: 82, symbol: <use href="#circle" /> },
  {
    row: 200,
    x: 472,
    y: 158,
    symbol: (
      <>
        <use className="triangle" href="#triangle" />
        <path className="change lines" d="M-18 0H16m-10 -10 10 10-10 10" />
        <use className="diamond" href="#diamond" />
      </>
    ),
  },
  { row: 304, x: 188, y: 328, symbol: <use href="#square" /> },
];

export function InboxGraph() {
  return (
    <div className="stage">
      <svg aria-hidden="true" className="graph" viewBox="0 0 560 400">
        <defs>
          <pattern
            id="waiting"
            width="7"
            height="7"
            patternUnits="userSpaceOnUse"
            patternTransform="rotate(35)"
          >
            <rect width="2" height="7" />
          </pattern>
          <circle id="circle" r="30" />
          <path id="triangle" d="M0 -34L35 27H-35Z" />
          <rect id="square" x="-27" y="-27" width="54" height="54" />
          <path id="diamond" d="M0 -35L35 0L0 35L-35 0Z" />
        </defs>
        <g fill="none" stroke="currentColor" strokeOpacity=".62">
          <path
            id="trim-mark"
            vectorEffect="non-scaling-stroke"
            shapeRendering="crispEdges"
            d="M2 25H25V2 M2 33H25 M33 2V25"
          />
          <use href="#trim-mark" transform="translate(560 0) scale(-1 1)" />
          <use href="#trim-mark" transform="translate(0 400) scale(1 -1)" />
          <use href="#trim-mark" transform="translate(560 400) scale(-1 -1)" />
        </g>
        <g className="inputs">
          <path className="rules" d="M22 48H174V352H22Z" />
          <path className="lines" d="M174 200H235m-10 -9 10 9-10 9" />
        </g>
        <g className="tree lines">
          <path pathLength="1" d="M268 200C352 200 322 96 410 96" />
          <path pathLength="1" d="M268 200H410" />
          <path pathLength="1" d="M268 200C352 200 322 304 410 304" />
        </g>
        <g className="timeline">
          <path className="lines" d="M40 58V328H72M40 120H72M40 224H72" />
          <path className="rules" d="M160 36V366M245 36V366M330 36V366M415 36V366M500 36V366" />
          <g className="durations">
            <path className="lines" d="M40 58H537m-10 -9 10 9-10 9" />
            <rect x="160" y="108" width="26" height="24" />
            <rect x="160" y="212" width="48" height="24" />
            <rect x="208" y="212" width="272" height="24" fill="url(#waiting)" />
            <rect x="480" y="212" width="42" height="24" />
            <rect x="160" y="316" width="147" height="24" />
          </g>
        </g>
        <g className="network lines">
          {branches.map(({ row, x, y }) => (
            <line key={row} x1="280" y1="200" x2={x} y2={y} pathLength="1" />
          ))}
          <path
            className="boundaries"
            d="M324 52C208 73 244 183 98 206C225 225 246 340 386 315C425 206 324 153 324 52Z M324 52Q331 27 364 -5 M98 206Q43 207 -5 180 M386 315Q404 356 449 405"
          />
        </g>
        <rect className="parent-node" x="-15" y="-15" width="30" height="30" />
        {branches.map(({ row, x, y, symbol }) => (
          <g key={row} transform={`translate(0 ${row})`}>
            <g className="inputs" transform="translate(98 0) scale(.62)">
              {symbol}
            </g>
            <g className="worker" transform={`translate(${x} ${y - row})`}>
              {symbol}
            </g>
          </g>
        ))}
      </svg>
    </div>
  );
}
