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

  const baseTs = Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'));
  const otherTs = Timestamp.fromDate(new Date('2026-12-02T10:00:00Z'));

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
        timestamp: baseTs,
        totalEmissionGrams: 1200,
        vehicleModel: 'Honda Civic',
        vehicleYear: '2020',
        daysUsed: 5,
        hoursPerDay: 1,
        distanceKm: 15,
        fuelType: 'petrol',
        method: 'Deterministic Tailpipe Emission-Factor Estimate',
      });
      await setDoc(doc(db, 'chats', 'chat1'), {
        createdBy: 'alice',
        participants: ['alice', 'bob'],
        participantNames: { alice: 'Alice', bob: 'Bob' },
        lastMessage: 'hi',
        lastMessageAt: baseTs,
      });
      await setDoc(doc(db, 'chats', 'chat1', 'messages', 'm1'), {
        senderId: 'alice',
        senderName: 'Alice',
        text: 'hello bob',
        timestamp: baseTs,
      });
      await setDoc(doc(db, 'events', 'ev1'), {
        title: 'Cleanup',
        description: 'Beach cleanup',
        organizer: 'Alice',
        dateTime: baseTs,
        location: 'Gate 2',
        category: 'Environment',
        attendees: 0,
        maxAttendees: 20,
        neighborhoodId: 'n1',
        latitude: 19.07,
        longitude: 72.87,
        createdBy: 'alice',
        joinedBy: [],
      });
      for (const col of ['resources', 'hobbies']) {
        await setDoc(doc(db, col, 'doc1'), {
          title: `${col} item`,
          description: 'Good condition',
          ownerName: 'Alice',
          ownerAvatar: 'A',
          category: col === 'hobbies' ? 'hobbies' : 'tools',
          isAvailable: true,
          postedAt: baseTs,
          neighborhoodId: 'n1',
          latitude: 19.07,
          longitude: 72.87,
          createdBy: 'alice',
        });
      }
      await setDoc(doc(db, 'feed', 'doc1'), {
        authorName: 'Alice',
        authorAvatar: 'A',
        content: 'Neighborhood update',
        type: 'update',
        timestamp: baseTs,
        likes: 0,
        comments: 0,
        location: '19.07, 72.87',
        neighborhoodId: 'n1',
        createdBy: 'alice',
      });
      await setDoc(doc(db, 'map_markers', 'doc1'), {
        title: 'Hazard',
        description: 'Pothole',
        lat: 19.07,
        lng: 72.87,
        type: 'roadConstruction',
        timestamp: baseTs,
        reportedBy: 'Alice',
        neighborhoodId: 'n1',
        createdBy: 'alice',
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
    await check('users: bob cannot update alice', () => assertFails(updateDoc(doc(bob, 'users', 'alice'), { followers: arrayUnion('bob') })));
    await check('users: bob cannot delete alice', () => assertFails(deleteDoc(doc(bob, 'users', 'alice'))));

    // --- public_profiles ---
    await check('public_profiles: anon cannot read', () => assertFails(getDoc(doc(anon, 'public_profiles', 'alice'))));
    await check('public_profiles: bob can read & list', () => assertSucceeds(getDocs(collection(bob, 'public_profiles'))));
    await check('public_profiles: deny create with private email', () => assertFails(setDoc(doc(carol, 'public_profiles', 'carol'), {
      userId: 'carol', displayName: 'Carol', photoUrl: '', bio: '', followers: [], following: [], email: 'c@x.com',
    })));
    await check('public_profiles: deny impersonation displayName', () => assertFails(setDoc(doc(carol, 'public_profiles', 'carol'), {
      userId: 'carol', displayName: 'System Alert', photoUrl: '', bio: '', followers: [], following: [],
    })));
    await check('public_profiles: owner cannot inject phone on update', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), { phone: '+911111' })));
    await check('public_profiles: owner cannot impersonate on update', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), { displayName: 'Police Desk' })));
    await check('public_profiles: owner cannot mutate own followers', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), { followers: ['bob'] })));
    await check('public_profiles: batch follow succeeds', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayUnion('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayUnion('bob') });
      return assertSucceeds(batch.commit());
    });
    await check('public_profiles: bob cannot add carol to alice followers', () => assertFails(updateDoc(doc(bob, 'public_profiles', 'alice'), { followers: arrayUnion('carol') })));
    await check('public_profiles: batch unfollow succeeds', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayRemove('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayRemove('bob') });
      return assertSucceeds(batch.commit());
    });

    // --- user_emissions (create AND update full validation) ---
    await check('emissions: owner compound query allowed', () => assertSucceeds(getDocs(query(collection(alice, 'user_emissions'), where('userId', '==', 'alice'), orderBy('timestamp', 'desc')))));
    await check('emissions: bob cannot read alice', () => assertFails(getDoc(doc(bob, 'user_emissions', 'em1'))));
    await check('emissions: create valid allowed', () => assertSucceeds(addDoc(collection(alice, 'user_emissions'), {
      userId: 'alice', timestamp: serverTimestamp(), totalEmissionGrams: 2500, vehicleModel: 'Civic', fuelType: 'petrol', distanceKm: 15,
    })));
    await check('emissions: create rejects malformed timestamp', () => assertFails(addDoc(collection(alice, 'user_emissions'), {
      userId: 'alice', timestamp: 'not-a-timestamp', totalEmissionGrams: 100,
    })));
    await check('emissions: create rejects unexpected private field', () => assertFails(addDoc(collection(alice, 'user_emissions'), {
      userId: 'alice', timestamp: serverTimestamp(), totalEmissionGrams: 100, email: 'leak@x.com',
    })));
    await check('emissions: update valid allowed', () => assertSucceeds(updateDoc(doc(alice, 'user_emissions', 'em1'), { vehicleModel: 'Honda Civic 2020' })));
    await check('emissions: update rejects negative emissions', () => assertFails(updateDoc(doc(alice, 'user_emissions', 'em1'), { totalEmissionGrams: -5 })));
    await check('emissions: update rejects unexpected field', () => assertFails(updateDoc(doc(alice, 'user_emissions', 'em1'), { hacked: true })));
    await check('emissions: update rejects timestamp mutation', () => assertFails(updateDoc(doc(alice, 'user_emissions', 'em1'), { timestamp: otherTs })));
    await check('emissions: update rejects userId change', () => assertFails(updateDoc(doc(alice, 'user_emissions', 'em1'), { userId: 'bob' })));
    await check('emissions: update rejects invalid distanceKm', () => assertFails(updateDoc(doc(alice, 'user_emissions', 'em1'), { distanceKm: -10 })));

    // --- chats & messages ---
    await check('chats: carol cannot read', () => assertFails(getDoc(doc(carol, 'chats', 'chat1'))));
    await check('chats: atomic sendMessage batch succeeds', async () => {
      const batch = writeBatch(bob);
      batch.set(doc(collection(bob, 'chats', 'chat1', 'messages')), { senderId: 'bob', senderName: 'Bob', text: 'hello', timestamp: serverTimestamp() });
      batch.update(doc(bob, 'chats', 'chat1'), { lastMessage: 'hello', lastMessageAt: serverTimestamp() });
      return assertSucceeds(batch.commit());
    });
    await check('chats: update rejects malformed lastMessageAt', () => assertFails(updateDoc(doc(bob, 'chats', 'chat1'), { lastMessage: 'hi', lastMessageAt: 'bad-ts' })));
    await check('messages: reject missing timestamp', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'bob', text: 'hello' })));
    await check('messages: reject oversized text', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'bob', text: 'a'.repeat(2001), timestamp: serverTimestamp() })));
    await check('messages: immutable (delete denied)', () => assertFails(deleteDoc(doc(alice, 'chats', 'chat1', 'messages', 'm1'))));

    // --- events (create, owner update, RSVP update) ---
    await check('events: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'events'), where('neighborhoodId', '==', 'n1'), orderBy('dateTime', 'asc')))));
    await check('events: owner valid update allowed', () => assertSucceeds(updateDoc(doc(alice, 'events', 'ev1'), { title: 'Updated Cleanup' })));
    await check('events: owner update rejects unexpected private field', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { email: 'alice@x.com' })));
    await check('events: owner update rejects malformed dateTime', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { dateTime: '2026-12-01' })));
    await check('events: owner update rejects out-of-range latitude', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { latitude: 95, longitude: 72.87 })));
    await check('events: owner update rejects single missing coord pair', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { latitude: 19.07, longitude: null })));
    await check('events: owner update rejects impersonation organizer', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { organizer: 'Municipal BMC' })));
    await check('events: owner update rejects ownership change', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { createdBy: 'bob' })));
    await check('events: owner cannot overwrite joinedBy directly', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { joinedBy: ['bob'] })));
    await check('events: non-owner RSVP join allowed', () => assertSucceeds(updateDoc(doc(bob, 'events', 'ev1'), { joinedBy: ['bob'], attendees: 1 })));
    await check('events: RSVP rejects mismatched attendees', () => assertFails(updateDoc(doc(carol, 'events', 'ev1'), { joinedBy: ['bob', 'carol'], attendees: 1 })));
    await check('events: non-owner RSVP leave allowed', () => assertSucceeds(updateDoc(doc(bob, 'events', 'ev1'), { joinedBy: [], attendees: 0 })));
    await check('events: create rejects malformed dateTime', () => assertFails(setDoc(doc(bob, 'events', 'ev_bad'), { title: 'Bad', dateTime: 'nope', createdBy: 'bob', joinedBy: [] })));

    // --- resources & hobbies (create AND update full validation) ---
    for (const col of ['resources', 'hobbies']) {
      await check(`${col}: compound query allowed`, () => assertSucceeds(getDocs(query(collection(anon, col), where('neighborhoodId', '==', 'n1'), orderBy('postedAt', 'desc')))));
      await check(`${col}: owner availability toggle allowed`, () => assertSucceeds(updateDoc(doc(alice, col, 'doc1'), { isAvailable: false })));
      await check(`${col}: owner update rejects unexpected private field`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { phone: '+91000' })));
      await check(`${col}: owner update rejects malformed postedAt`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { postedAt: 'yesterday' })));
      await check(`${col}: owner update rejects postedAt mutation`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { postedAt: otherTs })));
      await check(`${col}: owner update rejects impersonation ownerName`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { ownerName: 'Police Officer' })));
      await check(`${col}: owner update rejects invalid coords`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { latitude: 19, longitude: 200 })));
      await check(`${col}: owner update rejects non-bool isAvailable`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { isAvailable: 'yes' })));
      await check(`${col}: owner update rejects createdBy change`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { createdBy: 'bob' })));
      await check(`${col}: bob cannot update alice ${col}`, () => assertFails(updateDoc(doc(bob, col, 'doc1'), { isAvailable: false })));
    }

    // --- feed (create AND update full validation) ---
    await check('feed: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'feed'), where('neighborhoodId', '==', 'n1'), orderBy('timestamp', 'desc')))));
    await check('feed: owner valid update allowed', () => assertSucceeds(updateDoc(doc(alice, 'feed', 'doc1'), { content: 'Updated content' })));
    await check('feed: create rejects System Alert impersonation', () => assertFails(setDoc(doc(bob, 'feed', 'imp1'), { authorName: 'System Alert', content: 'Fake', type: 'alert', timestamp: serverTimestamp(), createdBy: 'bob' })));
    await check('feed: create rejects invalid PostType', () => assertFails(setDoc(doc(bob, 'feed', 'badtype'), { authorName: 'Bob', content: 'Hi', type: 'official', timestamp: serverTimestamp(), createdBy: 'bob' })));
    await check('feed: update rejects impersonation authorName', () => assertFails(updateDoc(doc(alice, 'feed', 'doc1'), { authorName: 'Hospital Dispatch' })));
    await check('feed: update rejects unexpected private field', () => assertFails(updateDoc(doc(alice, 'feed', 'doc1'), { emergencyContact: '100' })));
    await check('feed: update rejects timestamp mutation', () => assertFails(updateDoc(doc(alice, 'feed', 'doc1'), { timestamp: otherTs })));
    await check('feed: update rejects createdBy change', () => assertFails(updateDoc(doc(alice, 'feed', 'doc1'), { createdBy: 'bob' })));
    await check('feed: update rejects negative likes', () => assertFails(updateDoc(doc(alice, 'feed', 'doc1'), { likes: -1 })));
    await check('feed: bob cannot update alice post', () => assertFails(updateDoc(doc(bob, 'feed', 'doc1'), { content: 'Hijack' })));

    // --- map_markers (create AND update full validation) ---
    await check('map_markers: compound query allowed', () => assertSucceeds(getDocs(query(collection(anon, 'map_markers'), where('neighborhoodId', '==', 'n1'), orderBy('timestamp', 'desc')))));
    await check('map_markers: owner valid update allowed', () => assertSucceeds(updateDoc(doc(alice, 'map_markers', 'doc1'), { description: 'Updated pothole note' })));
    await check('map_markers: create rejects bad coords', () => assertFails(setDoc(doc(bob, 'map_markers', 'b1'), { title: 'X', lat: 91, lng: 72, type: 'accident', timestamp: serverTimestamp(), createdBy: 'bob' })));
    await check('map_markers: create rejects bad type', () => assertFails(setDoc(doc(bob, 'map_markers', 'b2'), { title: 'X', lat: 19, lng: 72, type: 'official', timestamp: serverTimestamp(), createdBy: 'bob' })));
    await check('map_markers: update rejects unexpected private field', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { homeLatitude: 19.1 })));
    await check('map_markers: update rejects invalid coords', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { lat: -100, lng: 72.87 })));
    await check('map_markers: update rejects malformed timestamp', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { timestamp: 12345 })));
    await check('map_markers: update rejects timestamp mutation', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { timestamp: otherTs })));
    await check('map_markers: update rejects impersonation reportedBy', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { reportedBy: 'Ambulance Unit' })));
    await check('map_markers: update rejects createdBy change', () => assertFails(updateDoc(doc(alice, 'map_markers', 'doc1'), { createdBy: 'bob' })));
    await check('map_markers: bob cannot update alice marker', () => assertFails(updateDoc(doc(bob, 'map_markers', 'doc1'), { title: 'Hijack' })));

    // --- default deny ---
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
