import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { getFirestore } from "firebase-admin/firestore";
import { https } from "firebase-functions/v1";
import { requireUid } from "../shared/validation_helper";

// Open driver enrollment is product policy. Authority is still server-written.
export const registerDriverFunction = https.onCall(async (data, context) => {
  const uid = requireUid(context);
  if (data != null && (typeof data !== "object" || Array.isArray(data) ||
    Object.keys(data).length !== 0)) {
    throw new https.HttpsError("invalid-argument", "No payload expected.");
  }
  const db = getFirestore();
  const profile = db.doc(`users/${uid}`);
  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(profile);
    const existing = snapshot.data();
    if (existing?.driverApprovalStatus === "revoked") {
      throw new https.HttpsError("permission-denied",
        "Driver access was revoked. Contact support.");
    }
    const role = Array.isArray(existing?.role) ? existing.role : [];
    const authority = {
      role: [...new Set([...role, "driver"])],
      driverApprovalStatus: "approved",
    };
    if (snapshot.exists) {
      transaction.update(profile, authority);
    } else {
      const now = new Date();
      // Signup may reach this callable before the Auth creation trigger.
      transaction.create(profile, {
        uid, email: context.auth?.token.email ?? "",
        firstName: "", lastName: "", phoneNumber: "",
        profileImageUrl: "https://placehold.net/600x600.png",
        createdAt: now, updatedAt: now, ...authority,
      });
    }
  });
  const result = await getDatabase().ref(`driver_approvals/${uid}`)
    .transaction((current) => current === false ? undefined : true,
      undefined, false);
  if (!result.committed) {
    throw new https.HttpsError("permission-denied",
      "Driver access was revoked. Contact support.");
  }
  return { role: "driver", driverApprovalStatus: "approved" };
});
