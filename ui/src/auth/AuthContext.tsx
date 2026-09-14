import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react';
import { getCurrentUser, loginUser, registerUser, type User } from '@api';
import { tokenStore } from '../api/client';
import { unwrap } from '../api/result';

type Status = 'loading' | 'authenticated' | 'anonymous';

type AuthContextValue = {
  user: User | null;
  status: Status;
  login: (email: string, password: string) => Promise<void>;
  register: (username: string, email: string, password: string) => Promise<void>;
  logout: () => void;
};

const AuthContext = createContext<AuthContextValue | undefined>(undefined);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [status, setStatus] = useState<Status>(() =>
    tokenStore.get() ? 'loading' : 'anonymous',
  );

  // Restore a session from the stored token and discard it if the API rejects it.
  useEffect(() => {
    if (!tokenStore.get()) return;
    let cancelled = false;
    void getCurrentUser({}).then((result) => {
      if (cancelled) return;
      if (result.data) {
        setUser(result.data.user);
        setStatus('authenticated');
      } else {
        tokenStore.clear();
        setUser(null);
        setStatus('anonymous');
      }
    });
    return () => {
      cancelled = true;
    };
  }, []);

  const login = useCallback(async (email: string, password: string) => {
    const data = unwrap(await loginUser({ body: { user: { email, password } } }));
    tokenStore.set(data.user.token);
    setUser(data.user);
    setStatus('authenticated');
  }, []);

  const register = useCallback(
    async (username: string, email: string, password: string) => {
      const data = unwrap(
        await registerUser({ body: { user: { username, email, password } } }),
      );
      tokenStore.set(data.user.token);
      setUser(data.user);
      setStatus('authenticated');
    },
    [],
  );

  const logout = useCallback(() => {
    tokenStore.clear();
    setUser(null);
    setStatus('anonymous');
  }, []);

  const value = useMemo(
    () => ({ user, status, login, register, logout }),
    [user, status, login, register, logout],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const context = useContext(AuthContext);
  if (!context) throw new Error('useAuth must be used inside AuthProvider');
  return context;
}
