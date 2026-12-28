const fs = require('fs');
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
  writeBatch,
  serverTimestamp,
  arrayUnion,
  arrayRemove,
} = require('firebase/firestore');

const path = require('path');
const RULES_PATH = path.resolve(__dirname, '..', 'firestore.rules');
const { ALLOWED_KEYS, buildPublicProfile } = require(
  './backfill_public_profiles.js'
);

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
      await setDoc(doc(db, 'users', 'bob'), {
        displayName: 'Bob',
        email: 'bob@example.com',
        followers: ['carol'],
        following: [],
      });
      // Seed backfilled public profiles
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
      });
      for (const col of ['resources', 'hobbies', 'feed', 'map_markers']) {
        await setDoc(doc(db, col, 'doc1'), {
          title: `${col} item`,
          createdBy: 'alice',
        });
      }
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

    // --- public_profiles (auth-only discovery, strict allowlist) ---
    await check('public_profiles: anon cannot read single doc', () => assertFails(getDoc(doc(anon, 'public_profiles', 'alice'))));
    await check('public_profiles: anon cannot list collection', () => assertFails(getDocs(collection(anon, 'public_profiles'))));
    await check('public_profiles: bob can read alice public profile (MarkerInfoSheet/chat)', () => assertSucceeds(getDoc(doc(bob, 'public_profiles', 'alice'))));
    await check('public_profiles: bob can list collection (searchUsers)', () => assertSucceeds(getDocs(collection(bob, 'public_profiles'))));
    await check('public_profiles: carol can create own valid public profile', () => assertSucceeds(setDoc(doc(carol, 'public_profiles', 'carol'), {
      userId: 'carol',
      displayName: 'Carol',
      photoUrl: '',
      bio: 'Hello',
      followers: [],
      following: [],
    })));
    await check('public_profiles: deny create with private email injection', () => assertFails(setDoc(doc(carol, 'public_profiles', 'dave'), {
      userId: 'dave',
      displayName: 'Dave',
      photoUrl: '',
      bio: '',
      followers: [],
      following: [],
      email: 'dave@example.com',
    })));
    await check('public_profiles: deny create for self with private phone injection', () => assertFails(setDoc(doc(testEnv.authenticatedContext('eve').firestore(), 'public_profiles', 'eve'), {
      userId: 'eve',
      displayName: 'Eve',
      photoUrl: '',
      bio: '',
      followers: [],
      following: [],
      phone: '+911234567890',
    })));
    await check('public_profiles: deny create with non-empty followers', () => assertFails(setDoc(doc(testEnv.authenticatedContext('frank').firestore(), 'public_profiles', 'frank'), {
      userId: 'frank',
      displayName: 'Frank',
      photoUrl: '',
      bio: '',
      followers: ['alice'],
      following: [],
    })));
    await check('public_profiles: owner can update displayName/bio/photoUrl', () => assertSucceeds(updateDoc(doc(alice, 'public_profiles', 'alice'), {
      displayName: 'Alice M.',
      bio: 'Updated bio',
    })));
    await check('public_profiles: owner cannot inject homeLatitude', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), {
      homeLatitude: 19.1,
    })));
    await check('public_profiles: owner cannot mutate own followers directly', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), {
      followers: ['bob'],
    })));
    await check('public_profiles: owner cannot change userId', () => assertFails(updateDoc(doc(alice, 'public_profiles', 'alice'), {
      userId: 'bob',
    })));
    await check('public_profiles: bob cannot edit alice bio', () => assertFails(updateDoc(doc(bob, 'public_profiles', 'alice'), {
      bio: 'Spoofed',
    })));
    await check('public_profiles: batch follow (bob follows alice)', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayUnion('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayUnion('bob') });
      return assertSucceeds(batch.commit());
    });
    await check('public_profiles: bob cannot add carol to alice followers', () => assertFails(updateDoc(doc(bob, 'public_profiles', 'alice'), {
      followers: arrayUnion('carol'),
    })));
    await check('public_profiles: bob cannot toggle followers + bio together', () => assertFails(updateDoc(doc(bob, 'public_profiles', 'alice'), {
      followers: arrayRemove('bob'),
      bio: 'Tamper',
    })));
    await check('public_profiles: batch unfollow (bob unfollows alice)', async () => {
      const batch = writeBatch(bob);
      batch.update(doc(bob, 'public_profiles', 'bob'), { following: arrayRemove('alice') });
      batch.update(doc(bob, 'public_profiles', 'alice'), { followers: arrayRemove('bob') });
      return assertSucceeds(batch.commit());
    });
    await check('public_profiles: bob cannot delete alice public profile', () => assertFails(deleteDoc(doc(bob, 'public_profiles', 'alice'))));
    await check('public_profiles: existing user alice profile doc remains valid and readable by bob', async () => {
      const snap = await assertSucceeds(getDoc(doc(bob, 'public_profiles', 'alice')));
      assert.strictEqual(snap.data().displayName, 'Alice M.');
      assert.strictEqual('email' in snap.data(), false);
      assert.strictEqual('phone' in snap.data(), false);
    });
    await check('public_profiles: owner can delete own public profile', () => assertSucceeds(deleteDoc(doc(carol, 'public_profiles', 'carol'))));

    // --- user_emissions ---
    await check('emissions: anon cannot read', () => assertFails(getDoc(doc(anon, 'user_emissions', 'em1'))));
    await check('emissions: owner can read', () => assertSucceeds(getDoc(doc(alice, 'user_emissions', 'em1'))));
    await check('emissions: bob cannot read alice emission', () => assertFails(getDoc(doc(bob, 'user_emissions', 'em1'))));
    await check('emissions: bob cannot update alice emission', () => assertFails(updateDoc(doc(bob, 'user_emissions', 'em1'), { totalEmissionGrams: 0 })));
    await check('emissions: bob cannot delete alice emission', () => assertFails(deleteDoc(doc(bob, 'user_emissions', 'em1'))));
    await check('emissions: bob cannot create as alice', () => assertFails(addDoc(collection(bob, 'user_emissions'), { userId: 'alice', totalEmissionGrams: 10 })));
    await check('emissions: alice can create own', () => assertSucceeds(addDoc(collection(alice, 'user_emissions'), { userId: 'alice', totalEmissionGrams: 10 })));

    // --- chats & messages ---
    await check('chats: alice can read own chat', () => assertSucceeds(getDoc(doc(alice, 'chats', 'chat1'))));
    await check('chats: bob can read shared chat', () => assertSucceeds(getDoc(doc(bob, 'chats', 'chat1'))));
    await check('chats: carol cannot read alice-bob chat', () => assertFails(getDoc(doc(carol, 'chats', 'chat1'))));
    await check('chats: carol cannot update alice-bob chat', () => assertFails(updateDoc(doc(carol, 'chats', 'chat1'), { lastMessage: 'x' })));
    await check('chats: carol cannot delete alice-bob chat', () => assertFails(deleteDoc(doc(carol, 'chats', 'chat1'))));
    await check('chats: bob can update lastMessage/lastMessageAt', () => assertSucceeds(updateDoc(doc(bob, 'chats', 'chat1'), { lastMessage: 'hey', lastMessageAt: serverTimestamp() })));
    await check('chats: bob cannot mutate participants', () => assertFails(updateDoc(doc(bob, 'chats', 'chat1'), { participants: ['alice', 'bob', 'carol'] })));
    await check('chats: alice can create valid chat', () => assertSucceeds(setDoc(doc(alice, 'chats', 'chat2'), { createdBy: 'alice', participants: ['alice', 'carol'], lastMessage: '' })));
    await check('chats: carol cannot create chat without self', () => assertFails(setDoc(doc(carol, 'chats', 'chat3'), { createdBy: 'carol', participants: ['alice', 'bob'], lastMessage: '' })));
    await check('messages: bob can read shared messages', () => assertSucceeds(getDoc(doc(bob, 'chats', 'chat1', 'messages', 'm1'))));
    await check('messages: carol cannot read shared messages', () => assertFails(getDoc(doc(carol, 'chats', 'chat1', 'messages', 'm1'))));
    await check('messages: bob can send valid message', () => assertSucceeds(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'bob', text: 'yo', timestamp: serverTimestamp() })));
    await check('messages: bob cannot spoof alice senderId', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'alice', text: 'spoof', timestamp: serverTimestamp() })));
    await check('messages: bob cannot send empty text', () => assertFails(addDoc(collection(bob, 'chats', 'chat1', 'messages'), { senderId: 'bob', text: '', timestamp: serverTimestamp() })));
    await check('messages: carol cannot send to alice-bob chat', () => assertFails(addDoc(collection(carol, 'chats', 'chat1', 'messages'), { senderId: 'carol', text: 'intrude', timestamp: serverTimestamp() })));
    await check('messages: immutable (no update)', () => assertFails(updateDoc(doc(alice, 'chats', 'chat1', 'messages', 'm1'), { text: 'edited' })));
    await check('messages: immutable (no delete)', () => assertFails(deleteDoc(doc(alice, 'chats', 'chat1', 'messages', 'm1'))));
    await check('messages: non-existent chat denies read', () => assertFails(getDoc(doc(alice, 'chats', 'nope', 'messages', 'm1'))));

    // --- events ---
    await check('events: anon can read community events', () => assertSucceeds(getDoc(doc(anon, 'events', 'ev1'))));
    await check('events: bob can join own uid with matching attendees', () => assertSucceeds(updateDoc(doc(bob, 'events', 'ev1'), { joinedBy: ['bob'], attendees: 1 })));
    await check('events: carol cannot join with wrong attendees', () => assertFails(updateDoc(doc(carol, 'events', 'ev1'), { joinedBy: ['bob', 'carol'], attendees: 1 })));
    await check('events: carol cannot edit title', () => assertFails(updateDoc(doc(carol, 'events', 'ev1'), { title: 'Defaced' })));
    await check('events: bob can leave event', () => assertSucceeds(updateDoc(doc(bob, 'events', 'ev1'), { joinedBy: [], attendees: 0 })));
    await check('events: bob cannot delete alice event', () => assertFails(deleteDoc(doc(bob, 'events', 'ev1'))));
    await check('events: owner cannot reassign createdBy', () => assertFails(updateDoc(doc(alice, 'events', 'ev1'), { createdBy: 'bob' })));
    await check('events: owner can edit own event', () => assertSucceeds(updateDoc(doc(alice, 'events', 'ev1'), { title: 'Updated Cleanup' })));
    await check('events: create with non-empty joinedBy denied', () => assertFails(setDoc(doc(bob, 'events', 'ev2'), { title: 'Bad', createdBy: 'bob', joinedBy: ['alice'], attendees: 1 })));
    await check('events: create with valid creator and empty joinedBy allowed', () => assertSucceeds(setDoc(doc(bob, 'events', 'ev3'), { title: 'Good', createdBy: 'bob', joinedBy: [], attendees: 0 })));

    // --- resources, hobbies, feed, map_markers ---
    for (const col of ['resources', 'hobbies', 'feed', 'map_markers']) {
      await check(`${col}: anon can read`, () => assertSucceeds(getDoc(doc(anon, col, 'doc1'))));
      await check(`${col}: anon cannot create`, () => assertFails(setDoc(doc(anon, col, 'doc2'), { createdBy: 'anon' })));
      await check(`${col}: bob cannot spoof createdBy`, () => assertFails(setDoc(doc(bob, col, 'doc2'), { createdBy: 'alice' })));
      await check(`${col}: bob can create own`, () => assertSucceeds(setDoc(doc(bob, col, 'doc2'), { createdBy: 'bob' })));
      await check(`${col}: bob cannot update alice doc`, () => assertFails(updateDoc(doc(bob, col, 'doc1'), { title: 'hack' })));
      await check(`${col}: bob cannot delete alice doc`, () => assertFails(deleteDoc(doc(bob, col, 'doc1'))));
      await check(`${col}: alice can update own doc`, () => assertSucceeds(updateDoc(doc(alice, col, 'doc1'), { title: 'edited' })));
      await check(`${col}: alice cannot reassign createdBy`, () => assertFails(updateDoc(doc(alice, col, 'doc1'), { createdBy: 'bob' })));
      await check(`${col}: alice can delete own doc`, () => assertSucceeds(deleteDoc(doc(alice, col, 'doc1'))));
    }

    await check('map_markers: delete non-existent doc fails cleanly', () => assertFails(deleteDoc(doc(alice, 'map_markers', 'missing'))));
    await check('default deny: unknown collection read', () => assertFails(getDoc(doc(alice, 'unknown_col', 'x'))));
    await check('default deny: unknown collection write', () => assertFails(setDoc(doc(alice, 'unknown_col', 'x'), { a: 1 })));

    console.log(`ALL ${passed} FIRESTORE RULES TESTS PASSED`);
  } finally {
    await testEnv.cleanup();
  }
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
