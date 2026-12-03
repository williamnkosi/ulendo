"use strict";
const { test, before, after, beforeEach } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { ROOT, PROJECT, assertEmulatorTarget } = require("../../scripts/emulator-safety");
assertEmulatorTarget(process.env);
const { initializeTestEnvironment, assertFails } = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs } = require("firebase/firestore");
const { initializeApp, deleteApp, getApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const api = require("../../lib/users/register_rider_device_callable");
const otherApp = initializeApp({ projectId: PROJECT }, "device-races");
const db = getFirestore();
const otherDb = getFirestore(otherApp);
const marker = "a".repeat(32);
const payload = (token = "T1", accountUid = "rider", registrationId = marker) =>
  ({ accountUid, token, registrationId, platform: "android" });
const cleanup = (token = "T1", accountUid = "rider", registrationId = marker) => ({ accountUid, token, registrationId });
const ref = (token) => db.doc("rider_devices/" + api.riderDeviceId(token));
const context = (uid = "rider") => ({ auth: { uid, token: {} } });
let env;
before(async () => {
  env = await initializeTestEnvironment({ projectId: PROJECT, firestore: { host: "127.0.0.1", port: 18080,
    rules: fs.readFileSync(path.join(ROOT, "firestore.rules"), "utf8") } });
});
beforeEach(async () => {
  assertEmulatorTarget(process.env); await env.clearFirestore();
});
after(async () => {
  try {
    if (env) {
      await env.clearFirestore(); await env.cleanup();
    }
  } finally {
    await deleteApp(otherApp);
    await deleteApp(getApp());
  }
});

test("callables create exact canonical records, retry idempotently and preserve other devices", async () => {
  await api.registerRiderDeviceFunction.run(payload(), context());
  const record = (await ref("T1").get()).data();
  assert.deepEqual(Object.keys(record).sort(), ["platform", "registrationId", "token", "uid", "updatedAt"]);
  assert.equal(record.uid, "rider"); assert.equal(record.token, "T1");
  assert.equal(record.registrationId, marker); assert.equal(record.platform, "android");
  assert.ok(Math.abs(record.updatedAt.toMillis() - Date.now()) < 30000);
  await api.registerRiderDeviceFunction.run(payload(), context());
  await api.registerRiderDeviceFunction.run(payload("T2"), context());
  assert.equal((await db.collection("rider_devices").get()).size, 2);
  await api.unregisterRiderDeviceFunction.run(cleanup(), context());
  assert.equal((await ref("T2").get()).exists, true);
});

test("refresh removes only matching previous session and cleanup is conditional", async () => {
  await api.registerRiderDevice("rider", payload(), db);
  await api.registerRiderDevice("rider", { ...payload("T2"), previousToken: "T1" }, db);
  assert.equal((await ref("T1").get()).exists, false);
  await api.registerRiderDevice("other", payload("T1", "other"), otherDb);
  await api.registerRiderDevice("rider", { ...payload("T3"), previousToken: "T1" }, db);
  assert.equal((await ref("T1").get()).data().uid, "other");
  await api.registerRiderDevice("rider", payload("T2", "rider", "b".repeat(32)), otherDb);
  assert.deepEqual(await api.unregisterRiderDevice("rider", cleanup("T2"), db), { removed: false });
  await api.registerRiderDevice("rider", { ...payload("T4"), previousToken: "T2" }, db);
  assert.equal((await ref("T2").get()).data().registrationId, "b".repeat(32));
  assert.deepEqual(await api.unregisterRiderDevice("rider", cleanup("missing"), db), { removed: false });
});

test("concurrent transfer and late cleanup preserve new ownership across SDK connections (8 races)", async () => {
  for (let i = 0; i < 8; i++) {
    await api.registerRiderDevice("rider", payload(), db);
    await Promise.all([
      api.registerRiderDevice("other", payload("T1", "other"), otherDb),
      api.unregisterRiderDevice("rider", cleanup(), db),
    ]);
    assert.equal((await ref("T1").get()).data().uid, "other");
    assert.deepEqual(await api.unregisterRiderDevice("rider", cleanup(), db), { removed: false });
  }
});

test("callable guard failures leave real Firestore empty", async () => {
  for (const callable of [api.registerRiderDeviceFunction, api.unregisterRiderDeviceFunction]) {
    await assert.rejects(callable.run(payload(), {}), (e) => e.code === "unauthenticated");
    await assert.rejects(callable.run(payload("T1", "victim"), context()), (e) => e.code === "unauthenticated");
    await assert.rejects(callable.run({ ...payload(), uid: "victim" }, context()), (e) => e.code === "invalid-argument");
  }
  assert.equal((await db.collection("rider_devices").get()).empty, true);
});

test("owner, unrelated and anonymous clients cannot get/list/create/update/delete device records", async () => {
  await api.registerRiderDevice("rider", payload(), db);
  for (const uid of ["rider", "other", null]) {
    const client = (uid ? env.authenticatedContext(uid) : env.unauthenticatedContext()).firestore();
    const existing = doc(client, "rider_devices/" + api.riderDeviceId("T1"));
    await assertFails(getDoc(existing));
    await assertFails(getDocs(collection(client, "rider_devices")));
    await assertFails(setDoc(doc(client, "rider_devices/new"), payload()));
    await assertFails(setDoc(existing, payload()));
    await assertFails(updateDoc(existing, { uid: "other" }));
    await assertFails(deleteDoc(existing));
  }
  assert.equal((await ref("T1").get()).data().uid, "rider");
});
