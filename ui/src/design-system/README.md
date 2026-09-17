# Design system

A small, dependency-free design system for Orest web apps. It has two layers:

- **Tokens** (`tokens.css`) — every color, space, radius, shadow, font, and
  transition. Components only read these variables, so re-theming is a change in
  one file. Light is the default; dark follows `prefers-color-scheme` and can be
  forced per subtree with `data-theme="light"` or `data-theme="dark"`.
- **Components** (`index.tsx` + `components.css`) — layout, surface, control,
  and feedback primitives with a small, composable API.

Import once at the app root:

```ts
import './design-system/index.css';
```

```tsx
import { Button, Card, CardBody, CardHeader, TextField } from './design-system';
```

## Tokens

| Group | Variables |
| --- | --- |
| Surfaces | `--color-bg`, `--color-surface`, `--color-surface-muted`, `--color-surface-sunken`, `--color-overlay` |
| Borders | `--color-border`, `--color-border-strong` |
| Text | `--color-text`, `--color-text-muted`, `--color-text-subtle`, `--color-text-inverse` |
| Accent | `--color-accent`, `--color-accent-hover`, `--color-accent-active`, `--color-accent-soft`, `--color-accent-soft-text`, `--color-accent-fg`, `--color-ring` |
| Status | `--color-{success,warning,danger,info}` and their `-soft` / `-soft-text` pairs |
| Syntax | `--syntax-{comment,keyword,string,number,property,type,punctuation,invalid,placeholder,placeholder-bg}` for the code editor |
| Radius | `--radius-xs` … `--radius-full` |
| Space | `--space-1` … `--space-12` (4px scale) |
| Type | `--font-sans`, `--font-mono`, `--text-xs` … `--text-3xl`, `--leading-*`, `--weight-*`, `--tracking-*` |
| Elevation | `--shadow-xs` … `--shadow-lg` |
| Motion | `--transition-fast`, `--transition`, `--transition-slow` |
| Layout | `--content-max`, `--topbar-height` |

Override any token on a subtree to theme part of the app:

```tsx
<div style={{ '--color-accent': '#0d9488' } as React.CSSProperties}>…</div>
```

## Components

| Component | Notes |
| --- | --- |
| `Stack` / `Cluster` / `Grid` | Flex/grid layout with a numeric `gap` mapped to the space scale. |
| `Divider` | Hairline rule. |
| `Button` | `variant`: `primary`, `secondary`, `ghost`, `danger`, `danger-ghost`; `size`: `sm`, `md`; `loading`, `block`. Defaults to `type="button"`. |
| `LinkButton` | A button that reads as an inline link. |
| `Input` / `Textarea` / `Select` | Bare controls with `invalid` state. |
| `Field` | Label, optional `hint` or `error`, and a required marker; wrap any control. |
| `TextField` / `TextareaField` / `SelectField` | `Field` + control with a generated id and wired label. |
| `SegmentedControl` | Accessible pressed-state group for view toggles. |
| `Card` + `CardHeader` / `CardBody` / `CardFooter` | Surface with optional title, description, and actions. |
| `Badge` | `tone`: `neutral`, `accent`, `success`, `warning`, `danger`, `info`. |
| `Avatar` | User avatar: the image when available, otherwise the name's initial. `size`: `sm`, `md`. |
| `Alert` | `tone` and optional `title` / `onDismiss`. |
| `Spinner` | `size`: `sm`, `md`. |
| `EmptyState` | Icon, title, description, optional action. |
| `ToastProvider` + `useToast` | Transient notifications (`success`, `error`, `info`, `warning`) with auto-dismiss and an `aria-live` region. Mount once near the app root. |
| `Table` | Wrapped, horizontally scrollable table. |
| `CodeBlock` | Monospace, scrollable block. |
| `PageHeader` | Title, description, breadcrumb, and actions. |
| `Dialog` / `ConfirmDialog` | Native `<dialog>` modals; `Dialog` holds arbitrary content, `ConfirmDialog` adds confirm/cancel actions. The caller owns the `open` state. |
| `cx` | Class-name join helper. |

## Conventions

- Every class is prefixed `ds-`. Application layout classes live in
  `src/app.css`, not here.
- Add a component only when it is reused or likely to be; keep app-specific
  compositions in `src/components`.
- The design system stays dependency-free. Components that need a third-party
  library (the CodeMirror `CodeEditor`, the `JsonTree`) live in `src/components`
  so this layer remains portable.
- A new color or size goes into `tokens.css` first, then a component.
