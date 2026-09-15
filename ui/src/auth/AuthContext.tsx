import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  getCurrentUserOptions,
  getCurrentUserQueryKey,
  loginUserMutation,
  registerUserMutation,
} from '@api/query';
import type { User } from '@api';
import { tokenStore, setUnauthorizedHandler } from '../api/client';
import { ApiError } from '../api/errors';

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
  const queryClient = useQueryClient();
  const [user, setUser] = useState<User | null>(null);
  // Only a session that existed when the app mounted is restored with a request; a
  // later login sets the session directly.
  const [restoreSession] = useState(() => tokenStore.get() !== undefined);
  const [status, setStatus] = useState<Status>(() =>
    tokenStore.get() ? 'loading' : 'anonymous',
  );

  const currentUserQuery = useQuery({
    ...getCurrentUserOptions(),
    enabled: restoreSession,
  });

  useEffect(() => {
    if (currentUserQuery.data) {
      setUser(currentUserQuery.data.user);
      setStatus('authenticated');
    } else if (currentUserQuery.error) {
      setUser(null);
      setStatus('anonymous');
    }
  }, [currentUserQuery.data, currentUserQuery.error]);

  // Drop the session when a request made with a token is rejected mid-use, so an
  // expired token redirects to /login instead of leaving broken pages behind.
  useEffect(() => {
    setUnauthorizedHandler(() => {
      setUser(null);
      setStatus('anonymous');
    });
    return () => setUnauthorizedHandler(undefined);
  }, []);

  const loginMutation = useMutation(loginUserMutation());
  const registerMutation = useMutation(registerUserMutation());

  const login = useCallback(
    async (email: string, password: string) => {
      try {
        const data = await loginMutation.mutateAsync({
          body: { user: { email, password } },
        });
        tokenStore.set(data.user.token);
        setUser(data.user);
        setStatus('authenticated');
        await queryClient.invalidateQueries({ queryKey: getCurrentUserQueryKey() });
      } catch (error) {
        // The login form renders an ApiError; the generated mutation throws the raw
        // error body, so wrap it to keep the message.
        throw new ApiError(error);
      }
    },
    [loginMutation, queryClient],
  );

  const register = useCallback(
    async (username: string, email: string, password: string) => {
      try {
        const data = await registerMutation.mutateAsync({
          body: { user: { username, email, password } },
        });
        tokenStore.set(data.user.token);
        setUser(data.user);
        setStatus('authenticated');
        await queryClient.invalidateQueries({ queryKey: getCurrentUserQueryKey() });
      } catch (error) {
        throw new ApiError(error);
      }
    },
    [registerMutation, queryClient],
  );

  const logout = useCallback(() => {
    tokenStore.clear();
    setUser(null);
    setStatus('anonymous');
    queryClient.removeQueries({ queryKey: getCurrentUserQueryKey() });
  }, [queryClient]);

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
