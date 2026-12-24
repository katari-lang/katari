const agents = [
  { name: "A", shape: "circle", row: 96 },
  { name: "B", shape: "triangle", row: 200 },
  { name: "C", shape: "square", row: 304 },
  { name: "D", shape: "diamond", row: 200 },
];

export function InboxGraph() {
  return (
    <div className="stage">
      <svg aria-hidden="true" className="graph" viewBox="0 0 560 400">
        <defs>
          <pattern id="dots" width="16" height="16" patternUnits="userSpaceOnUse">
            <circle cx="8" cy="8" r="1" />
          </pattern>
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

        <rect width="560" height="400" fill="url(#dots)" opacity=".19" />
        <path
          className="rules"
          d="M0 8h16M8 0v16M544 8h16M552 0v16M0 392h16M8 384v16M544 392h16M552 384v16"
        />

        <g className="endpoints">
          <path className="boundary" d="M26 54H234V362H26ZM296 54H534V362H296Z" />
          <text x="26" y="39">
            Laptop
          </text>
          <text x="296" y="39">
            Server
          </text>
        </g>
        <text className="declaration" x="214" y="39">
          One agent per message
        </text>
        <g className="messages">
          <text x="24" y="39">
            Messages
          </text>
          <path className="rules" d="M26 56H140V344H26Z" />
          <path className="lines" d="M140 200H184m-10 -9 10 9-10 9" />
        </g>

        <g className="tree">
          <path className="lines" pathLength="1" d="M182 200C270 200 230 96 316 96" />
          <path className="lines" pathLength="1" d="M182 200H316" />
          <path className="lines" pathLength="1" d="M182 200C270 200 230 304 316 304" />
        </g>
        <g className="timeline">
          <path className="lines" d="M36 83V328H52M36 120H52M36 224H52" />
          {["Mon", "Tue", "Wed", "Thu", "Fri"].map((day, index) => (
            <g key={day} transform={`translate(${198 + index * 74} 0)`}>
              <path className="rules" d="M0 52V370" />
              <text x="0" y="40">
                {day}
              </text>
            </g>
          ))}
          <g className="durations">
            <path className="lines" d="M198 70H537m-10 -9 10 9-10 9" />
            <rect x="198" y="110" width="14" height="20" />
            <rect x="198" y="214" width="28" height="20" />
            <rect x="226" y="214" width="268" height="20" fill="url(#waiting)" />
            <rect x="494" y="214" width="28" height="20" />
            <rect x="198" y="318" width="111" height="20" />
          </g>
          <text x="360" y="199" textAnchor="middle">
            Waiting for approval
          </text>
        </g>

        <g className="inbox">
          <rect x="-66" y="-32" width="132" height="64" />
          <text textAnchor="middle" y="8">
            Inbox
          </text>
        </g>
        {agents.map(({ name, shape, row }) => (
          <g key={name} transform={`translate(0 ${row})`}>
            <g className={`agent agent-${name}`}>
              <g className="messages">
                <use href={`#${shape}`} transform="translate(83 0) scale(.62)" />
              </g>
              <g className="worker">
                <use href={`#${shape}`} />
                <text x="48" y="8">
                  Agent {name}
                </text>
              </g>
            </g>
          </g>
        ))}
      </svg>
    </div>
  );
}
