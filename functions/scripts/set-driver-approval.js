"use strict";

// Run only from a trusted operator machine using Application Default Credentials.
const { initializeApp, deleteApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getDatabase } = require("firebase-admin/database");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

async function main() {
  const [projectId, databaseURL, uid, decision] = process.argv.slice(2);
  if (!projectId || !databaseURL || !uid || !["approve", "revoke"].includes(decision)) {
    throw new Error("Usage: node scripts/set-driver-approval.js PROJECT DATABASE_URL UID approve|revoke");
  }
  const app = initializeApp({ projectId, databaseURL });
  try {
    await getAuth(app).getUser(uid);
    const authority = getDatabase(app).ref(`driver_approvals/${uid}`);
    const profile = getFirestore(app).doc(`users/${uid}`);
    // Fail closed across databases: withdraw authority before changing metadata.
    await authority.set(false);
    await getFirestore(app).runTransaction(async (transaction) => {
      if (!(await transaction.get(profile)).exists) {
        throw new Error("Profile must exist before approval can be changed.");
      }
      transaction.update(profile, {
        role: decision === "approve" ? FieldValue.arrayUnion("driver") :
          FieldValue.arrayRemove("driver"),
        driverApprovalStatus: decision === "approve" ? "approved" : "revoked",
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    if (decision === "approve") await authority.set(true);
    console.log(`Driver ${uid}: ${decision} completed in ${projectId}.`);
  } finally {
    await deleteApp(app);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
