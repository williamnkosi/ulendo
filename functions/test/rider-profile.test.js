"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const { completeRiderProfile, completeRiderProfileFunction, riderProfileFields } =
  require("../lib/users/complete_rider_profile_callable");

const fields = { firstName: " Jane ", lastName: "Banda", phoneNumber: "+265 (991) 234-567" };

function store(initial) {
  let saved = initial;
  return {
    get saved() {
      return saved;
    },
    db: {
      doc: (path) => {
        assert.equal(path, "users/rider"); return path;
      },
      async runTransaction(run) {
        await run({
          get: async () => ({ exists: saved !== undefined }),
          set: (_, value, options) => {
            assert.equal(options.merge, true);
            saved = { ...saved, ...value };
          },
        });
      },
    },
  };
}

test("callable rejects unauthenticated and mismatched accounts", async () => {
  await assert.rejects(completeRiderProfileFunction.run({ fields }, {}),
    (error) => error.code === "unauthenticated");
  await assert.rejects(completeRiderProfileFunction.run({ accountUid: "other", fields },
    { auth: { uid: "rider", token: {} } }), (error) => error.code === "unauthenticated");
});

test("invalid names, phones and injected authority are rejected before writes", async () => {
  for (const invalid of [null, {}, { ...fields, role: ["driver"] },
    { ...fields, firstName: "  " }, { ...fields, lastName: "123" },
    { ...fields, firstName: "a".repeat(101) },
    { ...fields, phoneNumber: "abc1234567" }, { ...fields, phoneNumber: "123" },
    { ...fields, phoneNumber: "1".repeat(16) }]) {
    const state = store();
    await assert.rejects(completeRiderProfile("rider", "rider@test.dev", invalid, state.db),
      (error) => error.code === "invalid-argument");
    assert.equal(state.saved, undefined);
  }
  assert.equal(riderProfileFields({ ...fields, firstName: "Élodie", lastName: "O’Neil" }).firstName, "Élodie");
});

test("missing profile is created and retries preserve its creation time", async () => {
  const state = store();
  await completeRiderProfile("rider", "rider@test.dev", fields, state.db);
  const created = state.saved.createdAt;
  assert.equal(state.saved.uid, "rider");
  assert.equal(state.saved.email, "rider@test.dev");
  assert.equal(state.saved.firstName, "Jane");
  assert.equal(state.saved.phoneNumber, "+265991234567");
  assert.deepEqual(state.saved.role, []);
  await completeRiderProfile("rider", "rider@test.dev", fields, state.db);
  assert.equal(state.saved.createdAt, created);
});

test("existing driver authority and account metadata survive rider setup", async () => {
  const existing = { uid: "rider", email: "original@test.dev", role: ["driver"],
    driverApprovalStatus: "revoked", profileImageUrl: "original", createdAt: new Date(0) };
  const state = store(existing);
  await completeRiderProfile("rider", "changed@test.dev", fields, state.db);
  for (const key of Object.keys(existing)) assert.deepEqual(state.saved[key], existing[key]);
  assert.equal(state.saved.firstName, "Jane");
});

test("failed transaction surfaces an error and a later retry creates the profile", async () => {
  const state = store();
  const run = state.db.runTransaction;
  state.db.runTransaction = async () => {
    throw new Error("Unavailable");
  };
  await assert.rejects(completeRiderProfile("rider", "rider@test.dev", fields, state.db));
  assert.equal(state.saved, undefined);
  state.db.runTransaction = run;
  await completeRiderProfile("rider", "rider@test.dev", fields, state.db);
  assert.equal(state.saved.firstName, "Jane");
});
