import { useEffect, useRef, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext';
import { ChevronDownIcon, KeyIcon, LogOutIcon } from './icons';

/**
 * Account-level menu in the top bar.
 *
 * API keys and sign-out belong to the user, not to the selected project or team,
 * so they live behind the avatar instead of beside the project navigation.
 */
export function UserMenu() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const onPointer = (event: MouseEvent) => {
      if (ref.current && !ref.current.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener('mousedown', onPointer);
    return () => document.removeEventListener('mousedown', onPointer);
  }, [open]);

  if (!user) return null;

  return (
    <div className="user-menu" ref={ref}>
      <button
        type="button"
        className="user-menu__trigger"
        aria-haspopup="menu"
        aria-expanded={open}
        title={user.email}
        onClick={() => setOpen((value) => !value)}
      >
        <span className="app-avatar">{user.username.slice(0, 1)}</span>
        <span className="app-user__name">{user.username}</span>
        <ChevronDownIcon size={15} />
      </button>

      {open ? (
        <div className="user-menu__panel" role="menu">
          <div className="user-menu__header">
            <span className="user-menu__name">{user.username}</span>
            <span className="user-menu__email">{user.email}</span>
          </div>
          <Link
            to="/account/api-keys"
            className="user-menu__item"
            role="menuitem"
            onClick={() => setOpen(false)}
          >
            <KeyIcon size={15} />
            Personal API keys
            <span className="user-menu__hint">Account</span>
          </Link>
          <button
            type="button"
            className="user-menu__item"
            role="menuitem"
            onClick={() => {
              setOpen(false);
              logout();
              navigate('/login', { replace: true });
            }}
          >
            <LogOutIcon size={15} />
            Log out
          </button>
        </div>
      ) : null}
    </div>
  );
}
