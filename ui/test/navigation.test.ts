import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { isAccessibleLocation, locationKey, readLastLocation, readSelection, rememberLocation, resolveSelection, selectionKey, writeSelection } from '../src/workspace/navigation.ts';

const access = { projects: [{ id: '2', teamId: '3' }, { id: '7', teamId: '9' }], teams: [{ id: '3' }] };
const memory = new Map<string, string>();
Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
  getItem: (key: string) => memory.get(key) ?? null,
  setItem: (key: string, value: string) => memory.set(key, value),
  removeItem: (key: string) => memory.delete(key),
} });
beforeEach(() => memory.clear());

test('project-only membership permits project pages without opening the parent team', () => {
  assert.equal(isAccessibleLocation('/projects/7/entries/10', access), true);
  assert.equal(isAccessibleLocation('/projects/7/settings/access', access), true);
  assert.equal(isAccessibleLocation('/teams/7/members', access), false);
  assert.equal(isAccessibleLocation('/shared-projects', access), true);
});

test('restores filters and settings sections for the same signed-in user', () => {
  rememberLocation('alice', '/projects/2/entries?kind=prompt&page=2');
  assert.equal(readLastLocation('alice', access), '/projects/2/entries?kind=prompt&page=2');
  assert.equal(readLastLocation('bob', access), null);
  rememberLocation('alice', '/teams/3/members');
  assert.equal(readLastLocation('alice', access), '/teams/3/members');
});

test('revoked membership invalidates and clears a saved destination', () => {
  rememberLocation('alice', '/projects/2/settings/general');
  assert.equal(readLastLocation('alice', { projects: [], teams: [] }), null);
  assert.equal(memory.has(locationKey('alice')), false);
});

test('account, unknown sections and external destinations cannot become return loops', () => {
  for (const path of ['/account/api-keys', '/', '/teams/new', '/projects/2/unknown', 'https://example.com', '//example.com', '/teams/99/projects']) {
    assert.equal(isAccessibleLocation(path, access), false, path);
    rememberLocation('alice', path);
    assert.equal(readLastLocation('alice', access), null, path);
  }
});

test('blocked browser storage does not prevent navigation', () => {
  const storage = globalThis.localStorage;
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, get() { throw new Error('Storage disabled'); } });
  try {
    assert.doesNotThrow(() => rememberLocation('alice', '/teams/3/projects'));
    assert.equal(readLastLocation('alice', access), null);
  } finally { Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: storage }); }
});


test('this tab retains its destination when another tab changes the saved preference', () => {
  const tabMemory = new Map<string, string>();
  Object.defineProperty(globalThis, 'sessionStorage', { configurable: true, value: {
    getItem: (key: string) => tabMemory.get(key) ?? null,
    setItem: (key: string, value: string) => tabMemory.set(key, value),
    removeItem: (key: string) => tabMemory.delete(key),
  } });
  try {
    rememberLocation('alice', '/teams/3/members');
    memory.set(locationKey('alice'), '/projects/2/entries');
    assert.equal(readLastLocation('alice', access), '/teams/3/members');
  } finally { Reflect.deleteProperty(globalThis, 'sessionStorage'); }
});

test('persists the chosen team and project per user', () => {
  writeSelection('alice', { teamId: '3', projectId: '2' });
  assert.deepEqual(readSelection('alice'), { teamId: '3', projectId: '2' });
  assert.equal(readSelection('bob'), null);
  assert.equal(memory.has(selectionKey('alice')), true);
});

test('selection survives malformed storage without throwing', () => {
  memory.set(selectionKey('alice'), 'not json');
  assert.equal(readSelection('alice'), null);
  memory.set(selectionKey('alice'), JSON.stringify({ projectId: '' }));
  assert.equal(readSelection('alice'), null);
  memory.set(selectionKey('alice'), JSON.stringify({ teamId: 5, projectId: '2' }));
  assert.deepEqual(readSelection('alice'), { teamId: null, projectId: '2' });
});

test('resolveSelection validates the project and derives its owning team', () => {
  writeSelection('alice', { teamId: '3', projectId: '2' });
  assert.deepEqual(resolveSelection('alice', access), { teamId: '3', projectId: '2' });
  // Project 7 belongs to team 9, which Alice is not a member of: Shared with me.
  writeSelection('alice', { teamId: '3', projectId: '7' });
  assert.deepEqual(resolveSelection('alice', access), { teamId: null, projectId: '7' });
  // A revoked project clears the remembered scope.
  writeSelection('alice', { teamId: '3', projectId: '404' });
  assert.equal(resolveSelection('alice', access), null);
});

test('a stale team id cannot outlive project access', () => {
  writeSelection('alice', { teamId: '999', projectId: '2' });
  assert.deepEqual(resolveSelection('alice', access), { teamId: '3', projectId: '2' });
});
