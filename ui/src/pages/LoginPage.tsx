import { useState, type FormEvent } from 'react';
import { Navigate, useLocation } from 'react-router-dom';
import { useAuth } from '../auth/AuthContext';
import { LayersIcon } from '../components/icons';
import {
  Alert,
  Button,
  Card,
  CardBody,
  SegmentedControl,
  Stack,
  TextField,
} from '../design-system';

type LocationState = { from?: string };
type Mode = 'login' | 'register';

export function LoginPage() {
  const { status, login, register } = useAuth();
  const location = useLocation();
  const from = (location.state as LocationState | null)?.from ?? '/entries';

  const [mode, setMode] = useState<Mode>('login');
  const [username, setUsername] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  if (status === 'authenticated') return <Navigate to={from} replace />;

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (mode === 'login') await login(email, password);
      else await register(username, email, password);
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Request failed');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="auth">
      <Card className="auth__card">
        <CardBody>
          <div className="auth__intro">
            <span className="auth__mark">
              <LayersIcon size={22} />
            </span>
            <h1 className="auth__title">Registry</h1>
            <p className="auth__subtitle">Config, template, and prompt management.</p>
          </div>

          <SegmentedControl
            block
            ariaLabel="Authentication mode"
            value={mode}
            onChange={(next) => {
              setMode(next);
              setError(null);
            }}
            options={[
              { value: 'login', label: 'Sign in' },
              { value: 'register', label: 'Register' },
            ]}
          />

          <form onSubmit={onSubmit}>
            <Stack gap={4}>
              {mode === 'register' ? (
                <TextField
                  label="Username"
                  value={username}
                  onChange={(event) => setUsername(event.target.value)}
                  autoComplete="username"
                  required
                />
              ) : null}
              <TextField
                label="Email"
                type="email"
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                autoComplete="email"
                required
              />
              <TextField
                label="Password"
                type="password"
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                autoComplete={mode === 'login' ? 'current-password' : 'new-password'}
                minLength={8}
                hint={mode === 'register' ? 'At least 8 characters.' : undefined}
                required
              />
              {error ? <Alert tone="danger">{error}</Alert> : null}
              <Button type="submit" block loading={busy}>
                {mode === 'login' ? 'Sign in' : 'Create account'}
              </Button>
            </Stack>
          </form>
        </CardBody>
      </Card>
    </div>
  );
}
