/* Authored line icons — one stroke weight, one corner language. */

const paths = {
  overview: (
    <>
      <rect x="3.5" y="3.5" width="7" height="7" rx="1.2" />
      <rect x="13.5" y="3.5" width="7" height="7" rx="1.2" />
      <rect x="3.5" y="13.5" width="7" height="7" rx="1.2" />
      <rect x="13.5" y="13.5" width="7" height="7" rx="1.2" />
    </>
  ),
  posts: (
    <>
      <path d="M4 5.5h16v10.5H9.5L5 19.5V16H4Z" />
      <path d="M8 9.5h8M8 12.5h5" />
    </>
  ),
  whatsapp: (
    <>
      <path d="M4 5.5h16v10.5H9.5L5 19.5V16H4Z" />
      <path d="M8.5 9.2c.5 2.4 2 3.9 4.4 4.4l1.2-1.4 2.1.8c-.3 1.2-1.2 1.8-2.4 1.8-2.8 0-5.2-2.4-5.2-5.2 0-.5.2-1 .5-1.2Z" />
    </>
  ),
  officials: (
    <>
      <rect x="4.5" y="4.5" width="15" height="15" rx="2" />
      <circle cx="12" cy="9.5" r="3" />
      <path d="M7.5 17c.7-2 2.3-3.1 4.5-3.1s3.8 1.1 4.5 3.1" />
    </>
  ),
  tickers: (
    <>
      <path d="M4 10v4a1 1 0 0 0 1 1h2.2L12 18V6L7.2 9H5a1 1 0 0 0-1 1Z" />
      <path d="M15.5 9.2a4 4 0 0 1 0 5.6M18 6.8a7.6 7.6 0 0 1 0 10.4" />
    </>
  ),
  overlays: (
    <>
      <path d="m12 3.5 8.5 4.3L12 12 3.5 7.8Z" />
      <path d="m3.5 12.2 8.5 4.3 8.5-4.3M3.5 16.5 12 20.8l8.5-4.3" />
    </>
  ),
  scoring: (
    <>
      <path d="M3.5 12h3.2l2.3-6 3.4 12 2.6-8 1.8 4h3.7" />
    </>
  ),
  discovery: (
    <>
      <circle cx="12" cy="12" r="8.5" />
      <path d="m14.9 9.1-1.6 4.2-4.2 1.6 1.6-4.2Z" />
    </>
  ),
  badges: (
    <>
      <circle cx="12" cy="9.5" r="5.5" />
      <path d="m8.2 13.8-1.7 6 5.5-2.8 5.5 2.8-1.7-6" />
    </>
  ),
  matches: (
    <>
      <path d="M6 21V4M6 4.6h10.6l-2.2 3.6 2.2 3.6H6" />
    </>
  ),
  users: (
    <>
      <circle cx="9.5" cy="8.5" r="3.3" />
      <path d="M3.6 19.4c.6-3 3-4.7 5.9-4.7s5.3 1.7 5.9 4.7" />
      <path d="M16.4 6.2a3 3 0 0 1 0 5.7M18.2 15.2c1.5.5 2.5 1.9 2.8 3.9" />
    </>
  ),
  orders: (
    <>
      <path d="M4.5 8.5h15l-1.1 11h-12.8Z" />
      <path d="M8.6 8.5V7a3.4 3.4 0 0 1 6.8 0v1.5" />
    </>
  ),
  refresh: (
    <>
      <path d="M20 12a8 8 0 1 1-2.6-5.9" />
      <path d="M20 4.5V9h-4.5" />
    </>
  ),
  logout: (
    <>
      <path d="M14.5 4.5H6.5v15h8" />
      <path d="M12.5 12h8M17.5 9l3 3-3 3" />
    </>
  ),
  external: (
    <>
      <path d="M13.5 4.5h6v6" />
      <path d="M19.5 4.5 11 13" />
      <path d="M18.5 14.5v4a1 1 0 0 1-1 1h-12a1 1 0 0 1-1-1v-12a1 1 0 0 1 1-1h4" />
    </>
  ),
  plus: <path d="M12 5v14M5 12h14" />,
  play: (
    <>
      <path d="M8.5 5.5v13l10-6.5Z" />
    </>
  ),
  upload: (
    <>
      <path d="M12 15.5V4.5M8.5 8 12 4.5 15.5 8" />
      <path d="M4.5 14.5v3a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2v-3" />
    </>
  ),
  trash: (
    <>
      <path d="M4.5 7h15M9.5 7V5h5v2M7 7l.8 12.5h8.4L17 7" />
      <path d="M10.4 10.5v6M13.6 10.5v6" />
    </>
  ),
  edit: (
    <>
      <path d="M4.5 19.5h4L20 8a2.1 2.1 0 0 0-3-3L5.5 16.5Z" />
      <path d="m14.5 7.5 3 3" />
    </>
  ),
  eye: (
    <>
      <path d="M3 12s3.4-6 9-6 9 6 9 6-3.4 6-9 6-9-6-9-6Z" />
      <circle cx="12" cy="12" r="2.6" />
    </>
  ),
  eyeOff: (
    <>
      <path d="M4 4.5 20 20.5" />
      <path d="M9.9 6.3A9.6 9.6 0 0 1 12 6c5.6 0 9 6 9 6a15 15 0 0 1-3.1 3.6M6.3 8.2A15.6 15.6 0 0 0 3 12s3.4 6 9 6a9.4 9.4 0 0 0 3.4-.6" />
    </>
  ),
  check: <path d="m4.5 12.5 5 5 10-11" />,
  alert: (
    <>
      <path d="M12 4 2.8 20h18.4Z" />
      <path d="M12 9.5v5M12 17.4v.1" />
    </>
  ),
  arrowRight: <path d="M4.5 12h14M13 6.5l5.5 5.5L13 17.5" />,
  close: <path d="m5 5 14 14M19 5 5 19" />,
  copy: (
    <>
      <rect x="8.5" y="8.5" width="11" height="11" rx="1.4" />
      <path d="M15.5 5.5h-10a1 1 0 0 0-1 1v10" />
    </>
  ),
  key: (
    <>
      <circle cx="8" cy="12" r="3.5" />
      <path d="M11.5 12h9M17.5 12v3M20.5 12v2.2" />
    </>
  ),
  server: (
    <>
      <rect x="3.5" y="4.5" width="17" height="6" rx="1.2" />
      <rect x="3.5" y="13.5" width="17" height="6" rx="1.2" />
      <path d="M7 7.5h.1M7 16.5h.1" />
    </>
  ),
};

export function Icon({ name, size = 16, strokeWidth = 1.7, className }) {
  const shape = paths[name];
  if (!shape) return null;
  return (
    <svg
      className={className}
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {shape}
    </svg>
  );
}

export function BrandMark({ size = 22 }) {
  return (
    <svg width={size} height={size} viewBox="0 0 32 32" aria-hidden="true" focusable="false">
      <circle cx="16" cy="16" r="12" fill="none" stroke="currentColor" strokeWidth="1.6" />
      <path d="M10 5.5c4 5.5 4 15.5 0 21" fill="none" stroke="currentColor" strokeWidth="1.2" strokeDasharray="2 2.4" opacity=".6" />
      <path d="M22 5.5c-4 5.5-4 15.5 0 21" fill="none" stroke="currentColor" strokeWidth="1.2" opacity=".35" />
      <circle cx="16" cy="16" r="2.2" fill="currentColor" />
    </svg>
  );
}
