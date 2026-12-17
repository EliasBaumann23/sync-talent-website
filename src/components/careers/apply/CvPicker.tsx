import { useRef, useState, type DragEvent } from 'react';
import { Button } from '@/components/ui/button';
import { formatFileSize, validateCv, type ErrorCode, type Lang } from '@/lib/careers/application';
import { copy } from '@/lib/careers/application-copy';

// Local file selection only: the file stays in browser memory and is never read, uploaded or stored here.
export function CvPicker({ lang, file, error, disabled, onChange, focusRef }: {
  lang: Lang;
  file: File | null;
  error?: ErrorCode;
  disabled?: boolean;
  onChange: (file: File | null, error: ErrorCode | null) => void;
  focusRef?: (element: HTMLElement | null) => void;
}) {
  const t = copy[lang];
  const input = useRef<HTMLInputElement>(null);
  const [over, setOver] = useState(false);
  const take = (candidate: File | undefined) => {
    if (input.current) input.current.value = '';
    if (!candidate) return;
    const problem = validateCv(candidate);
    onChange(problem ? null : candidate, problem);
  };
  const drop = (event: DragEvent) => {
    event.preventDefault();
    setOver(false);
    if (!disabled) take(event.dataTransfer.files[0]);
  };
  return (
    <div>
      <p id="cv-label" className="block text-[11px] font-semibold uppercase tracking-[0.16em] text-ink-muted">
        {t.cvAttach} <span aria-hidden="true" className="text-turquoise">*</span>
      </p>
      <div
        onDragOver={(event) => { event.preventDefault(); setOver(true); }}
        onDragLeave={() => setOver(false)}
        onDrop={drop}
        className={`mt-2 rounded-sm border border-dashed p-5 ${error ? 'border-destructive' : over ? 'border-turquoise bg-turquoise/5' : 'border-hairline'} bg-white`}
      >
        <input
          ref={input}
          type="file"
          accept="application/pdf,.pdf"
          hidden
          tabIndex={-1}
          aria-hidden="true"
          data-testid="cv-input"
          onChange={(event) => take(event.target.files?.[0])}
        />
        {file ? (
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-center">
            <p className="min-w-0 text-sm text-navy" data-testid="cv-selected">
              <span className="sr-only">{t.cvSelected}: </span>
              <span className="block break-all font-medium">{file.name}</span>
              <span className="text-ink-muted">{formatFileSize(file.size, lang)}</span>
            </p>
            <div className="flex flex-wrap gap-2">
              <Button type="button" variant="outline" size="sm" disabled={disabled} ref={focusRef} aria-describedby="cv-rules" onClick={() => input.current?.click()}>
                {t.cvReplace}
              </Button>
              <Button type="button" variant="ghost" size="sm" disabled={disabled} onClick={() => onChange(null, null)}>
                {t.cvRemove}
              </Button>
            </div>
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-center">
            <p className="min-w-0 text-sm text-ink-muted">{t.cvDrop}</p>
            <Button
              type="button"
              variant="outline"
              disabled={disabled}
              ref={focusRef}
              aria-labelledby="cv-label cv-select"
              aria-describedby={error ? 'cv-rules cv-error' : 'cv-rules'}
              aria-invalid={error ? true : undefined}
              onClick={() => input.current?.click()}
            >
              <span id="cv-select">{t.cvSelect}</span>
            </Button>
          </div>
        )}
      </div>
      <p id="cv-rules" className="mt-2 text-xs text-ink-muted">{t.cvRules}</p>
      {error && <p id="cv-error" role="alert" className="mt-1 text-sm text-destructive">{t.errors[error]}</p>}
    </div>
  );
}
