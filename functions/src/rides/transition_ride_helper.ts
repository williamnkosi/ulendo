import "../config/firebase";
import { getDatabase } from "firebase-admin/database";
import { https } from "firebase-functions/v1";
import {
  CompletedRide, DriverStatusEnum, RideData,
  RideCommandResponse, RideStatusEnum,
} from "../types/index";
import { saveTripHistory } from "./save_trip_history_helper";

export async function transitionRide(
  uid: string, rideId: string,
  expected: RideStatusEnum, next: RideStatusEnum,
  timestamp: "acceptedAt" | "arrivedAt" | "startedAt" | "completedAt",
): Promise<RideCommandResponse> {
  const db = getDatabase();
  const snapshot = await db.ref(`active_rides/${rideId}`).get();
  if (!snapshot.exists()) {
    throw new https.HttpsError("not-found", "Ride not found.");
  }
  const ride = snapshot.val() as RideData;
  if (ride.driverId !== uid) {
    throw new https.HttpsError("permission-denied", "Assigned driver only.");
  }
  if (ride.status !== expected) {
    throw new https.HttpsError("failed-precondition", "Invalid ride status.");
  }
  const now = Date.now();
  if (next === RideStatusEnum.COMPLETED) {
    if (ride.acceptedAt === undefined || ride.arrivedAt === undefined ||
      ride.startedAt === undefined) {
      throw new https.HttpsError("failed-precondition", "Missing trip times.");
    }
    const completed: CompletedRide = {
      ...ride, driverId: uid, status: RideStatusEnum.COMPLETED,
      acceptedAt: ride.acceptedAt, arrivedAt: ride.arrivedAt,
      startedAt: ride.startedAt, completedAt: now,
    };
    await saveTripHistory(completed);
    await db.ref().update({
      [`active_rides/${rideId}`]: null,
      [`riderState/${ride.riderId}/activeRideId`]: null,
      [`drivers/${uid}/activeRideId`]: null,
      [`drivers/${uid}/status`]: DriverStatusEnum.AVAILABLE,
    });
  } else {
    const updates: Record<string, unknown> = {
      [`active_rides/${rideId}/status`]: next,
      [`active_rides/${rideId}/${timestamp}`]: now,
    };
    if (next === RideStatusEnum.ACCEPTED) {
      updates[`drivers/${uid}/status`] = DriverStatusEnum.BUSY;
    }
    await db.ref().update(updates);
  }
  return { rideId, status: next };
}
