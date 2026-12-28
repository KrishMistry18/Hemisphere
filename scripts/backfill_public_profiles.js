/**
 * Idempotent, non-destructive backfill script for `public_profiles/{userId}`.
 *
 * Copies ONLY explicitly allowlisted non-sensitive fields from `users/{userId}`
 * into `public_profiles/{userId}`. Never logs private user data (email, phone,
 * emergency contacts, coordinates, or names).
 *
 * Usage (do NOT run against production without explicit approval):
 *   Dry-run (default, makes zero writes):
 *     node scripts/backfill_public_profiles.js --dry-run
 *
 *   Apply changes (requires GOOGLE_APPLICATION_CREDENTIALS or ADC):
 *     node scripts/backfill_public_profiles.js --apply
 *
 * Prerequisites:
 *   Install `firebase-admin` in a separate admin tooling environment or with
 *   `npm install --no-save firebase-admin` (do NOT commit admin credentials).
 */

const ALLOWED_KEYS = [
  'userId',
  'displayName',
  'photoUrl',
  'bio',
  'followers',
  'following',
];

function sanitizeString(value, fallback = '') {
  return typeof value === 'string' ? value : fallback;
}

function sanitizeUidList(value) {
  if (!Array.isArray(value)) return [];
  const unique = new Set();
  for (const item of value) {
    if (typeof item === 'string' && item.trim().length > 0) {
      unique.add(item);
    }
  }
  return Array.from(unique);
}

/**
 * Pure projection from a private `users/{uid}` document into a strictly
 * allowlisted `public_profiles/{uid}` payload.
 */
function buildPublicProfile(userId, privateData) {
  const data = privateData && typeof privateData === 'object' ? privateData : {};
  const displayName = sanitizeString(data.displayName).trim() || 'User';

  // Build strictly from explicit allowlist — never spread privateData.
  const projected = {
    userId,
    displayName,
    photoUrl: sanitizeString(data.photoUrl, ''),
    bio: sanitizeString(data.bio, ''),
    followers: sanitizeUidList(data.followers),
    following: sanitizeUidList(data.following),
  };

  for (const key of Object.keys(projected)) {
    if (!ALLOWED_KEYS.includes(key)) {
      throw new Error(`Disallowed key encountered during projection: ${key}`);
    }
  }
  return projected;
}

async function main() {
  const args = new Set(process.argv.slice(2));
  const apply = args.has('--apply');
  const dryRun = !apply || args.has('--dry-run');

  if (apply && args.has('--dry-run')) {
    console.error('Specify either --dry-run or --apply, not both.');
    process.exit(1);
  }

  let admin;
  try {
    admin = require('firebase-admin');
  } catch {
    console.error(
      'Missing firebase-admin. Run with admin tooling (e.g., npm install --no-save firebase-admin).',
    );
    process.exit(1);
  }

  if (admin.apps.length === 0) {
    admin.initializeApp();
  }
  const db = admin.firestore();

  const stats = {
    mode: dryRun ? 'dry-run' : 'apply',
    totalUsers: 0,
    alreadyPublic: 0,
    toCreate: 0,
    created: 0,
    skippedInvalid: 0,
  };

  const usersSnap = await db.collection('users').get();
  stats.totalUsers = usersSnap.size;

  const batchSize = 400;
  let batch = db.batch();
  let pendingInBatch = 0;

  for (const docSnap of usersSnap.docs) {
    const userId = docSnap.id;
    if (!userId || typeof userId !== 'string') {
      stats.skippedInvalid++;
      continue;
    }

    const pubRef = db.collection('public_profiles').doc(userId);
    const pubSnap = await pubRef.get();
    if (pubSnap.exists) {
      stats.alreadyPublic++;
      continue;
    }

    const publicPayload = buildPublicProfile(userId, docSnap.data());
    stats.toCreate++;

    if (!dryRun) {
      batch.set(pubRef, publicPayload);
      pendingInBatch++;
      if (pendingInBatch >= batchSize) {
        await batch.commit();
        stats.created += pendingInBatch;
        batch = db.batch();
        pendingInBatch = 0;
      }
    }
  }

  if (!dryRun && pendingInBatch > 0) {
    await batch.commit();
    stats.created += pendingInBatch;
  }

  // Output summary counts only — never private user data.
  console.log(JSON.stringify(stats, null, 2));
}

if (require.main === module) {
  main().catch((err) => {
    console.error('Backfill failed:', err.code || err.message || 'unknown error');
    process.exit(1);
  });
}

module.exports = { ALLOWED_KEYS, buildPublicProfile };
