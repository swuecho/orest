function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function Leaf({ label, value }: { label?: string; value: unknown }) {
  const kind = value === null ? 'null' : typeof value;
  return (
    <div className="json-tree__row">
      {label !== undefined ? (
        <>
          <span className="json-tree__key">{label}</span>
          <span className="json-tree__punctuation">: </span>
        </>
      ) : null}
      <span className={`json-tree__value json-tree__value--${kind}`}>
        {typeof value === 'string' ? JSON.stringify(value) : String(value)}
      </span>
    </div>
  );
}

function Node({ label, value, depth }: { label?: string; value: unknown; depth: number }) {
  if (Array.isArray(value)) {
    return (
      <details className="json-tree__node" open={depth < 2}>
        <summary>
          {label !== undefined ? <span className="json-tree__key">{label}</span> : null}
          <span className="json-tree__meta">{`[${value.length}]`}</span>
        </summary>
        <div className="json-tree__children">
          {value.map((item, index) => (
            <Node key={index} label={String(index)} value={item} depth={depth + 1} />
          ))}
        </div>
      </details>
    );
  }

  if (isRecord(value)) {
    const entries = Object.entries(value);
    return (
      <details className="json-tree__node" open={depth < 2}>
        <summary>
          {label !== undefined ? <span className="json-tree__key">{label}</span> : null}
          <span className="json-tree__meta">{`{${entries.length}}`}</span>
        </summary>
        <div className="json-tree__children">
          {entries.map(([key, item]) => (
            <Node key={key} label={key} value={item} depth={depth + 1} />
          ))}
        </div>
      </details>
    );
  }

  return <Leaf label={label} value={value} />;
}

/** A read-only, collapsible view of parsed JSON. */
export function JsonTree({ value }: { value: unknown }) {
  return (
    <div className="json-tree">
      <Node value={value} depth={0} />
    </div>
  );
}
