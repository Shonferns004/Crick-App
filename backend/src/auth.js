import './env.js';
import { createHash, randomBytes } from 'node:crypto';
import jwt from 'jsonwebtoken';

export const JWT_SECRET = process.env.JWT_SECRET || 'dev-secret-change-me';
export const ADMIN_KEY = process.env.ADMIN_KEY || 'admin123';
export const DEVICE_TOKEN_TTL = process.env.REPLAY_DEVICE_TOKEN_TTL || '2h';

export function signUser(user) {
  return jwt.sign({ sub: user.id, name: user.name, role: user.role }, JWT_SECRET, { expiresIn: '30d' });
}

/** Short-lived token for the desktop media bridge. Bound to one device + match. */
export function signDeviceToken(device) {
  return jwt.sign(
    {
      sub: device.id,
      typ: 'broadcast-device',
      matchId: device.match_id || device.matchId || null,
      name: device.name || 'ActiScore Broadcast Connect',
      deviceName: device.name || '',
    },
    JWT_SECRET,
    { expiresIn: DEVICE_TOKEN_TTL },
  );
}

export function verifyDeviceToken(token) {
  const payload = jwt.verify(token, JWT_SECRET);
  if (payload.typ !== 'broadcast-device' || !payload.sub) {
    throw new Error('invalid device token');
  }
  return payload;
}

export function newRefreshToken() {
  return randomBytes(32).toString('hex');
}

export function hashToken(value) {
  return createHash('sha256').update(String(value || '')).digest('hex');
}

export function requireAuth(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) return res.status(401).json({ error: 'missing token' });
  try {
    req.user = jwt.verify(token, JWT_SECRET);
    return next();
  } catch {
    return res.status(401).json({ error: 'invalid token' });
  }
}

export function requireAdmin(req, res, next) {
  const key = req.headers['x-admin-key'] || req.query.key;
  if (key !== ADMIN_KEY) return res.status(401).json({ error: 'invalid admin key' });
  return next();
}
