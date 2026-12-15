/**
 * WhatsApp provider contract.
 *
 * Every provider returns the same shape:
 *   send*() -> { providerMessageId, status: 'accepted' | 'delivered' }
 * and throws ProviderError with a safe message and retry classification.
 * Provider imports must never appear in auth/tournament services — they go
 * through the provider manager only.
 */

export class ProviderError extends Error {
  constructor(message, { code = 'PROVIDER_ERROR', retryable = false, status = null } = {}) {
    super(message);
    this.name = 'ProviderError';
    this.code = code;
    this.retryable = Boolean(retryable);
    this.status = status;
  }
}

export const DEFAULT_CAPABILITIES = Object.freeze({
  otp: true,
  template: true,
  text: true,
  media: false,
  deliveryReceipts: false,
  qrPairing: false,
});

export function providerMeta(id, capabilities = {}) {
  return { id, capabilities: { ...DEFAULT_CAPABILITIES, ...capabilities } };
}
