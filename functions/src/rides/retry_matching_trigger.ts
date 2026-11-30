import "../config/firebase";
import { Database, getDatabase } from "firebase-admin/database";
import { database, runWith } from "firebase-functions/v1";
import { RideData, RideStatusEnum, DriverStatusEnum } from "../types/index";
import { matchDriver } from "./matching_helper";

export async function retryRequestedRides(db: Database = getDatabase()) {
  const snapshot = await db.ref("active_rides").orderByChild("status")
    .equalTo(RideStatusEnum.REQUESTED).limitToFirst(50).get();
  for (const ride of Object.values(snapshot.val() || {}) as RideData[]) {
    await matchDriver(ride, db);
  }
}

// Also recovers if requestRide commits its reservation and then crashes.
export const matchRequestedRideFunction = runWith({ failurePolicy: true })
  .database.ref("active_rides/{rideId}/status").onWrite(async (change) => {
    if (change.after.val() !== RideStatusEnum.REQUESTED ||
      change.before.val() === RideStatusEnum.REQUESTED) return;
    const snapshot = await change.after.ref.parent!.get();
    const ride = snapshot.val() as RideData | null;
    if (ride) await matchDriver(ride);
  });

export const matchAvailableDriverFunction = database
  .ref("drivers/{driverId}/status").onWrite(async (change) => {
    if (change.after.val() === DriverStatusEnum.AVAILABLE &&
      change.before.val() !== DriverStatusEnum.AVAILABLE) {
      await retryRequestedRides();
    }
  });
