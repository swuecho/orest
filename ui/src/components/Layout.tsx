import type { ReactNode } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext';

export function Layout({ children }: { children: ReactNode }) {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  return (
    <div className="app">
      <header className="topbar">
        <Link className="brand" to="/entries">
          Registry
        </Link>
        <nav className="nav">
          <Link to="/entries">Entries</Link>
        </nav>
        <div className="spacer" />
        {user ? (
          <div className="session">
            <span className="username">{user.username}</span>
            <button
              type="button"
              className="secondary"
              onClick={() => {
                logout();
                navigate('/login', { replace: true });
              }}
            >
              Log out
            </button>
          </div>
        ) : null}
      </header>
      <main className="content">{children}</main>
    </div>
  );
}
