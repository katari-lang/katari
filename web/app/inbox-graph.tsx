import { TrimMarks } from "./trim-marks";

const outlines = {
  circle: "M28 0A28 28 0 1 1 -28 0A28 28 0 1 1 28 0Z",
  triangle: "M0 -32L33 25H-33Z",
  square: "M-25.5 -25.5h51v51h-51Z",
  diamond: "M0 -33L33 0L0 33L-33 0Z",
};

const hatchAngle = 35;
const hatchSpacing = 7;
const waiting = { x: 208, y: 212, width: 272, height: 24 };

function WaitingStrokes() {
  const radians = (hatchAngle * Math.PI) / 180;
  const step = hatchSpacing / Math.cos(radians);
  const run = waiting.height * Math.tan(radians);
  // Keep the same pattern origin as the graph's other strokes.
  const first = (1 - waiting.y * Math.sin(radians)) / Math.cos(radians);
  const start = first + Math.ceil((waiting.x - first) / step) * step;
  const count = Math.ceil((waiting.x + waiting.width + run - start) / step);
  return (
    <g className="waiting" clipPath="url(#waiting)" stroke="currentColor" strokeWidth="2">
      {Array.from({ length: count }, (_, index) => start + index * step).map((position) => (
        <line
          key={position}
          x1={position}
          y1={waiting.y}
          x2={position - run}
          y2={waiting.y + waiting.height}
          pathLength="1"
        />
      ))}
    </g>
  );
}

function SymbolDrawing({ shape }: { shape: keyof typeof outlines }) {
  const outline = outlines[shape];
  return (
    <g className={`symbol ${shape}`}>
      <path pathLength="1" className="guides" d="M-52 0H52M0 -52V52" />
      <path pathLength="1" className="symbol-outline" d={outline} />
      <g clipPath={`url(#hatch-${shape})`}>
        <g transform={`rotate(${hatchAngle})`} stroke="currentColor" strokeWidth="2">
          {Array.from({ length: 9 }, (_, index) => (index - 4) * hatchSpacing + 1).map(
            (position) => (
              <path key={position} d={`M${position} -36v72`} pathLength="1" />
            ),
          )}
        </g>
      </g>
      <circle className="pen" r="2.5" style={{ offsetPath: `path('${outline}')` }} />
    </g>
  );
}

const branches = [
  { row: 96, x: 142, y: 82, symbol: <SymbolDrawing shape="circle" /> },
  {
    row: 200,
    x: 472,
    y: 158,
    symbol: (
      <>
        <SymbolDrawing shape="triangle" />
        <path pathLength="1" className="change lines" d="M-18 0H16m-10 -10 10 10-10 10" />
        <SymbolDrawing shape="diamond" />
      </>
    ),
  },
  { row: 304, x: 188, y: 328, symbol: <SymbolDrawing shape="square" /> },
];

export function InboxGraph() {
  return (
    <div className="stage">
      <svg aria-hidden="true" className="graph" viewBox="0 0 560 400">
        <defs>
          <clipPath id="waiting">
            <rect {...waiting} />
          </clipPath>
          {Object.entries(outlines).map(([shape, outline]) => (
            <clipPath id={`hatch-${shape}`} key={shape}>
              <path d={outline} />
            </clipPath>
          ))}
        </defs>
        <TrimMarks />
        <g className="inputs">
          <path pathLength="1" className="rules" d="M22 48H174V352H22Z" />
          <path pathLength="1" className="lines" d="M174 200H235m-10 -9 10 9-10 9" />
        </g>
        <g className="tree lines">
          <path pathLength="1" d="M268 200C352 200 322 96 410 96" />
          <path pathLength="1" d="M268 200H410" />
          <path pathLength="1" d="M268 200C352 200 322 304 410 304" />
        </g>
        <g className="timeline">
          <path pathLength="1" className="lines" d="M40 58V328H72M40 120H72M40 224H72" />
          <path
            pathLength="1"
            className="rules"
            d="M160 36V366M245 36V366M330 36V366M415 36V366M500 36V366"
          />
          <g className="durations">
            <path pathLength="1" className="lines" d="M40 58H537m-10 -9 10 9-10 9" />
            <rect x="160" y="108" width="26" height="24" />
            <rect x="160" y="212" width="48" height="24" />
            <WaitingStrokes />
            <rect x={waiting.x + waiting.width} y={waiting.y} width="42" height={waiting.height} />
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
        <rect className="parent-node" x="-14" y="-14" width="28" height="28" />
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
