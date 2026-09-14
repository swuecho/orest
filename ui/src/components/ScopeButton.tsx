import { Link } from 'react-router-dom';
import { ChevronRightIcon } from './icons';

/**
 * The current team/project context, rendered as a link back to Home.
 *
 * Team and project switching deliberately lives on Home, so this is a status
 * control with a "Switch" affordance rather than an inline picker.
 */
export function ScopeButton({ parent, current }: { parent?: string; current?: string }) {
  return (
    <Link
      to="/"
      className="shell-current"
      title="Go to Home to change team or project"
    >
      <span className="shell-current__path">
        {parent ? (
          <>
            <span className="shell-current__parent">{parent}</span>
            <ChevronRightIcon size={14} className="shell-current__sep" />
          </>
        ) : null}
        <span className="shell-current__name">{current ?? 'Home'}</span>
      </span>
      <span className="shell-current__hint">Switch</span>
    </Link>
  );
}
