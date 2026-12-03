import "../config/firebase";
import { DocumentSnapshot, Firestore, getFirestore }
  from "firebase-admin/firestore";
import { getMessaging, Messaging } from "firebase-admin/messaging";
import * as logger from "firebase-functions/logger";
import { RideData } from "../types/ride";
import { deviceId } from "../shared/device_registration_helper";

// Match the exact revision observed before sending, including same-session
// refreshes. Transaction retries recheck the revision before deleting.
export async function removeInvalidDriverDevice(
  observed: DocumentSnapshot, db: Firestore = getFirestore(),
): Promise<void> {
  const sent = observed.data();
  await db.runTransaction(async (transaction) => {
    const current = await transaction.get(observed.ref);
    const value = current.data();
    if (sent && value && current.updateTime && observed.updateTime &&
      current.updateTime.isEqual(observed.updateTime) &&
      value.uid === sent.uid && value.token === sent.token &&
      value.registrationId === sent.registrationId) {
      transaction.delete(observed.ref);
    }
  });
}

export async function notifyDriverOffer(
  uid: string, ride: Pick<RideData, "rideId" | "pickup">,
  firestore?: Firestore, sender?: Messaging,
): Promise<void> {
  try {
    const db = firestore ?? getFirestore();
    const messaging = sender ?? getMessaging();
    const records = await db.collection("driver_devices")
      .where("uid", "==", uid).get();
    const seen = new Set<string>();
    const devices = records.docs.filter((record) => {
      const value = record.data();
      if (value.uid !== uid || typeof value.token !== "string" ||
        !value.token.trim() || value.token.length > 4096 ||
        typeof value.registrationId !== "string" ||
        !/^[A-Za-z0-9_-]{32,128}$/.test(value.registrationId) ||
        !["android", "ios"].includes(value.platform) ||
        record.id !== deviceId(value.token) || seen.has(value.token)) {
        return false;
      }
      seen.add(value.token);
      return true;
    });
    for (let offset = 0; offset < devices.length; offset += 500) {
      const batch = devices.slice(offset, offset + 500);
      try {
        const result = await messaging.sendEachForMulticast({
          tokens: batch.map((record) => record.data().token),
          notification: { title: "New ride request",
            body: ride.pickup.address },
          data: { rideId: ride.rideId },
        });
        for (const [index, response] of result.responses.entries()) {
          const code = response.error?.code;
          if (batch[index] &&
            (code === "messaging/registration-token-not-registered" ||
              code === "messaging/invalid-registration-token")) {
            await removeInvalidDriverDevice(batch[index], db).catch(() => {
              logger.warn("Driver notification cleanup failed");
            });
          }
        }
        if (result.failureCount) {
          logger.warn("Driver notifications failed", {
            failures: result.failureCount,
          });
        }
      } catch {
        // A total failure says nothing reliable about individual tokens.
        logger.warn("Driver notification batch failed");
      }
    }
  } catch {
    // Delivery is best effort after the RTDB assignment has committed.
    logger.warn("Driver notification lookup failed");
  }
}
