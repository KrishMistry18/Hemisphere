/**
 * Reusable Firebase Client-SDK Production Smoke Test for Hemisphere.
 *
 * Uses ONLY the Firebase Client SDK (never firebase-admin) so real deployed
 * Firestore security rules and composite indexes are exercised end-to-end.
 *
 * Credentials are read strictly from process environment variables:
 *   TEST_USER_A_EMAIL, TEST_USER_A_PASSWORD
 *   TEST_USER_B_EMAIL, TEST_USER_B_PASSWORD
 *
 * Credentials, auth tokens, UIDs, and existing user data are NEVER printed,
 * logged, or written to disk.
 *
 * Run via: scripts/run_prod_smoke_test.ps1
 */

const fs = require('fs');
const path = require('path');
const { initializeApp, deleteApp } = require('firebase/app');
const {
  getAuth,
  signInWithEmailAndPassword,
  signOut,
} = require('firebase/auth');
const {
  getFirestore,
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
  limit,
  writeBatch,
  Timestamp,
  serverTimestamp,
  arrayUnion,
  arrayRemove,
} = require('firebase/firestore');

const TARGET_PROJECT_ID = 'neighbourhood-hub-bbb75';

function loadPublicWebConfig() {
  const optsPath = path.resolve(__dirname, '..', 'lib', 'firebase_options.dart');
  const src = fs.readFileSync(optsPath, 'utf8');
  const blockMatch = src.match(/static const FirebaseOptions web = FirebaseOptions\(([\s\S]*?)\);/);
  if (!blockMatch) {
    throw new Error('Could not parse public web FirebaseOptions from lib/firebase_options.dart');
  }
  const block = blockMatch[1];
  const pick = (key) => {
    const m = block.match(new RegExp(`${key}:\\s*'([^']+)'`));
    return m ? m[1] : undefined;
  };
  const cfg = {
    apiKey: pick('apiKey'),
    appId: pick('appId'),
    messagingSenderId: pick('messagingSenderId'),
    projectId: pick('projectId'),
    authDomain: pick('authDomain'),
    storageBucket: pick('storageBucket'),
  };
  if (cfg.projectId !== TARGET_PROJECT_ID) {
    throw new Error(`Unexpected projectId in firebase_options.dart: ${cfg.projectId}`);
  }
  return cfg;
}

function isPermDenied(err) {
  const code = (err && (err.code || '')) + '';
  const msg = (err && (err.message || '')) + '';
  return code === 'permission-denied' || /PERMISSION_DENIED|Missing or insufficient permissions/i.test(msg);
}

async function run() {
  const emailA = process.env.TEST_USER_A_EMAIL;
  const passA = process.env.TEST_USER_A_PASSWORD;
  const emailB = process.env.TEST_USER_B_EMAIL;
  const passB = process.env.TEST_USER_B_PASSWORD;

  if (!emailA || !passA || !emailB || !passB) {
    console.error('Missing required TEST_USER_A/B environment variables. Use scripts/run_prod_smoke_test.ps1.');
    process.exit(1);
  }
  if (emailA.trim().toLowerCase() === emailB.trim().toLowerCase()) {
    console.error('Test Account A and Test Account B must be two distinct accounts.');
    process.exit(1);
  }

  const webConfig = loadPublicWebConfig();
  const runTag = `[SMOKE-TEST-${Date.now()}]`;
  const appAnon = initializeApp(webConfig, 'smoke-anon');
  const appA = initializeApp(webConfig, 'smoke-a');
  const appB = initializeApp(webConfig, 'smoke-b');

  const authA = getAuth(appA);
  const authB = getAuth(appB);
  const dbAnon = getFirestore(appAnon);
  const dbA = getFirestore(appA);
  const dbB = getFirestore(appB);

  const results = [];
  const fixtures = {
    eventId: null,
    resourceId: null,
    emissionId: null,
    chatId: null,
    messageIds: [],
    created: [],
    deleted: [],
    remainingManualCleanup: [],
  };

  let passed = 0;
  let failed = 0;
  let skipped = 0;

  async function expectAllow(name, fn) {
    try {
      await fn();
      passed++;
      results.push({ name, status: 'PASS' });
    } catch (err) {
      failed++;
      results.push({ name, status: 'FAIL', reason: err.code || err.message || 'error' });
    }
  }

  async function expectDeny(name, fn) {
    try {
      await fn();
      failed++;
      results.push({ name, status: 'FAIL', reason: 'unexpectedly-allowed' });
    } catch (err) {
      if (isPermDenied(err)) {
        passed++;
        results.push({ name, status: 'PASS' });
      } else {
        failed++;
        results.push({ name, status: 'FAIL', reason: `wrong-error:${err.code || err.message}` });
      }
    }
  }

  function recordSkipped(name, reason) {
    skipped++;
    results.push({ name, status: 'SKIPPED', reason });
  }

  let uidA = null;
  let uidB = null;
  let origBioA = null;
  let pubAExisted = false;
  let pubBExisted = false;
  let createdPubA = false;
  let createdPubB = false;

  try {
    // 1. Sign-in both dedicated test accounts
    await expectAllow('auth: sign-in account A', async () => {
      const cred = await signInWithEmailAndPassword(authA, emailA, passA);
      uidA = cred.user.uid;
    });
    await expectAllow('auth: sign-in account B', async () => {
      const cred = await signInWithEmailAndPassword(authB, emailB, passB);
      uidB = cred.user.uid;
    });

    if (!uidA || !uidB || uidA === uidB) {
      throw new Error('Both distinct test accounts must sign in to continue.');
    }

    // Ensure minimal own private/public profile docs exist for test accounts
    const privARef = doc(dbA, 'users', uidA);
    const privBRef = doc(dbB, 'users', uidB);
    const pubARef = doc(dbA, 'public_profiles', uidA);
    const pubBRef = doc(dbB, 'public_profiles', uidB);

    const privASnap = await getDoc(privARef);
    if (!privASnap.exists()) {
      await setDoc(privARef, {
        displayName: 'Smoke Test A',
        email: '',
        phone: '',
        photoUrl: '',
        bio: '',
        joinedAt: serverTimestamp(),
        followers: [],
        following: [],
      });
    } else {
      origBioA = privASnap.data().bio ?? '';
    }
    const privBSnap = await getDoc(privBRef);
    if (!privBSnap.exists()) {
      await setDoc(privBRef, {
        displayName: 'Smoke Test B',
        email: '',
        phone: '',
        photoUrl: '',
        bio: '',
        joinedAt: serverTimestamp(),
        followers: [],
        following: [],
      });
    }

    const pubASnap = await getDoc(pubARef);
    pubAExisted = pubASnap.exists();
    if (!pubAExisted) {
      await setDoc(pubARef, {
        userId: uidA,
        displayName: 'Smoke Test A',
        photoUrl: '',
        bio: '',
        followers: [],
        following: [],
      });
      createdPubA = true;
    }
    const pubBSnap = await getDoc(pubBRef);
    pubBExisted = pubBSnap.exists();
    if (!pubBExisted) {
      await setDoc(pubBRef, {
        userId: uidB,
        displayName: 'Smoke Test B',
        photoUrl: '',
        bio: '',
        followers: [],
        following: [],
      });
      createdPubB = true;
    }

    // 2. Own private profile read & permitted update (restored right after)
    await expectAllow('users: A can read own private profile', () => getDoc(privARef));
    await expectAllow('users: A can update own bio', () => updateDoc(privARef, { bio: `${runTag} bio` }));
    await updateDoc(privARef, { bio: origBioA ?? '' });

    // 3. Cross-account private profile read/write/delete rejection
    await expectDeny('users: A cannot read B private profile', () => getDoc(doc(dbA, 'users', uidB)));
    await expectDeny('users: B cannot read A private profile', () => getDoc(doc(dbB, 'users', uidA)));
    await expectDeny('users: A cannot update B private profile', () => updateDoc(doc(dbA, 'users', uidB), { bio: 'tamper' }));
    await expectDeny('users: B cannot delete A private profile', () => deleteDoc(doc(dbB, 'users', uidA)));

    // 4. Public profile discovery & follow/unfollow
    await expectAllow('public_profiles: A can list public profiles', () => getDocs(query(collection(dbA, 'public_profiles'), limit(5))));
    await expectAllow('public_profiles: A can read B public profile', () => getDoc(doc(dbA, 'public_profiles', uidB)));
    await expectAllow('public_profiles: atomic follow (A follows B)', async () => {
      const batch = writeBatch(dbA);
      batch.update(doc(dbA, 'public_profiles', uidA), { following: arrayUnion(uidB) });
      batch.update(doc(dbA, 'public_profiles', uidB), { followers: arrayUnion(uidA) });
      await batch.commit();
    });
    await expectAllow('public_profiles: atomic unfollow (A unfollows B)', async () => {
      const batch = writeBatch(dbA);
      batch.update(doc(dbA, 'public_profiles', uidA), { following: arrayRemove(uidB) });
      batch.update(doc(dbA, 'public_profiles', uidB), { followers: arrayRemove(uidA) });
      await batch.commit();
    });

    // 5. Public profile private-field injection & impersonation rejection
    await expectDeny('public_profiles: reject email injection on update', () => updateDoc(pubARef, { email: 'leak@example.com' }));
    await expectDeny('public_profiles: reject phone injection on update', () => updateDoc(pubARef, { phone: '+910000000000' }));
    await expectDeny('public_profiles: reject homeLatitude injection', () => updateDoc(pubARef, { homeLatitude: 19.0 }));
    await expectDeny('public_profiles: reject impersonation displayName', () => updateDoc(pubARef, { displayName: 'System Alert Desk' }));
    await expectDeny('public_profiles: reject owner self-tampering followers', () => updateDoc(pubARef, { followers: [uidB] }));
    await expectDeny('public_profiles: B cannot edit A bio', () => updateDoc(doc(dbB, 'public_profiles', uidA), { bio: 'spoof' }));

    // 6. Events: create, valid update, invalid updates, cross-account RSVP join/leave
    const eventTs = Timestamp.fromDate(new Date(Date.now() + 86400 * 1000));
    const altTs = Timestamp.fromDate(new Date(Date.now() + 172800 * 1000));
    await expectAllow('events: A creates [SMOKE-TEST] event', async () => {
      const ref = await addDoc(collection(dbA, 'events'), {
        title: `${runTag} Event`,
        description: 'Automated smoke-test fixture (auto-deleted).',
        organizer: 'Smoke Test A',
        dateTime: eventTs,
        location: 'Test Area',
        category: 'Test',
        attendees: 0,
        maxAttendees: 10,
        neighborhoodId: 'smoke-test-nbhd',
        latitude: 19.076,
        longitude: 72.8777,
        createdBy: uidA,
        joinedBy: [],
      });
      fixtures.eventId = ref.id;
      fixtures.created.push(`events/${ref.id}`);
    });
    if (fixtures.eventId) {
      const evRefA = doc(dbA, 'events', fixtures.eventId);
      const evRefB = doc(dbB, 'events', fixtures.eventId);
      await expectAllow('events: A updates own event title', () => updateDoc(evRefA, { title: `${runTag} Event Updated` }));
      await expectDeny('events: reject unexpected private field on update', () => updateDoc(evRefA, { email: 'leak@example.com' }));
      await expectDeny('events: reject malformed dateTime on update', () => updateDoc(evRefA, { dateTime: 'not-a-timestamp' }));
      await expectDeny('events: reject invalid latitude on update', () => updateDoc(evRefA, { latitude: 95, longitude: 72.8 }));
      await expectDeny('events: reject single null coordinate pair', () => updateDoc(evRefA, { latitude: 19.07, longitude: null }));
      await expectDeny('events: reject impersonation organizer', () => updateDoc(evRefA, { organizer: 'Municipal BMC' }));
      await expectDeny('events: reject createdBy mutation', () => updateDoc(evRefA, { createdBy: uidB }));
      await expectDeny('events: reject owner direct joinedBy overwrite', () => updateDoc(evRefA, { joinedBy: [uidB] }));
      await expectAllow('events: B RSVP join allowed', () => updateDoc(evRefB, { joinedBy: [uidB], attendees: 1 }));
      await expectDeny('events: B RSVP mismatched attendees rejected', () => updateDoc(evRefB, { joinedBy: [], attendees: 5 }));
      await expectAllow('events: B RSVP leave allowed', () => updateDoc(evRefB, { joinedBy: [], attendees: 0 }));
      await expectDeny('events: B cannot delete A event', () => deleteDoc(evRefB));
    }

    // 7. Resources: create, availability toggle, invalid updates, cross-account denial
    await expectAllow('resources: A creates [SMOKE-TEST] resource', async () => {
      const ref = await addDoc(collection(dbA, 'resources'), {
        title: `${runTag} Resource`,
        description: 'Automated smoke-test fixture (auto-deleted).',
        ownerName: 'Smoke Test A',
        ownerAvatar: 'S',
        category: 'tools',
        isAvailable: true,
        postedAt: eventTs,
        neighborhoodId: 'smoke-test-nbhd',
        latitude: 19.076,
        longitude: 72.8777,
        createdBy: uidA,
      });
      fixtures.resourceId = ref.id;
      fixtures.created.push(`resources/${ref.id}`);
    });
    if (fixtures.resourceId) {
      const rRefA = doc(dbA, 'resources', fixtures.resourceId);
      const rRefB = doc(dbB, 'resources', fixtures.resourceId);
      await expectAllow('resources: A toggles isAvailable false', () => updateDoc(rRefA, { isAvailable: false }));
      await expectAllow('resources: A toggles isAvailable true', () => updateDoc(rRefA, { isAvailable: true }));
      await expectDeny('resources: reject private phone injection on update', () => updateDoc(rRefA, { phone: '+910000' }));
      await expectDeny('resources: reject postedAt mutation', () => updateDoc(rRefA, { postedAt: altTs }));
      await expectDeny('resources: reject non-bool isAvailable', () => updateDoc(rRefA, { isAvailable: 'no' }));
      await expectDeny('resources: reject impersonation ownerName', () => updateDoc(rRefA, { ownerName: 'Police Unit' }));
      await expectDeny('resources: reject createdBy mutation', () => updateDoc(rRefA, { createdBy: uidB }));
      await expectDeny('resources: B cannot update A resource', () => updateDoc(rRefB, { isAvailable: false }));
    }

    // 8. Participant chat messaging & immutability
    await expectAllow('chats: A creates [SMOKE-TEST] chat with B', async () => {
      const ref = await addDoc(collection(dbA, 'chats'), {
        createdBy: uidA,
        participants: [uidA, uidB],
        participantNames: { [uidA]: 'Smoke Test A', [uidB]: 'Smoke Test B' },
        relatedListingId: null,
        createdAt: serverTimestamp(),
        lastMessage: '',
        lastMessageAt: serverTimestamp(),
      });
      fixtures.chatId = ref.id;
      fixtures.created.push(`chats/${ref.id}`);
    });
    if (fixtures.chatId) {
      const chatRefA = doc(dbA, 'chats', fixtures.chatId);
      const chatRefB = doc(dbB, 'chats', fixtures.chatId);
      const msgRef = doc(collection(dbA, 'chats', fixtures.chatId, 'messages'));
      await expectAllow('chats: A sends message via atomic batch', async () => {
        const batch = writeBatch(dbA);
        batch.set(msgRef, {
          senderId: uidA,
          senderName: 'Smoke Test A',
          text: `${runTag} hello`,
          timestamp: serverTimestamp(),
        });
        batch.update(chatRefA, {
          lastMessage: `${runTag} hello`,
          lastMessageAt: serverTimestamp(),
        });
        await batch.commit();
        fixtures.messageIds.push(msgRef.id);
      });
      await expectAllow('chats: B reads shared chat message', () => getDoc(doc(dbB, 'chats', fixtures.chatId, 'messages', msgRef.id)));
      await expectDeny('chats: unauthenticated cannot read chat', () => getDoc(doc(dbAnon, 'chats', fixtures.chatId)));
      await expectDeny('chats: reject missing message timestamp', () => addDoc(collection(dbA, 'chats', fixtures.chatId, 'messages'), { senderId: uidA, text: 'no-ts' }));
      await expectDeny('chats: reject spoofed senderId', () => addDoc(collection(dbA, 'chats', fixtures.chatId, 'messages'), { senderId: uidB, text: 'spoof', timestamp: serverTimestamp() }));
      await expectDeny('chats: reject message delete (immutable)', () => deleteDoc(msgRef));
      await expectDeny('chats: reject participants mutation', () => updateDoc(chatRefB, { participants: [uidA] }));
      recordSkipped('chats: 3rd authenticated non-participant read denial', 'Requires a 3rd dedicated test account (verified by emulator suite 88/88).');
    }

    // 9. Emissions logging & cross-account access rejection
    await expectAllow('emissions: A creates [SMOKE-TEST] emission log', async () => {
      const ref = await addDoc(collection(dbA, 'user_emissions'), {
        userId: uidA,
        timestamp: serverTimestamp(),
        totalEmissionGrams: 2390,
        vehicleModel: `${runTag} Compact`,
        vehicleYear: '2020',
        daysUsed: 1,
        hoursPerDay: 0.5,
        distanceKm: 15,
        fuelType: 'petrol',
        method: 'Deterministic Tailpipe Emission-Factor Estimate',
      });
      fixtures.emissionId = ref.id;
      fixtures.created.push(`user_emissions/${ref.id}`);
    });
    if (fixtures.emissionId) {
      const emRefA = doc(dbA, 'user_emissions', fixtures.emissionId);
      const emRefB = doc(dbB, 'user_emissions', fixtures.emissionId);
      await expectAllow('emissions: A reads own log', () => getDoc(emRefA));
      await expectAllow('emissions: A updates own vehicleModel', () => updateDoc(emRefA, { vehicleModel: `${runTag} Updated` }));
      await expectDeny('emissions: B cannot read A log', () => getDoc(emRefB));
      await expectDeny('emissions: B cannot update A log', () => updateDoc(emRefB, { totalEmissionGrams: 0 }));
      await expectDeny('emissions: B cannot delete A log', () => deleteDoc(emRefB));
      await expectDeny('emissions: reject negative totalEmissionGrams', () => updateDoc(emRefA, { totalEmissionGrams: -10 }));
      await expectDeny('emissions: reject timestamp mutation', () => updateDoc(emRefA, { timestamp: altTs }));
      await expectDeny('emissions: reject userId mutation', () => updateDoc(emRefA, { userId: uidB }));
      await expectDeny('emissions: reject unexpected field', () => updateDoc(emRefA, { extraField: true }));
    }

    // 10. All six composite indexed queries (read-only)
    await expectAllow('index: events (neighborhoodId ASC, dateTime ASC)', () =>
      getDocs(query(collection(dbA, 'events'), where('neighborhoodId', '==', 'smoke-test-nbhd'), orderBy('dateTime', 'asc'), limit(2))));
    await expectAllow('index: resources (neighborhoodId ASC, postedAt DESC)', () =>
      getDocs(query(collection(dbA, 'resources'), where('neighborhoodId', '==', 'smoke-test-nbhd'), orderBy('postedAt', 'desc'), limit(2))));
    await expectAllow('index: hobbies (neighborhoodId ASC, postedAt DESC)', () =>
      getDocs(query(collection(dbA, 'hobbies'), where('neighborhoodId', '==', 'smoke-test-nbhd'), orderBy('postedAt', 'desc'), limit(2))));
    await expectAllow('index: feed (neighborhoodId ASC, timestamp DESC)', () =>
      getDocs(query(collection(dbA, 'feed'), where('neighborhoodId', '==', 'smoke-test-nbhd'), orderBy('timestamp', 'desc'), limit(2))));
    await expectAllow('index: map_markers (neighborhoodId ASC, timestamp DESC)', () =>
      getDocs(query(collection(dbA, 'map_markers'), where('neighborhoodId', '==', 'smoke-test-nbhd'), orderBy('timestamp', 'desc'), limit(2))));
    await expectAllow('index: user_emissions (userId ASC, timestamp DESC)', () =>
      getDocs(query(collection(dbA, 'user_emissions'), where('userId', '==', uidA), orderBy('timestamp', 'desc'), limit(2))));

    // 11. Invalid schema & impersonation checks on feed / map_markers (REJECTED ONLY — zero real alerts created!)
    await expectDeny('feed: reject System Alert impersonation', () =>
      setDoc(doc(dbA, 'feed', `smoke-reject-${Date.now()}`), {
        authorName: 'System Alert',
        content: 'must be rejected',
        type: 'alert',
        timestamp: serverTimestamp(),
        createdBy: uidA,
      }));
    await expectDeny('feed: reject invalid PostType', () =>
      setDoc(doc(dbA, 'feed', `smoke-reject-t-${Date.now()}`), {
        authorName: 'Smoke Test A',
        content: 'must be rejected',
        type: 'official',
        timestamp: serverTimestamp(),
        createdBy: uidA,
      }));
    await expectDeny('map_markers: reject out-of-range coordinates', () =>
      setDoc(doc(dbA, 'map_markers', `smoke-reject-c-${Date.now()}`), {
        title: 'must be rejected',
        lat: 99,
        lng: 72.8,
        type: 'accident',
        timestamp: serverTimestamp(),
        reportedBy: 'Smoke Test A',
        createdBy: uidA,
      }));
    await expectDeny('map_markers: reject Hospital impersonation', () =>
      setDoc(doc(dbA, 'map_markers', `smoke-reject-h-${Date.now()}`), {
        title: 'must be rejected',
        lat: 19.07,
        lng: 72.87,
        type: 'accident',
        timestamp: serverTimestamp(),
        reportedBy: 'Hospital Dispatch',
        createdBy: uidA,
      }));
  } finally {
    // Clean up ONLY documents created by this run using permitted client operations
    if (fixtures.eventId && uidA) {
      try {
        await deleteDoc(doc(dbA, 'events', fixtures.eventId));
        fixtures.deleted.push(`events/${fixtures.eventId}`);
      } catch (e) {
        fixtures.remainingManualCleanup.push(`events/${fixtures.eventId} (${e.code || 'delete-failed'})`);
      }
    }
    if (fixtures.resourceId && uidA) {
      try {
        await deleteDoc(doc(dbA, 'resources', fixtures.resourceId));
        fixtures.deleted.push(`resources/${fixtures.resourceId}`);
      } catch (e) {
        fixtures.remainingManualCleanup.push(`resources/${fixtures.resourceId} (${e.code || 'delete-failed'})`);
      }
    }
    if (fixtures.emissionId && uidA) {
      try {
        await deleteDoc(doc(dbA, 'user_emissions', fixtures.emissionId));
        fixtures.deleted.push(`user_emissions/${fixtures.emissionId}`);
      } catch (e) {
        fixtures.remainingManualCleanup.push(`user_emissions/${fixtures.emissionId} (${e.code || 'delete-failed'})`);
      }
    }
    if (fixtures.chatId && uidA) {
      try {
        await deleteDoc(doc(dbA, 'chats', fixtures.chatId));
        fixtures.deleted.push(`chats/${fixtures.chatId}`);
      } catch (e) {
        fixtures.remainingManualCleanup.push(`chats/${fixtures.chatId} (${e.code || 'delete-failed'})`);
      }
      for (const mid of fixtures.messageIds) {
        fixtures.remainingManualCleanup.push(
          `chats/${fixtures.chatId}/messages/${mid} (immutable by rule: client delete denied by design)`
        );
      }
    }

    // Explicit sign-out verification
    try {
      await signOut(authA);
      await signOut(authB);
      passed++;
      results.push({ name: 'auth: sign-out both accounts', status: 'PASS' });
    } catch (err) {
      failed++;
      results.push({ name: 'auth: sign-out both accounts', status: 'FAIL', reason: err.code || err.message });
    }

    await Promise.allSettled([deleteApp(appAnon), deleteApp(appA), deleteApp(appB)]);

    const summary = {
      projectId: TARGET_PROJECT_ID,
      runTag,
      counts: { passed, failed, skipped, total: passed + failed + skipped },
      createdPublicProfilesForEmptyAccounts: { a: createdPubA, b: createdPubB },
      fixtures,
      results,
    };
    console.log(JSON.stringify(summary, null, 2));
    if (failed > 0) process.exit(1);
  }
}

run().catch((err) => {
  console.error('Smoke test aborted:', err.code || err.message || 'unknown error');
  process.exit(1);
});
