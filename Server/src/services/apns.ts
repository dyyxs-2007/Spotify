import crypto from 'crypto';
import http2 from 'http2';
import { query } from '../db/pool';

export interface PushNotificationPayload {
  title: string;
  body: string;
  category?: string;
  badge?: number;
  data?: Record<string, string>;
}

interface CachedJWT {
  token: string;
  issuedAt: number;
}

class APNsService {
  private cachedJWT: CachedJWT | null = null;

  get isConfigured(): boolean {
    return Boolean(
      process.env.APNS_KEY_ID &&
        process.env.APNS_TEAM_ID &&
        process.env.APNS_PRIVATE_KEY &&
        process.env.APNS_BUNDLE_ID,
    );
  }

  private createProviderJWT(): string | null {
    const keyId = process.env.APNS_KEY_ID;
    const teamId = process.env.APNS_TEAM_ID;
    const rawKey = process.env.APNS_PRIVATE_KEY;
    if (!keyId || !teamId || !rawKey) return null;

    const now = Math.floor(Date.now() / 1000);
    // APNs provider JWTs remain valid up to 60 min; rotate every 45 min
    if (this.cachedJWT && now - this.cachedJWT.issuedAt < 45 * 60) {
      return this.cachedJWT.token;
    }

    const header = Buffer.from(JSON.stringify({ alg: 'ES256', kid: keyId })).toString('base64url');
    const claims = Buffer.from(JSON.stringify({ iss: teamId, iat: now })).toString('base64url');
    const unsigned = `${header}.${claims}`;

    const pem = rawKey.includes('\\n') ? rawKey.replace(/\\n/g, '\n') : rawKey;
    const signer = crypto.createSign('SHA256');
    signer.update(unsigned);
    signer.end();
    const signature = signer.sign({ key: pem, dsaEncoding: 'ieee-p1363' }).toString('base64url');
    const jwt = `${unsigned}.${signature}`;
    this.cachedJWT = { token: jwt, issuedAt: now };
    return jwt;
  }

  async sendToUser(userId: string, payload: PushNotificationPayload): Promise<void> {
    if (!this.isConfigured) return;
    const bundleId = process.env.APNS_BUNDLE_ID!;
    const jwt = this.createProviderJWT();
    if (!jwt) return;

    try {
      const res = await query<{ token: string; environment: string }>(
        `SELECT token, environment FROM device_tokens WHERE user_id = $1`,
        [userId],
      );
      if (res.rows.length === 0) return;

      const bodyObj: Record<string, unknown> = {
        aps: {
          alert: { title: payload.title, body: payload.body },
          sound: 'default',
          ...(payload.badge !== undefined ? { badge: payload.badge } : {}),
          ...(payload.category ? { category: payload.category } : {}),
        },
        ...(payload.data || {}),
      };
      const serialized = JSON.stringify(bodyObj);

      await Promise.all(
        res.rows.map((row) =>
          this.dispatchSingle(row.token, row.environment === 'sandbox', bundleId, jwt, serialized).catch(() => {}),
        ),
      );
    } catch {
      // Never fail primary API flows due to push dispatch errors
    }
  }

  private dispatchSingle(
    deviceToken: string,
    sandbox: boolean,
    bundleId: string,
    jwt: string,
    body: string,
  ): Promise<void> {
    return new Promise((resolve) => {
      const host = sandbox ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com';
      const client = http2.connect(host);
      client.on('error', () => {
        client.close();
        resolve();
      });

      const req = client.request({
        ':method': 'POST',
        ':path': `/3/device/${deviceToken}`,
        authorization: `bearer ${jwt}`,
        'apns-topic': bundleId,
        'apns-push-type': 'alert',
        'apns-priority': '10',
        'content-type': 'application/json',
      });

      let statusCode = 0;
      req.on('response', (headers) => {
        statusCode = Number(headers[':status'] || 0);
        req.resume();
      });
      req.on('data', () => {
        // Drain error/response payload so HTTP/2 stream always reaches 'end'
      });
      req.on('end', () => {
        if (statusCode === 410) {
          void query(`DELETE FROM device_tokens WHERE token = $1`, [deviceToken]).catch(() => {});
        }
        client.close();
        resolve();
      });
      req.on('error', () => {
        client.close();
        resolve();
      });

      req.write(body);
      req.end();
    });
  }
}

export const apnsService = new APNsService();
