import { createHash, randomUUID } from 'node:crypto';

/** Structured API error with a stable machine-readable code. */
export class ApiError extends Error {
  constructor(status, code, message, details = null) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.details = details;
  }

  static badRequest(message = 'Bad request', details = null) {
    return new ApiError(400, 'BAD_REQUEST', message, details);
  }
  static validation(message = 'Validation failed', details = null) {
    return new ApiError(422, 'VALIDATION_FAILED', message, details);
  }
  static unauthenticated(message = 'Authentication required') {
    return new ApiError(401, 'UNAUTHENTICATED', message);
  }
  static forbidden(message = 'You do not have access to this resource') {
    return new ApiError(403, 'FORBIDDEN', message);
  }
  static notFound(message = 'Resource not found') {
    return new ApiError(404, 'NOT_FOUND', message);
  }
  static conflict(code = 'CONFLICT', message = 'Conflict', details = null) {
    return new ApiError(409, code, message, details);
  }
  static tooMany(message = 'Too many requests') {
    return new ApiError(429, 'RATE_LIMITED', message);
  }
  static unavailable(message = 'Service temporarily unavailable') {
    return new ApiError(503, 'UNAVAILABLE', message);
  }
}

const DEFAULT_CODES = {
  400: 'BAD_REQUEST',
  401: 'UNAUTHENTICATED',
  403: 'FORBIDDEN',
  404: 'NOT_FOUND',
  409: 'CONFLICT',
  422: 'VALIDATION_FAILED',
  429: 'RATE_LIMITED',
  503: 'UNAVAILABLE',
};

/** Express 4 does not forward async rejections; wrap every handler. */
export const asyncRoute = (fn) => (req, res, next) =>
  Promise.resolve(fn(req, res, next)).catch(next);

/** Attach a request ID (echoes a caller-provided safe ID, else a new UUID). */
export function requestIdMiddleware(req, res, next) {
  const incoming = String(req.headers['x-request-id'] || '').trim();
  req.id = /^[A-Za-z0-9._-]{8,80}$/.test(incoming) ? incoming : randomUUID();
  res.setHeader('x-request-id', req.id);
  next();
}

/** Consistent error envelope: { error: { code, message, requestId, details } }. */
export function errorHandler(log = console) {
  // eslint-disable-next-line no-unused-vars
  return (err, req, res, next) => {
    if (res.headersSent) return next(err);
    const isApiError = err instanceof ApiError;
    const status = isApiError
      ? err.status
      : Number.isInteger(err?.status) && err.status >= 400 && err.status < 600
        ? err.status
        : 500;
    const code = isApiError
      ? err.code
      : err?.code && status !== 500
        ? String(err.code)
        : DEFAULT_CODES[status] || (status === 500 ? 'INTERNAL_ERROR' : 'ERROR');
    const message =
      status >= 500 && !isApiError ? 'Internal server error' : err?.message || 'Request failed';
    if (status >= 500 && !err.quiet) {
      log.error?.(`[api/v1] ${req.method} ${req.originalUrl} → ${status} (${req.id})`, err);
    }
    res.status(status).json({
      error: {
        code,
        message,
        requestId: req.id || null,
        details: isApiError ? err.details ?? null : null,
      },
    });
  };
}

/** Append a 404 handler after all routes for the given router. */
export function notFoundHandler(req, _res, next) {
  next(ApiError.notFound('Route not found'));
}

export function sha256(value) {
  return createHash('sha256').update(String(value ?? '')).digest('hex');
}

/** Hash a client IP so audit rows never store raw addresses. */
export function hashIp(req, secret = '') {
  const forwarded = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim();
  const ip = forwarded || req.ip || req.socket?.remoteAddress || '';
  return sha256(`${secret}:${ip}`);
}

/** Parse a pagination limit (1..max), defaulting safely. */
export function parseLimit(value, { fallback = 20, max = 50 } = {}) {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.max(1, Math.min(max, Math.floor(n)));
}

export function encodeCursor(value) {
  return Buffer.from(JSON.stringify(value), 'utf8').toString('base64url');
}

export function decodeCursor(value) {
  if (!value) return null;
  try {
    return JSON.parse(Buffer.from(String(value), 'base64url').toString('utf8'));
  } catch {
    return null;
  }
}

/* ----------------------------------------------------------- validation */

export function validateString(value, field, { min = 1, max = 200, optional = false, trim = true } = {}) {
  if (value == null || value === '') {
    if (optional) return undefined;
    throw ApiError.validation(`${field} is required`, { field });
  }
  if (typeof value !== 'string') {
    throw ApiError.validation(`${field} must be a string`, { field });
  }
  const out = trim ? value.trim() : value;
  if (out.length < min || out.length > max) {
    throw ApiError.validation(`${field} must be between ${min} and ${max} characters`, {
      field,
      min,
      max,
    });
  }
  return out;
}

export function validateInt(value, field, { min = -Infinity, max = Infinity, optional = false } = {}) {
  if (value == null || value === '') {
    if (optional) return undefined;
    throw ApiError.validation(`${field} is required`, { field });
  }
  const n = Number(value);
  if (!Number.isInteger(n) || n < min || n > max) {
    throw ApiError.validation(`${field} must be an integer between ${min} and ${max}`, {
      field,
    });
  }
  return n;
}

/** Address of a picture on the web, or nothing. */
export const pictureUrl = (field) => (value) => {
  if (value === '' || value == null) return '';
  const url = validateString(value, field, { min: 1, max: 500 });
  if (!/^https?:\/\/[^\s"'<>]+$/i.test(url)) throw ApiError.validation(`${field} must be a web address`, { field });
  return url;
};

/** An id made by the app for a new team or player. */
export function clientId(value) {
  const id = String(value || '');
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{15,63}$/.test(id)) throw ApiError.validation('id is not valid', { field: 'id' });
  return id;
}
