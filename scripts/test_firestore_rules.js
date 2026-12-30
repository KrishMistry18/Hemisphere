const fs = require('fs');
const path = require('path');
const assert = require('assert');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc,
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  deleteDoc,
  addDoc,
  collection,
  query,
  where,
  orderBy,
  writeBatch,
  Timestamp,
  serverTimestamp,
  arrayUnion,
  arrayRemove,
} = require('firebase/firestore');

const RULES_PATH = path.resolve(__dirname, '..', 'firestore.rules');
const { ALLOWED_KEYS, buildPublicProfile } = require('./backfill_public_profiles.js');

function testBackfillProjection() {
  const projected = buildPublicProfile('alice', {
    displayName: 'Alice Example',
    email: 'alice@private.example',
    phone: '+910000000001',
    emergencyContact: '+910000000002',
    homeLatitude: 19.1,
    homeLongitude: 72.8,
    homeNeighborhoodId: 'n1',
    photoUrl: 'https://example.com/a.png',
    bio: 'Neighbor',
    followers: ['bob', 'bob', 123, ''],
    following: ['carol'],
    extraSecretField: 'should-not-copy',
  });
  assert.deepStrictEqual(Object.keys(projected).sort(), [...ALLOWED_KEYS].sort());
  assert.strictEqual(projected.userId, 'alice');
  assert.strictEqual(projected.displayName, 'Alice Example');
  assert.deepStrictEqual(projected.followers, ['bob']);
  assert.deepStrictEqual(projected.following, ['carol']);
  assert.strictEqual('email' in projected, false);
  assert.strictEqual('phone' in projected, false);
  assert.strictEqual('emergencyContact' in projected, false);
  assert.strictEqual('homeLatitude' in projected, false);
  assert.strictEqual('homeLongitude' in projected, false);
  assert.strictEqual('extraSecretField' in projected, false);

  const fallback = buildPublicProfile('legacy', { displayName: '  ' });
  assert.strictEqual(fallback.displayName, 'User');
  assert.deepStrictEqual(fallback.followers, []);
  assert.deepStrictEqual(fallback.following, []);
  console.log('BACKFILL PROJECTION TESTS PASSED (2/2)');
}

async function run() {
  testBackfillProjection();

  const rules = fs.readFileSync(RULES_PATH, 'utf8');
  const testEnv = await initializeTestEnvironment({
    projectId: 'hemisphere-rules-local-test',
    firestore: {
      rules,
      host: '127.0.0.1',
      port: 8080,
    },
  });

  let passed = 0;
  async function check(name, fn) {
    try {
      await fn();
      passed++;
    } catch (err) {
      console.error(`FAIL: ${name}`);
      throw err;
    }
  }

  try {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'users', 'alice'), {
        displayName: 'Alice',
        email: 'alice@example.com',
        phone: '+910000000001',
        emergencyContact: '+910000000002',
        homeLatitude: 19.1,
        homeLongitude: 72.8,
        followers: [],
        following: [],
      });
      await setDoc(doc(db, 'public_profiles', 'alice'), {
        userId: 'alice',
        displayName: 'Alice',
        photoUrl: '',
        bio: 'Community organizer',
        followers: [],
        following: [],
      });
      await setDoc(doc(db, 'public_profiles', 'bob'), {
        userId: 'bob',
        displayName: 'Bob',
        photoUrl: '',
        bio: '',
        followers: ['carol'],
        following: [],
      });
      await setDoc(doc(db, 'user_emissions', 'em1'), {
        userId: 'alice',
        totalEmissionGrams: 1200,
        vehicleModel: 'Honda Civic',
        timestamp: Timestamp.now(),
      });
      await setDoc(doc(db, 'chats', 'chat1'), {
        createdBy: 'alice',
        participants: ['alice', 'bob'],
        participantNames: { alice: 'Alice', bob: 'Bob' },
        lastMessage: 'hi',
      });
      await setDoc(doc(db, 'chats', 'chat1', 'messages', 'm1'), {
        senderId: 'alice',
        text: 'hello bob',
      });
      await setDoc(doc(db, 'events', 'ev1'), {
        title: 'Cleanup',
        createdBy: 'alice',
        joinedBy: [],
        attendees: 0,
        neighborhoodId: 'n1',
        dateTime: Timestamp.now(),
      });
      for (const col of ['resources', 'hobbies']) {
        await setDoc(doc(db, col, 'doc1'), {
          title: `${col} item`,
          createdBy: 'alice',
          neighborhoodId: 'n1',
          postedAt: Timestamp.now(),
        });
      }
      await setDoc(doc(db, 'feed', 'doc1'), {
        authorName: 'Alice',
        content: 'Neighborhood update',
        createdBy: 'alice',
        neighborhoodId: 'n1',
        timestamp: Timestamp.now(),
      });
      await setDoc(doc(db, 'map_markers', 'doc1'), {
        title: 'Hazard',
        lat: 19.07,
        lng: 72.87,
        reportedBy: 'Alice',
        createdBy: 'alice',
        neighborhoodId: 'n1',
        timestamp: Timestamp.now(),
      });
    });

    const anon = testEnv.unauthenticatedContext().firestore();
    const alice = testEnv.authenticatedContext('alice').firestore();
    const bob = testEnv.authenticatedContext('bob').firestore();
    const carol = testEnv.authenticatedContext('carol').firestore();

    // --- private users (strictly owner-only) ---
    await check('users: anon cannot read', () => assertFails(getDoc(doc(anon, 'users', 'alice'))));
    await check('users: owner can read own', () => assertSucceeds(getDoc(doc(alice, 'users', 'alice'))));
    await check('users: bob cannot read alice PII', () => assertFails(getDoc(doc(bob, 'users', 'alice'))));
    await check('users: owner can update own', () => assertSucceeds(updateDoc(doc(alice, 'users', 'alice'), { bio: 'Hi' })));
    await check('users: bob cannot update alice bio', () => assertFails(updateDoc(doc(bob, 'users', 'alice'), { bio: 'Hacked' })));
    await check('users: bob cannot update alice followers in private users', () => assertFails(updateDoc(doc(bob, 'users', 'alice'), { followers: arrayUnion('bob') })));
    await check('users: bob cannot delete alice', () => assertFails(deleteDoc(doc(bob, 'users', 'alice'))));

    // --- public_profiles (auth-only, strict allowlist, impersonation blocked) ---
    await check('public_profiles: anon cannot read', () => assertFails(getDoc(doc(anon, 'public_profiles', 'alice'))));
    await check('public_profiles: anon cannot list', () => assertFails(getDocs(collection(anon, 'public_profiles'))));
    await check('public_profiles: bob can read alice', () => assertSucceeds(getDoc(doc(bob, 'public_profiles', 'alice'))));
    await check('public_profiles: bob can list (searchUsers)', () => assertSucceeds(getDocs(collection(bob, 'public_profiles'))));
    await check('public_profiles: carol can create own valid profile', () => assertSucceeds(setDoc(doc(carol, 'public_profiles', 'carol'), {
      userId: 'carol', displayName: 'Carol', photoUrl: '', bio: 'Hello', followers: [], following: [],
    })));
    await check('public_profiles: deny impersonation displayName', () => assertFails(setDoc(doc(testEnv.authenticatedContext('imp').firestore(), 'public_profiles', 'imp'), {
      userId: 'imp', displayName: 'System Alert BMC', photoUrl: '', bio: '', followers: [], following: [],
    })));
    await check('public_profiles: deny private phone injection', () => assertFails(setDoc(doc(testEnv.authenticatedContext('eve').firestore(), 'public_profiles', 'eve'), {
      userId: 'eve', displayName: 'Eve', photoUrl: '', bio: '', followers: [], following: [], phone: '+911234567890',
    })));
    await check('public_profiles: owner cannot inject homeLatitude', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), { homeLatitude: 19.1 })));
    await check('public_profiles: owner cannot mutate own followers', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), { followers: ['bob'] })));
    await check('public_profiles: batch follow (bob follows alice)', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayUnion('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayUnion('bob') });
      return assertSucceeds(batch.commit());
    });
    await check('public_profiles: bob cannot add carol to alice followers', () => assertFails(updateDoc(doc(bob, 'public_profiles', 'alice'), { followers: arrayUnion('carol') })));
    await check('public_profiles: batch unfollow', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayRemove('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayRemove('bob') });
      return assertSucceeds(batch.commit());
    });

    // --- user_emissions bounds & isolation ---
    await check('emissions: owner can query own emissions compound', () => assertSucceeds(getDocs(query(
      collection(alice, 'user_emissions'),
      where('userId', '==', 'alice'),
      orderBy('timestamp', 'desc')
    ))));
    await check('emissions: bob cannot read alice emission', () => assertFails(getDoc(doc(bob, 'user_emissions', 'em1'))));
    await check('emissions: deny negative emission value', () => assertFails(addDoc(collection(alice, 'user_emissions'), { userId: 'alice', totalEmissionGrams: -10 })));
    await check('emissions: deny absurd emission value', () => assertFails(addDoc(collection(alice, 'user_emissions'), { userId: 'alice', totalEmissionGrams: 1e12 })));
    await check('emissions: alice can create valid emission', () => assertSucceeds(addDoc(collection(alice, 'user_emissions'), { userId: 'alice', totalEmissionGrams: 2500, vehicleModel: 'Civic', fuelType: 'petrol' })));

    // --- chats & messages (atomic batch + size limits) ---
    await check('chats: carol cannot read alice-bob chat', () => assertFails(getDoc(doc(carol, 'chats', 'chat1'))));
    await check('chats: atomic sendMessage batch succeeds for bob', async () => {
      const batch = writeBatch(bob);
      batch.set(doc(collection(bob, 'chats', 'chat1', 'messages')), { senderId: 'bob', text: 'hello', timestamp: serverTimestamp() });
      batch.update(doc(bob, 'chats', 'chat1'), { lastMessage: 'hello', lastMessageAt: serverTimestamp() });
      return assertSucceeds(batch.commit());
    });
    await check('messages: reject oversized text (>2000 chars)', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'bob', text: 'a'.repeat(2001) })));
    await check('messages: spoofed senderId rejected', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'alice', text: 'fake' })));
    await check('messages: immutable (update/delete denied)', () => assertFails(deleteDoc(doc(alice, 'chats', 'chat1', 'messages', 'm1'))));

    // --- feed impersonation & map_markers coordinate bounds ---
    await check('feed: deny System Alert impersonation', () => assertFails(setDoc(doc(bob, 'feed', 'imp1'), { authorName: 'System Alert', content: 'Fake emergency', createdBy: 'bob' })));
    await check('feed: deny Police impersonation', () => assertFails(setDoc(doc(bob, 'feed', 'imp2'), { authorName: 'Traffic Police', content: 'Road closed', createdBy: 'bob' })));
    await check('feed: deny Municipal BMC impersonation', () => assertFails(setDoc(doc(bob, 'feed', 'imp3'), { authorName: 'BMC Desk', content: 'Notice', createdBy: 'bob' })));
    await check('feed: allow normal user post', () => assertSucceeds(setDoc(doc(bob, 'feed', 'ok1'), { authorName: 'Bob Patel', content: 'Waterlogging near gate', createdBy: 'bob' })));
    await check('feed: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'feed'), where('neighborhoodId', '==', 'n1'), orderBy('timestamp', 'desc')))));

    await check('map_markers: deny out-of-range latitude', () => assertFails(setDoc(doc(bob, 'map_markers', 'bad1'), { title: 'Bad', lat: 99, lng: 72.8, reportedBy: 'Bob', createdBy: 'bob' })));
    await check('map_markers: deny out-of-range longitude', () => assertFails(setDoc(doc(bob, 'map_markers', 'bad2'), { title: 'Bad', lat: 19, lng: -200, reportedBy: 'Bob', createdBy: 'bob' })));
    await check('map_markers: deny authority impersonation', () => assertFails(setDoc(doc(bob, 'map_markers', 'bad3'), { title: 'Alert', lat: 19.07, lng: 72.87, reportedBy: 'Hospital Dispatch', createdBy: 'bob' })));
    await check('map_markers: allow valid marker', () => assertSucceeds(setDoc(doc(bob, 'map_markers', 'ok1'), { title: 'Pothole', lat: 19.07, lng: 72.87, reportedBy: 'Bob', createdBy: 'bob' })));
    await check('map_markers: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'map_markers'), where('neighborhoodId', '==', 'n1'), orderBy('timestamp', 'desc')))));

    // --- events, resources, hobbies ---
    await check('events: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'events'), where('neighborhoodId', '==', 'n1'), orderBy('dateTime', 'asc')))));
    await check('events: join/leave allowed for non-creator', () => assertSucceeds(updateDoc(doc(bob, 'events', 'ev1'), { joinedBy: ['bob'], attendees: 1 })));
    await check('events: deny invalid coordinates', () => assertFails(setDoc(doc(bob, 'events', 'evbad'), { title: 'X', createdBy: 'bob', joinedBy: [], latitude: 120, longitude: 72 })));
    await check('resources: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'resources'), where('neighborhoodId', '==', 'n1'), orderBy('postedAt', 'desc')))));
    await check('hobbies: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'hobbies'), where('neighborhoodId', '==', 'n1'), orderBy('postedAt', 'desc')))));
    await check('default deny: unknown collection', () => assertFails(getDoc(doc(alice, 'secret_col', 'x'))));

    console.log(`ALL ${passed} FIRESTORE RULES TESTS PASSED`);
  } finally {
    await testEnv.cleanup();
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
