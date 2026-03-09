import crypto from 'node:crypto';

export function decryptAesGcmB64({ keyB64, nB64, cB64, tB64 }) {
  const key = Buffer.from(keyB64, 'base64');
  const nonce = Buffer.from(nB64, 'base64');
  const cipherText = Buffer.from(cB64, 'base64');
  const tag = Buffer.from(tB64, 'base64');

  const decipher = crypto.createDecipheriv('aes-256-gcm', key, nonce);
  decipher.setAuthTag(tag);
  const clear = Buffer.concat([decipher.update(cipherText), decipher.final()]);
  return clear.toString('utf8');
}
