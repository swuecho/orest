/*
 * The component layer of the design system.
 *
 * Components are intentionally small and unopinionated so application code can
 * compose them. They resolve all visuals from the tokens in `tokens.css`; no
 * component hard-codes a color, spacing, or radius value.
 */

import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  type ButtonHTMLAttributes,
  type CSSProperties,
  type HTMLAttributes,
  type InputHTMLAttributes,
  type ReactNode,
  type SelectHTMLAttributes,
  type TextareaHTMLAttributes,
} from 'react';

export function cx(...values: Array<string | false | null | undefined>): string {
  return values.filter(Boolean).join(' ');
}

const gapStyle = (gap: number): CSSProperties => ({ gap: `var(--space-${gap})` });

/* ---------------------------------------------------------------- layout */

type StackProps = HTMLAttributes<HTMLDivElement> & { gap?: number };

export function Stack({ gap = 4, className, style, ...rest }: StackProps) {
  return (
    <div className={cx('ds-stack', className)} style={{ ...gapStyle(gap), ...style }} {...rest} />
  );
}

type ClusterProps = HTMLAttributes<HTMLDivElement> & {
  gap?: number;
  align?: CSSProperties['alignItems'];
  justify?: CSSProperties['justifyContent'];
};

export function Cluster({
  gap = 3,
  align = 'center',
  justify,
  className,
  style,
  ...rest
}: ClusterProps) {
  return (
    <div
      className={cx('ds-cluster', className)}
      style={{ ...gapStyle(gap), alignItems: align, justifyContent: justify, ...style }}
      {...rest}
    />
  );
}

type GridProps = HTMLAttributes<HTMLDivElement> & { min?: string; gap?: number };

export function Grid({ min = '16rem', gap = 4, className, style, ...rest }: GridProps) {
  return (
    <div
      className={cx('ds-grid', className)}
      style={{
        gridTemplateColumns: `repeat(auto-fit, minmax(min(${min}, 100%), 1fr))`,
        ...gapStyle(gap),
        ...style,
      }}
      {...rest}
    />
  );
}

export function Divider({ className }: { className?: string }) {
  return <hr className={cx('ds-divider', className)} />;
}

/* --------------------------------------------------------------- feedback */

export function Spinner({ size = 'md', className }: { size?: 'sm' | 'md'; className?: string }) {
  return (
    <span className={cx('ds-spinner', `ds-spinner--${size}`, className)} role="status" aria-label="Loading" />
  );
}

type BadgeTone = 'neutral' | 'accent' | 'success' | 'warning' | 'danger' | 'info';

export function Badge({
  tone = 'neutral',
  className,
  ...rest
}: HTMLAttributes<HTMLSpanElement> & { tone?: BadgeTone }) {
  return <span className={cx('ds-badge', `ds-badge--${tone}`, className)} {...rest} />;
}

type AvatarProps = {
  name: string;
  src?: string;
  size?: 'sm' | 'md';
  className?: string;
};

/** A user avatar: the image when available, otherwise the name's initial. */
export function Avatar({ name, src, size = 'sm', className }: AvatarProps) {
  const className_ = cx('ds-avatar', `ds-avatar--${size}`, className);
  if (src) {
    return <img className={className_} src={src} alt="" loading="lazy" />;
  }
  const initial = name.trim().charAt(0).toUpperCase() || '?';
  return (
    <span className={className_} aria-hidden="true">
      {initial}
    </span>
  );
}

type AlertTone = 'info' | 'success' | 'warning' | 'danger';

type AlertProps = {
  tone?: AlertTone;
  title?: ReactNode;
  children?: ReactNode;
  onDismiss?: () => void;
  className?: string;
};

export function Alert({ tone = 'info', title, children, onDismiss, className }: AlertProps) {
  return (
    <div
      className={cx('ds-alert', `ds-alert--${tone}`, className)}
      role={tone === 'danger' ? 'alert' : 'status'}
    >
      <div className="ds-alert__content">
        {title ? <span className="ds-alert__title">{title}</span> : null}
        {children ? <span>{children}</span> : null}
      </div>
      {onDismiss ? (
        <button type="button" className="ds-alert__dismiss" onClick={onDismiss} aria-label="Dismiss">
          ×
        </button>
      ) : null}
    </div>
  );
}

type EmptyStateProps = {
  icon?: ReactNode;
  title: ReactNode;
  description?: ReactNode;
  action?: ReactNode;
  className?: string;
};

export function EmptyState({ icon, title, description, action, className }: EmptyStateProps) {
  return (
    <div className={cx('ds-empty', className)}>
      {icon ? <div className="ds-empty__icon">{icon}</div> : null}
      <p className="ds-empty__title">{title}</p>
      {description ? <p className="ds-empty__description">{description}</p> : null}
      {action}
    </div>
  );
}

/* ----------------------------------------------------------------- toasts */

type ToastTone = 'info' | 'success' | 'warning' | 'danger';

type ToastInput = {
  message: ReactNode;
  title?: ReactNode;
  tone?: ToastTone;
  /** Auto-dismiss delay in ms; 0 keeps the toast until dismissed. */
  duration?: number;
};

type ToastRecord = ToastInput & { id: number };

type ToastContextValue = {
  show: (toast: ToastInput) => number;
  dismiss: (id: number) => void;
  success: (message: ReactNode, title?: ReactNode) => number;
  error: (message: ReactNode, title?: ReactNode) => number;
  info: (message: ReactNode, title?: ReactNode) => number;
  warning: (message: ReactNode, title?: ReactNode) => number;
};

const ToastContext = createContext<ToastContextValue | undefined>(undefined);

let toastSequence = 0;

/** Renders transient notifications and exposes `useToast` to descendants. */
export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<ToastRecord[]>([]);
  const timers = useRef(new Map<number, ReturnType<typeof setTimeout>>());

  const dismiss = useCallback((id: number) => {
    const timer = timers.current.get(id);
    if (timer) {
      clearTimeout(timer);
      timers.current.delete(id);
    }
    setToasts((current) => current.filter((toast) => toast.id !== id));
  }, []);

  const show = useCallback(
    (toast: ToastInput) => {
      const id = ++toastSequence;
      const duration = toast.duration ?? 5000;
      setToasts((current) => [...current, { ...toast, id }]);
      if (duration > 0) {
        const timer = setTimeout(() => dismiss(id), duration);
        timers.current.set(id, timer);
      }
      return id;
    },
    [dismiss],
  );

  useEffect(() => {
    const pending = timers.current;
    return () => {
      pending.forEach((timer) => clearTimeout(timer));
    };
  }, []);

  const value = useMemo<ToastContextValue>(
    () => ({
      show,
      dismiss,
      success: (message, title) => show({ message, title, tone: 'success' }),
      error: (message, title) => show({ message, title, tone: 'danger', duration: 8000 }),
      info: (message, title) => show({ message, title, tone: 'info' }),
      warning: (message, title) => show({ message, title, tone: 'warning' }),
    }),
    [show, dismiss],
  );

  return (
    <ToastContext.Provider value={value}>
      {children}
      <div className="ds-toast-region" role="region" aria-label="Notifications">
        {toasts.map((toast) => (
          <div
            key={toast.id}
            className={cx('ds-toast', `ds-toast--${toast.tone ?? 'info'}`)}
            role={toast.tone === 'danger' ? 'alert' : 'status'}
          >
            <div className="ds-toast__content">
              {toast.title ? <span className="ds-toast__title">{toast.title}</span> : null}
              <span>{toast.message}</span>
            </div>
            <button
              type="button"
              className="ds-toast__dismiss"
              onClick={() => dismiss(toast.id)}
              aria-label="Dismiss notification"
            >
              ×
            </button>
          </div>
        ))}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast(): ToastContextValue {
  const context = useContext(ToastContext);
  if (!context) throw new Error('useToast must be used inside ToastProvider');
  return context;
}

/* --------------------------------------------------------------- controls */

type ButtonVariant = 'primary' | 'secondary' | 'ghost' | 'danger' | 'danger-ghost';
type ButtonSize = 'sm' | 'md';

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: ButtonVariant;
  size?: ButtonSize;
  loading?: boolean;
  block?: boolean;
};

export function Button({
  variant = 'primary',
  size = 'md',
  loading = false,
  block = false,
  disabled,
  className,
  children,
  type = 'button',
  ...rest
}: ButtonProps) {
  return (
    <button
      type={type}
      className={cx(
        'ds-button',
        `ds-button--${variant}`,
        `ds-button--${size}`,
        block && 'ds-button--block',
        className,
      )}
      disabled={disabled || loading}
      {...rest}
    >
      {loading ? <Spinner size="sm" /> : null}
      {children}
    </button>
  );
}

export function LinkButton({ className, type = 'button', ...rest }: ButtonHTMLAttributes<HTMLButtonElement>) {
  return <button type={type} className={cx('ds-link-button', className)} {...rest} />;
}

type FieldProps = {
  label?: ReactNode;
  hint?: ReactNode;
  error?: ReactNode;
  required?: boolean;
  htmlFor?: string;
  /** Id of the element that describes the control (hint or error text). */
  descriptionId?: string;
  className?: string;
  children: ReactNode;
};

export function Field({
  label,
  hint,
  error,
  required,
  htmlFor,
  descriptionId,
  className,
  children,
}: FieldProps) {
  return (
    <div className={cx('ds-field', className)}>
      {label ? (
        <label className="ds-field__label" htmlFor={htmlFor}>
          {label}
          {required ? (
            <span className="ds-field__required" aria-hidden="true">
              *
            </span>
          ) : null}
        </label>
      ) : null}
      {children}
      {error ? (
        <p className="ds-field__error" id={descriptionId} role="alert">
          {error}
        </p>
      ) : hint ? (
        <p className="ds-field__hint" id={descriptionId}>
          {hint}
        </p>
      ) : null}
    </div>
  );
}

export function Input({
  className,
  invalid,
  ...rest
}: InputHTMLAttributes<HTMLInputElement> & { invalid?: boolean }) {
  return (
    <input
      className={cx('ds-input', invalid && 'ds-input--invalid', className)}
      aria-invalid={invalid || undefined}
      {...rest}
    />
  );
}

export function Textarea({
  className,
  invalid,
  ...rest
}: TextareaHTMLAttributes<HTMLTextAreaElement> & { invalid?: boolean }) {
  return (
    <textarea
      className={cx('ds-textarea', invalid && 'ds-textarea--invalid', className)}
      aria-invalid={invalid || undefined}
      {...rest}
    />
  );
}

export function Select({
  className,
  invalid,
  ...rest
}: SelectHTMLAttributes<HTMLSelectElement> & { invalid?: boolean }) {
  return (
    <select
      className={cx('ds-select', invalid && 'ds-select--invalid', className)}
      aria-invalid={invalid || undefined}
      {...rest}
    />
  );
}

type FieldControlProps = {
  label: ReactNode;
  hint?: ReactNode;
  error?: ReactNode;
  required?: boolean;
  className?: string;
};

export function TextField({
  label,
  hint,
  error,
  required,
  className,
  ...rest
}: Omit<InputHTMLAttributes<HTMLInputElement>, 'id'> & FieldControlProps) {
  const id = useId();
  const descriptionId = `${id}-description`;
  const hasDescription = Boolean(error || hint);
  return (
    <Field
      label={label}
      hint={hint}
      error={error}
      required={required}
      htmlFor={id}
      descriptionId={hasDescription ? descriptionId : undefined}
      className={className}
    >
      <Input
        {...rest}
        id={id}
        invalid={Boolean(error)}
        required={required}
        aria-describedby={
          rest['aria-describedby'] ?? (hasDescription ? descriptionId : undefined)
        }
      />
    </Field>
  );
}

export function TextareaField({
  label,
  hint,
  error,
  required,
  className,
  ...rest
}: Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, 'id'> & FieldControlProps) {
  const id = useId();
  const descriptionId = `${id}-description`;
  const hasDescription = Boolean(error || hint);
  return (
    <Field
      label={label}
      hint={hint}
      error={error}
      required={required}
      htmlFor={id}
      descriptionId={hasDescription ? descriptionId : undefined}
      className={className}
    >
      <Textarea
        {...rest}
        id={id}
        invalid={Boolean(error)}
        required={required}
        aria-describedby={
          rest['aria-describedby'] ?? (hasDescription ? descriptionId : undefined)
        }
      />
    </Field>
  );
}

export function SelectField({
  label,
  hint,
  error,
  required,
  className,
  children,
  ...rest
}: Omit<SelectHTMLAttributes<HTMLSelectElement>, 'id'> & FieldControlProps) {
  const id = useId();
  const descriptionId = `${id}-description`;
  const hasDescription = Boolean(error || hint);
  return (
    <Field
      label={label}
      hint={hint}
      error={error}
      required={required}
      htmlFor={id}
      descriptionId={hasDescription ? descriptionId : undefined}
      className={className}
    >
      <Select
        {...rest}
        id={id}
        invalid={Boolean(error)}
        required={required}
        aria-describedby={
          rest['aria-describedby'] ?? (hasDescription ? descriptionId : undefined)
        }
      >
        {children}
      </Select>
    </Field>
  );
}

type SegmentOption<T extends string> = { value: T; label: ReactNode };

type SegmentedControlProps<T extends string> = {
  value: T;
  onChange: (value: T) => void;
  options: Array<SegmentOption<T>>;
  block?: boolean;
  ariaLabel?: string;
  className?: string;
};

export function SegmentedControl<T extends string>({
  value,
  onChange,
  options,
  block,
  ariaLabel,
  className,
}: SegmentedControlProps<T>) {
  return (
    <div
      className={cx('ds-segmented', block && 'ds-segmented--block', className)}
      role="group"
      aria-label={ariaLabel}
    >
      {options.map((option) => (
        <button
          key={option.value}
          type="button"
          className="ds-segmented__item"
          aria-pressed={option.value === value}
          onClick={() => onChange(option.value)}
        >
          {option.label}
        </button>
      ))}
    </div>
  );
}

/* -------------------------------------------------------------- surfaces */

export function Card({ className, ...rest }: HTMLAttributes<HTMLElement>) {
  return <section className={cx('ds-card', className)} {...rest} />;
}

type CardHeaderProps = {
  title?: ReactNode;
  description?: ReactNode;
  actions?: ReactNode;
  className?: string;
  children?: ReactNode;
};

export function CardHeader({ title, description, actions, className, children }: CardHeaderProps) {
  return (
    <header className={cx('ds-card__header', className)}>
      <div className="ds-card__heading">
        {title ? <h2 className="ds-card__title">{title}</h2> : null}
        {description ? <p className="ds-card__description">{description}</p> : null}
        {children}
      </div>
      {actions ? <div className="ds-card__actions">{actions}</div> : null}
    </header>
  );
}

export function CardBody({ className, ...rest }: HTMLAttributes<HTMLDivElement>) {
  return <div className={cx('ds-card__body', className)} {...rest} />;
}

export function CardFooter({ className, ...rest }: HTMLAttributes<HTMLDivElement>) {
  return <div className={cx('ds-card__footer', className)} {...rest} />;
}

export function CodeBlock({ className, children }: { className?: string; children: ReactNode }) {
  return <pre className={cx('ds-code', className)}>{children}</pre>;
}

export function Table({ className, children, ...rest }: HTMLAttributes<HTMLTableElement>) {
  return (
    <div className="ds-table-wrap">
      <table className={cx('ds-table', className)} {...rest}>
        {children}
      </table>
    </div>
  );
}

type PageHeaderProps = {
  title: ReactNode;
  description?: ReactNode;
  breadcrumb?: ReactNode;
  actions?: ReactNode;
  className?: string;
};

export function PageHeader({ title, description, breadcrumb, actions, className }: PageHeaderProps) {
  return (
    <header className={cx('ds-page-header', className)}>
      <div className="ds-page-header__main">
        {breadcrumb ? <div className="ds-page-header__breadcrumb">{breadcrumb}</div> : null}
        <h1 className="ds-page-header__title">{title}</h1>
        {description ? <p className="ds-page-header__description">{description}</p> : null}
      </div>
      {actions ? <div className="ds-page-header__actions">{actions}</div> : null}
    </header>
  );
}

/* --------------------------------------------------------------- dialogs */

/** Shows or hides a native `<dialog>` as `open` changes. */
function useModalDialog(open: boolean) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;
    if (open && !dialog.open) dialog.showModal();
    if (!open && dialog.open) dialog.close();
  }, [open]);

  return ref;
}

type DialogProps = {
  open: boolean;
  title: ReactNode;
  description?: ReactNode;
  onClose: () => void;
  className?: string;
  children: ReactNode;
};

/**
 * A dismissable modal with a title and arbitrary content.
 *
 * Uses the native `<dialog>` element so the browser owns focus trapping, Escape, and
 * the top layer. The backdrop and the close button both call `onClose`; the caller
 * owns the `open` state, like `ConfirmDialog`.
 */
export function Dialog({
  open,
  title,
  description,
  onClose,
  className,
  children,
}: DialogProps) {
  const ref = useModalDialog(open);

  return (
    <dialog
      ref={ref}
      className={cx('ds-dialog', className)}
      aria-label={typeof title === 'string' ? title : undefined}
      onCancel={(event) => {
        event.preventDefault();
        onClose();
      }}
      onClick={(event) => {
        if (event.target === ref.current) onClose();
      }}
    >
      <div className="ds-dialog__header">
        <div>
          <h2 className="ds-dialog__title">{title}</h2>
          {description ? <p className="ds-dialog__description">{description}</p> : null}
        </div>
        <button type="button" className="ds-dialog__close" aria-label="Close" onClick={onClose}>
          ×
        </button>
      </div>
      <div className="ds-dialog__content">{children}</div>
    </dialog>
  );
}

type ConfirmDialogProps = {
  open: boolean;
  title: ReactNode;
  description?: ReactNode;
  confirmLabel?: string;
  cancelLabel?: string;
  tone?: 'primary' | 'danger';
  onConfirm: () => void;
  onCancel: () => void;
};

export function ConfirmDialog({
  open,
  title,
  description,
  confirmLabel = 'Confirm',
  cancelLabel = 'Cancel',
  tone = 'primary',
  onConfirm,
  onCancel,
}: ConfirmDialogProps) {
  const ref = useModalDialog(open);

  return (
    <dialog
      ref={ref}
      className="ds-dialog"
      aria-label={typeof title === 'string' ? title : undefined}
      onCancel={(event) => {
        event.preventDefault();
        onCancel();
      }}
      onClick={(event) => {
        if (event.target === ref.current) onCancel();
      }}
    >
      <div className="ds-dialog__body">
        <h2 className="ds-dialog__title">{title}</h2>
        {description ? <p className="ds-dialog__description">{description}</p> : null}
      </div>
      <div className="ds-dialog__actions">
        <Button variant="secondary" onClick={onCancel}>
          {cancelLabel}
        </Button>
        <Button variant={tone === 'danger' ? 'danger' : 'primary'} onClick={onConfirm}>
          {confirmLabel}
        </Button>
      </div>
    </dialog>
  );
}
